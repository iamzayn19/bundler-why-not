# bundler-why-not

Find out which gems block an upgrade, and which release of each one unblocks it.

```console
$ bundle why-not rails 8.1
rails 8.1.4.1 is blocked by:

  acts-as-taggable-on 10.0.0 needs activerecord >= 6.1, < 7.2
    allowed from acts-as-taggable-on 13.0.0
  annotate 3.2.0 needs activerecord >= 3.2, < 8.0
    no release allows it yet, similar gems that do: annotaterb
```

When no release of a gem allows the upgrade, it searches RubyGems.org for gems like it that do. These are
often maintained forks, but check one before you switch.

It also tells you when your Gemfile or your Ruby version is what's in the way, including a version you
pinned on a blocking gem. A gem you don't list yourself shows what brings it in, like `(via devise)`.

## Install

```console
$ bundle plugin install bundler-why-not
```

Needs Ruby 3.2 or later.

## Usage

```console
$ bundle why-not GEM [VERSION]
```

- `bundle why-not jwt` checks the latest release.
- `bundle why-not jwt 3` checks any 3.x, `8.1` any 8.1.x, `8.1.2` that release.
- `bundle why-not jwt "~> 3.1"` takes a requirement as written.

It exits 1 when something blocks the upgrade, so you can use it in a script.
It reads `Gemfile.lock` and the gem index, and changes nothing.

## Privacy

Gems are looked up on the servers your `Gemfile.lock` got them from, as Bundler does. For a gem from git, or
when searching for similar gems, it downloads the server's list of all gem names and checks it on your
machine. The name of a private gem that isn't on that list is not sent.

## Limits

- It follows the newest matching release of each gem. It is not a full resolver, so run
  `bundle update` to confirm the upgrade.
- "Allowed from" looks only at the gems being upgraded. That release can bring limits of its own.
- For a gem from git it checks the releases of that name on the gem server, not newer commits in the repo.
- For a gem from a path it names the blocker, but can't look up its releases.
- Similar gems come from the search on RubyGems.org, and only those with over a million downloads are shown.
  A fork with an unrelated name can be missed.

## License

MIT
