# frozen_string_literal: true

module Bundler
  module WhyNot
    # One published version of a gem. +dependencies+ maps names to Gem::Requirement.
    Release = Struct.new(:version, :dependencies, :ruby)

    # A gem in the bundle that doesn't allow the upgrade. +needs+ maps the names
    # it holds back to the Gem::Requirement it has on them.
    # +fork+ names a maintained fork that allows it, when no release of the gem does.
    # +pin+ is the Gemfile requirement that rules out +unlocked_by+, and +via+ the
    # gems that bring it in, starting from the Gemfile.
    Blocker = Struct.new(:name, :version, :needs, :unlocked_by, :status, :fork, :pin, :via, keyword_init: true)

    # Gems that stopped releasing, and the fork that carries on.
    FORKS = { "annotate" => "annotaterb", "apartment" => "ros-apartment" }.freeze

    Result = Struct.new(:target, :status, :blockers, :gemfile, :ruby)

    # Finds what stops a gem from moving to a version.
    class Checker
      # locked:: { name => Release } from Gemfile.lock
      # gemfile:: { name => Gem::Requirement } from the Gemfile
      # releases:: callable, name => [Release], nil when they can't be looked up
      def initialize(locked:, gemfile:, ruby:, releases:)
        @locked = locked
        @gemfile = gemfile
        @ruby = ruby
        @releases = releases
      end

      def call(name, wanted = nil)
        candidates = matching(name, WhyNot.requirement(wanted))
        return Result.new(nil, :unknown) if candidates.empty?

        # Without a version the question is about the latest release only.
        candidates = candidates.last(1) unless wanted
        target = candidates.last
        current = @locked[name]
        if current && candidates.any? { |release| release.version == current.version }
          return Result.new(current, :installed)
        end

        moves = moves_for(name, candidates)
        Result.new(target, :checked, blockers(moves), gemfile_limits(moves), ruby_limits(moves))
      end

      private

      # The gems that have to change version together, with the versions each can take.
      # shortcut: follows only the newest candidate of each gem and the first
      # requirement seen on it, use a real resolver if that names wrong blockers.
      def moves_for(name, candidates)
        moves = { name => candidates }
        queue = [name]
        while (current = queue.shift)
          moves[current].last.dependencies.each do |dep, requirement|
            next if moves.key?(dep) || dep == "bundler"
            next if @locked[dep] && requirement.satisfied_by?(@locked[dep].version)

            found = matching(dep, requirement)
            next if found.empty?

            moves[dep] = found
            queue << dep
          end
        end
        moves
      end

      # Releases that meet the requirement, oldest first. Those that run on this
      # Ruby win over those that don't.
      def matching(name, requirement)
        found = (@releases.call(name) || []).select { |release| requirement.satisfied_by?(release.version) }
        found = found.reject { |release| release.version.prerelease? } unless requirement.prerelease?
        runnable = found.select { |release| runs_here?(release) }
        (runnable.empty? ? found : runnable).sort_by(&:version)
      end

      def runs_here?(release) = release.ruby.satisfied_by?(@ruby)

      def allows?(requirement, candidates)
        candidates.any? { |release| requirement.satisfied_by?(release.version) }
      end

      def blockers(moves)
        @locked.reject { |name, _| moves.key?(name) }.filter_map do |name, spec|
          needs = spec.dependencies.select { |dep, req| moves.key?(dep) && !allows?(req, moves[dep]) }
          next if needs.empty?

          Blocker.new(name: name, version: spec.version, needs: needs, via: via(name), **unlock(name, spec, moves))
        end
      end

      # The shortest path from the Gemfile to a gem, without the gem itself.
      def via(name)
        paths = @gemfile.to_h { |dep, _| [dep, []] }
        queue = paths.keys
        while (current = queue.shift)
          return paths[current] if current == name

          (@locked[current]&.dependencies || {}).each_key do |dep|
            next if paths.key?(dep)

            paths[dep] = [*paths[current], current]
            queue << dep
          end
        end
        []
      end

      # The first newer release that allows every move, or else a fork that does.
      # One the Gemfile accepts wins over one it doesn't.
      def unlock(name, spec, moves)
        releases = @releases.call(name)
        return { status: :unknown } unless releases

        newer = releases.select { |release| release.version > spec.version }
        pin = @gemfile.fetch(name, Gem::Requirement.default)
        found = first_allowing(newer.select { |release| pin.satisfied_by?(release.version) }, moves)
        return { status: :released, unlocked_by: found } if found

        found = first_allowing(newer, moves)
        return { status: :released, unlocked_by: found, pin: pin } if found

        fork = FORKS[name]
        { status: :none, fork: (fork if fork && first_allowing(@releases.call(fork) || [], moves)) }
      end

      def first_allowing(releases, moves)
        allowing = releases.reject { |release| release.version.prerelease? }.sort_by(&:version).select do |release|
          release.dependencies.all? { |dep, req| !moves.key?(dep) || allows?(req, moves[dep]) }
        end
        allowing.find { |release| runs_here?(release) } || allowing.first
      end

      def gemfile_limits(moves)
        @gemfile.select { |name, requirement| moves.key?(name) && !allows?(requirement, moves[name]) }
      end

      def ruby_limits(moves)
        moves.transform_values(&:last).reject { |_, release| runs_here?(release) }
      end
    end

    # "8.1" means any 8.1.x, "8.1.0.rc1" exactly that, and "~> 8.1" is taken as written.
    def self.requirement(wanted)
      return Gem::Requirement.default unless wanted
      return Gem::Requirement.new(wanted) unless Gem::Version.correct?(wanted)

      Gem::Requirement.new(Gem::Version.new(wanted).prerelease? ? "= #{wanted}" : "~> #{wanted}.0")
    end
  end
end
