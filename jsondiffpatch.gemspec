# frozen_string_literal: true

require_relative "lib/jsondiffpatch/version"

Gem::Specification.new do |spec|
  spec.name = "jsondiffpatch"
  spec.version = JsonDiffPatch::VERSION
  spec.authors = ["Abdul Moueed Alvi"]
  spec.summary = "Diff and patch JSON in Ruby, compatible with jsondiffpatch (JavaScript)."
  spec.description = "Diffs hashes and arrays into jsondiffpatch deltas, with array move detection, object " \
                     "matching by key, reverse/unpatch, text diffs and JSON Patch (RFC 6902) output. Deltas " \
                     "made in Ruby apply in jsondiffpatch in the browser, and the other way round."
  spec.homepage = "https://github.com/Abdulmoueed6Alvi/ruby-jsondiffpatch"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.0"

  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*.rb"] + %w[README.md LICENSE CHANGELOG.md]
  spec.require_paths = ["lib"]
end
