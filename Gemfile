# frozen_string_literal: true

source "https://rubygems.org"

gemspec

gem "rake", "~> 13.0"

# The published crystalball 0.7.0 calls `YAML.safe_load(yaml, [Symbol])`, which Psych 4
# (Ruby 3.1+) made keyword-only — it raises while loading a map, so the suite cannot run
# against it. The fork carries the fix (PR #1). The gemspec keeps the version dependency
# so the gem installs normally; this pins the source the suite actually runs against.
gem "crystalball", git: "https://github.com/newbray/crystalball.git", ref: "1dcd60df6068d03b51812726a9ff5b34563e121b"
