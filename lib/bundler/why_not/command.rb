# frozen_string_literal: true

require "bundler"
require "rubygems/remote_fetcher"
require "rubygems/resolver"
require_relative "checker"

module Bundler
  module WhyNot
    # `bundle why-not GEM [VERSION]`. Exits 1 when something blocks the upgrade.
    class Command < Bundler::Plugin::API
      command "why-not"

      def exec(_command, args)
        name, wanted = args
        raise InvalidOption, "Usage: bundle why-not GEM [VERSION]" if args.empty? || args.size > 2

        result = checker.call(name, wanted)
        case result.status
        when :unknown
          raise GemNotFound, "Could not find #{[name, wanted].compact.join(" ")} on #{sources_for(name).join(", ")} (check the name, version and connection)"
        when :installed
          Bundler.ui.info "#{name} #{result.target.version} is already in your bundle."
        else
          report(name, result)
        end
      rescue Gem::Requirement::BadRequirementError
        raise InvalidOption, "#{wanted.inspect} is not a version"
      end

      private

      def checker
        lockfile = Bundler.locked_gems or raise GemfileLockNotFound, "No Gemfile.lock found, run `bundle lock` first"
        @specs = lockfile.specs.to_h { |spec| [spec.name, spec] }
        Checker.new(
          locked: @specs.transform_values { |spec| Release.new(spec.version, requirements(spec.dependencies)) },
          gemfile: requirements(Bundler.definition.dependencies),
          ruby: Gem.ruby_version,
          releases: method(:releases)
        )
      end

      def requirements(dependencies) = dependencies.to_h { |dep| [dep.name, dep.requirement] }

      def releases(name)
        @releases ||= {}
        return @releases[name] if @releases.key?(name)

        @releases[name] = sources_for(name).lazy.map { |uri| fetch(uri, name) }.find(&:any?)
      end

      # The remotes the gem was locked from. A git gem is looked up on the default
      # one, where it's usually released too. A path gem has none.
      def sources_for(name)
        source = @specs[name]&.source
        source = Bundler.definition.send(:sources).global_rubygems_source if source.nil? || git?(name)
        source.instance_of?(Source::Rubygems) ? source.remotes : []
      end

      def git?(name) = @specs[name]&.source.instance_of?(Source::Git)

      def fetch(uri, name)
        @indexes ||= {}
        index = @indexes[uri] ||= Gem::Resolver::APISet.new(Source::Rubygems::Remote.new(uri).uri + "info/")
        index.versions(name).uniq { |release| release[:number] }.map do |release|
          Release.new(
            Gem::Version.new(release[:number]),
            release[:dependencies].to_h { |dep, req| [dep, Gem::Requirement.new(req.split(", "))] },
            Gem::Requirement.new(release[:requirements][:ruby])
          )
        end
      end

      def report(name, result)
        lines = result.gemfile.map { |dep, req| "Gemfile asks for #{dep} #{req}" }
        lines += result.ruby.map { |dep, release| "#{dep} #{release.version} needs Ruby #{release.ruby}, this is #{Gem.ruby_version}" }
        lines += result.blockers.map { |blocker| describe(blocker) }
        return Bundler.ui.confirm("Nothing in your bundle blocks #{name} #{result.target.version}.") if lines.empty?

        Bundler.ui.info "#{name} #{result.target.version} is blocked by:\n\n"
        lines.each { |line| Bundler.ui.info "  #{line}" }
        exit 1
      end

      def describe(blocker)
        needs = blocker.needs.map { |dep, req| "#{dep} #{req}" }.join(" and ")
        via = " (via #{blocker.via.join(" > ")})" if blocker.via.any?
        "#{blocker.name} #{blocker.version} needs #{needs}#{via}\n    #{advice(blocker)}"
      end

      def advice(blocker)
        git = git?(blocker.name)
        case blocker.status
        when :unknown then "can't look up its releases (#{git ? "from git, not on the gem server" : "path or unreachable source"})"
        when :none
          fork = ", try its maintained fork #{blocker.fork}" if blocker.fork
          "no release allows it yet#{fork}#{" (yours is from git, check the repo for newer commits)" if git}"
        else
          release = blocker.unlocked_by
          ruby = " (needs Ruby #{release.ruby})" unless release.ruby.satisfied_by?(Gem.ruby_version)
          pin = ", but your Gemfile asks for #{blocker.name} #{blocker.pin}" if blocker.pin
          "allowed from #{blocker.name} #{release.version}#{ruby}#{" on the gem server (yours is from git)" if git}#{pin}"
        end
      end
    end
  end
end
