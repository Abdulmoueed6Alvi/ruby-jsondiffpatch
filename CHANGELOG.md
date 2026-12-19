# Changelog

All notable changes to this project are documented in this file. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [0.1.0] - 2026-12-19

### Added

- `JsonDiffPatch.diff`, `patch`, `unpatch`, `reverse`, `clone` and `create`, ported from jsondiffpatch 0.7.7, with
  the same delta format: object and array deltas, array moves, `object_hash`, `match_by_position`,
  `property_filter`, `clone_diff_values`, `omit_removed_values` and text diffs (with the optional
  `diff_match_patch_es` gem).
- `JsonDiffPatch::Formatters::JsonPatch.format` for JSON Patch (RFC 6902) output.
- `JsonDiffPatch.revive_dates` for ISO 8601 strings in parsed JSON.
- Tests that run the same scenarios in jsondiffpatch with Node.js and compare every result.

[0.1.0]: https://github.com/Abdulmoueed6Alvi/ruby-jsondiffpatch/releases/tag/v0.1.0
