# bundler-why-not

Find out which gems block an upgrade, and which release of each one unblocks it.

```console
$ bundle why-not rails 8.1
rails 8.1.4.1 is blocked by:

  acts-as-taggable-on 10.0.0 needs activerecord >= 6.1, < 7.2
    allowed from acts-as-taggable-on 13.0.0
  annotate 3.2.0 needs activerecord >= 3.2, < 8.0
    no release allows it yet, try its maintained fork annotaterb
```

When a gem has stopped releasing and a maintained fork allows the upgrade, it names the fork. Know one
that's missing? Add it to `FORKS` in [checker.rb](lib/bundler/why_not/checker.rb).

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

## Limits

- It follows the newest matching release of each gem. It is not a full resolver, so run
  `bundle update` to confirm the upgrade.
- "Allowed from" looks only at the gems being upgraded. That release can bring limits of its own.
- For a gem from git it checks the releases of that name on the gem server, not newer commits in the repo.
- For a gem from a path it names the blocker, but can't look up its releases.

## License

MIT
