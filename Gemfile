# frozen_string_literal: true

source "https://rubygems.org"

gemspec

gem "minitest", "~> 5.20"
gem "rake", "~> 13.0"
# Optional at runtime: needed only for text_diff: true (it needs Ruby 3.3+).
# The text diff tests are skipped without it.
gem "diff_match_patch_es", "~> 3.0" if RUBY_VERSION >= "3.3"
