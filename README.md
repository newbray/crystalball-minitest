# crystalball-minitest

Regression test selection for **Minitest** suites, using Crystalball's execution map —
without loading RSpec and **without modifying Crystalball**.

## Why this exists

Crystalball only ships an RSpec adapter: `Crystalball::MapGenerator.start!` installs
`::RSpec.configure` hooks, and `require "crystalball"` pulls in `crystalball/rspec/runner`,
which requires `rspec/core`. Rewriting a Minitest suite to RSpec to get test selection is
a large, risky migration; forking Crystalball to add a Minitest adapter puts a gem other
code depends on at risk.

Neither is necessary. Crystalball's map machinery is framework-agnostic:

| Piece | RSpec-bound? |
|---|---|
| `MapGenerator.start!` (the `::RSpec.configure` hooks) | yes — the only part we replace |
| `lib/crystalball/rspec/*` (runner, filtering, pruning) | yes — not needed; we run test files |
| `CoverageStrategy::ExecutionDetector`, `ExecutionMap`, `YAMLStorage`, `ExampleGroupMap` | no |

This gem requires only the framework-agnostic files and drives them from Minitest hooks.
`RSpec` is never loaded — `test/no_rspec_test.rb` fails the build if that ever changes.

## Install

```ruby
# Gemfile
gem "crystalball", git: "https://github.com/newbray/crystalball.git", ref: "<pinned sha>", require: false
gem "crystalball-minitest", git: "https://github.com/newbray/crystalball-minitest.git", ref: "<pinned sha>", require: false
```

**`require: false` is load-bearing.** Bundler requires a gem's entry point by default, and
`require "crystalball"` loads `crystalball/rspec/runner`, which requires `rspec/core` — in a
suite without RSpec that aborts `bin/rails` at boot with
`cannot load such file -- rspec/core`. This gem requires only the specific files it needs.

**Pin the ref.** Crystalball 0.7.0 as published calls `YAML.safe_load(yaml, [Symbol])`,
which Psych 4 made keyword-only — on Ruby 3.1+ the published gem raises while loading a
map. The Psych fix is PR #1 on the fork. Pinning a SHA also means the gem's master can
move without affecting you.

## Generating the map

```ruby
# test/test_helper.rb — FIRST line, before config/environment
require "crystalball/minitest/boot"   # starts Coverage early; no-op without CRYSTALBALL_MAP

require "minitest/autorun"
require "crystalball/minitest"

if ENV["CRYSTALBALL_MAP"].to_s != ""
  Crystalball::Minitest.start_map_generation(path: ENV["CRYSTALBALL_MAP"])
end
```

`to_s != ""` rather than a bare `if ENV[...]`: CI usually sets the variable to an empty
string rather than unsetting it, and in Ruby `""` is truthy.

`boot` matters: Coverage only sees files loaded after it starts, so a map generated
after Rails has booted attributes every eagerly-loaded file to nothing.

Then:

```sh
CRYSTALBALL_MAP=tmp/crystalball/ bin/rails test
```

A **directory** path means the run may be sharded — each process writes its own
`map-<pid>.yml` and the predictor merges the directory. Pass `clean: true` from whichever
process owns the whole run.

Map generation is **single-threaded by design**. Coverage is process-wide, so under a
thread pool one test's files are attributed to whichever test happened to be running and
the map is silently wrong. `start_map_generation` serialises Minitest's executor (Minitest
6 runs two workers by default); the generator refuses to start if handed a parallel one.

## Predicting

```sh
crystalball-minitest-predict --map tmp/crystalball --from origin/master --to HEAD
# test/models/order_test.rb
# test/jobs/import_job_test.rb
```

Or `FULL` on its own line, meaning "run the whole suite". `--format json` gives
`{"full_run":…, "files":[…], "changed_files":[…]}`.

**An empty result is not `FULL`.** If no mapped test touches the change, the predictor
prints nothing and exits 0. Decide what that means for your pipeline — feeding an empty
list to a test runner usually runs that runner's default, which is the whole suite, and
that is the safe reading. Treat "no files" as "run everything" unless you have a reason
not to.

### The forced-full-run guard

A change that no test's coverage delta can see must not silently skip the suite:

* `config/`, `db/schema.rb`, `db/migrate/`, `Gemfile`, `Gemfile.lock`,
  `test/test_helper.rb`, `.github/`, `.rubocop` — configurable via `--full-if REGEXP`
  (repeatable) or `full_run_paths:`.
* An **empty map** also forces a full run, because "no predictions" would otherwise read
  as "nothing to run".

## What it deliberately does not use

`Crystalball::Predictor` and `Crystalball::GitRepo` are **not** required. They go through
`Git.open(...).lib` and patch `Git::Base#merge_base` — API the git gem changed in 6.x
(`Git.open` now returns a `Git::Repository`), so on a current Ruby the published predictor
raises before predicting anything. The selection itself is small, so it lives here against
the git CLI. Maps written by this gem are ordinary Crystalball maps and still load with
`Crystalball::MapStorage::YAMLStorage.load`.

## Known limits

* **Stale map.** The map is only as fresh as the last successful master run. A change to a
  file no mapped test touches predicts nothing and the suite passes silently — which is
  why PRs run selectively and master/nightly run in full.
* **Eager-loaded code** is attributed to no test; that is what the full-run list covers.
* **Untracked files are included** in the diff, because under-selecting is the dangerous
  direction. The map's own files are excluded.

## Development

```sh
bundle install
bundle exec rake test
```

The `Gemfile` pins crystalball to the fork, because the published 0.7.0 cannot load a map
on Psych 4. `Gemfile.minitest5` does the same against Minitest 5; CI runs both, plus Ruby
3.1–3.4, so the gemspec's floors are proven rather than asserted.
