# frozen_string_literal: true

require "minitest/autorun"
require_relative "../lib/bundler/why_not/checker"

class CheckerTest < Minitest::Test
  def release(version, deps = {}, ruby = ">= 0")
    Bundler::WhyNot::Release.new(Gem::Version.new(version), requirements(deps), Gem::Requirement.new(ruby))
  end

  def requirements(deps) = deps.transform_values { |req| Gem::Requirement.new(req) }

  def check(name, wanted = nil, locked:, index:, gemfile: {}, similar: [])
    Bundler::WhyNot::Checker.new(
      locked: locked, gemfile: requirements(gemfile), ruby: Gem::Version.new("3.4.0"), releases: index.method(:[]),
      similar: ->(_) { similar }
    ).call(name, wanted)
  end

  JWT = %w[2.9.0 3.0.0 3.1.0].freeze

  def test_names_the_blocker_and_the_first_release_that_allows_it
    result = check("jwt", "3",
                   locked: { "jwt" => release("2.9.0"), "auth" => release("1.0", "jwt" => "~> 2.0") },
                   index: { "jwt" => JWT.map { release(_1) },
                            "auth" => [release("1.0", "jwt" => "~> 2.0"), release("1.2", "jwt" => ">= 2"),
                                       release("1.1", "jwt" => "~> 3.0"), release("1.0.1", "jwt" => "~> 2.0")] })

    assert_equal "3.1.0", result.target.version.to_s
    assert_equal ["auth"], result.blockers.map(&:name)
    assert_equal "1.1", result.blockers.first.unlocked_by.version.to_s
  end

  def test_a_gem_that_allows_any_matching_version_does_not_block
    result = check("jwt", "3",
                   locked: { "jwt" => release("2.9.0"), "auth" => release("1.0", "jwt" => "< 3.1") },
                   index: { "jwt" => JWT.map { release(_1) } })

    assert_empty result.blockers
  end

  def test_follows_the_dependencies_of_the_target
    rails = ->(v) { release(v, "activesupport" => "= #{v}") }
    result = check("rails", "8.1",
                   locked: { "rails" => rails["7.2.0"], "activesupport" => release("7.2.0"),
                             "context" => release("2.0", "activesupport" => "< 8") },
                   index: { "rails" => [rails["7.2.0"], rails["8.1.0"]],
                            "activesupport" => [release("7.2.0"), release("8.1.0")],
                            "context" => [release("2.0", "activesupport" => "< 8")] })

    assert_equal ["context"], result.blockers.map(&:name)
    assert_equal :none, result.blockers.first.status
  end

  def test_reports_the_gemfile_and_ruby
    result = check("jwt", "3", gemfile: { "jwt" => "~> 2.0" }, locked: { "jwt" => release("2.9.0") },
                               index: { "jwt" => [release("2.9.0"), release("3.0.0", {}, ">= 4.0")] })

    assert_equal ["jwt"], result.gemfile.keys
    assert_equal ["jwt"], result.ruby.keys
  end

  def test_suggests_similar_gems_that_could_replace_the_blocker
    stuck = release("3.2.0", "activerecord" => "< 8.0")
    index = { "activerecord" => [release("7.2.0"), release("8.1.0")], "annotate" => [stuck],
              "annotaterb" => [release("4.0", "activerecord" => ">= 6.0")],
              "stuck-too" => [release("1.0", "activerecord" => "< 8.0")],
              "add-on" => [release("1.0", "activerecord" => ">= 6.0", "annotate" => ">= 3")],
              "unrelated" => [release("1.0")],
              "needs-new-ruby" => [release("1.0", { "activerecord" => ">= 6.0" }, ">= 4.0")],
              "in-bundle" => [release("1.0", "activerecord" => ">= 6.0")] }
    result = check("activerecord", "8.1", index: index, similar: index.keys - ["annotate"],
                   locked: { "activerecord" => release("7.2.0"), "annotate" => stuck, "in-bundle" => index["in-bundle"].first })

    assert_equal ["annotaterb"], result.blockers.first.similar
  end

  def test_reports_a_gemfile_pin_only_when_it_rules_out_every_fix
    auth = [release("1.0", "jwt" => "~> 2.0"), release("1.1", "jwt" => ">= 2"), release("1.2", "jwt" => ">= 2")]
    blocker_for = lambda do |pin|
      check("jwt", "3", gemfile: { "auth" => pin }, locked: { "jwt" => release("2.9.0"), "auth" => auth.first },
                        index: { "jwt" => JWT.map { release(_1) }, "auth" => auth }).blockers.first
    end

    assert_equal "= 1.0", blocker_for.call("= 1.0").pin.to_s
    assert_nil blocker_for.call(">= 1.0").pin
    assert_nil blocker_for.call("!= 1.1").pin
    assert_equal "1.2", blocker_for.call("!= 1.1").unlocked_by.version.to_s
  end

  def test_shows_what_brings_a_blocker_in
    locked = { "jwt" => release("2.9.0"), "auth" => release("1.0", "jwt" => "~> 2.0"),
               "login" => release("1.0", "auth" => ">= 0", "login" => ">= 0"), "app" => release("1.0", "login" => ">= 0") }
    via = lambda do |gemfile|
      check("jwt", "3", gemfile: gemfile, locked: locked, index: { "jwt" => JWT.map { release(_1) } }).blockers.first.via
    end

    assert_equal %w[app login], via.call("app" => ">= 0")
    assert_empty via.call("app" => ">= 0", "auth" => ">= 0")
  end

  def test_a_blocker_without_known_releases
    result = check("jwt", "3", locked: { "jwt" => release("2.9.0"), "fork" => release("1.0", "jwt" => "~> 2.0") },
                               index: { "jwt" => JWT.map { release(_1) } })

    assert_equal :unknown, result.blockers.first.status
  end

  def test_ignores_prereleases_unless_asked
    index = { "jwt" => [release("2.9.0"), release("3.0.0.rc1")] }
    locked = { "jwt" => release("2.9.0") }

    assert_equal :unknown, check("jwt", "3", locked: locked, index: index).status
    assert_equal "3.0.0.rc1", check("jwt", "3.0.0.rc1", locked: locked, index: index).target.version.to_s
    assert_equal :installed, check("jwt", locked: locked, index: index).status
  end
end
