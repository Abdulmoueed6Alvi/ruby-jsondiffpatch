# jsondiffpatch for Ruby

[![CI](https://github.com/Abdulmoueed6Alvi/ruby-jsondiffpatch/actions/workflows/ci.yml/badge.svg)](https://github.com/Abdulmoueed6Alvi/ruby-jsondiffpatch/actions/workflows/ci.yml)
[![Gem Version](https://img.shields.io/gem/v/jsondiffpatch.svg)](https://rubygems.org/gems/jsondiffpatch)
[![license](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Diff and patch JSON-like Ruby values (hashes, arrays, strings, numbers), with array move detection, matching of
objects by key, reverse and unpatch, text diffs and JSON Patch output. A faithful port of
[jsondiffpatch](https://github.com/benjamine/jsondiffpatch): deltas use the same format, so a delta made in a Rails
app can be applied, undone or shown with jsondiffpatch's HTML formatter in the browser, and the other way round.

```ruby
require "jsondiffpatch"

left  = { "name" => "Ada", "langs" => ["en", "fr"] }
right = { "name" => "Ada Lovelace", "langs" => ["en", "fr", "it"] }

delta = JsonDiffPatch.diff(left, right)
# => { "name" => ["Ada", "Ada Lovelace"], "langs" => { "2" => ["it"], "_t" => "a" } }

JsonDiffPatch.patch(JsonDiffPatch.clone(left), delta)    # => right
JsonDiffPatch.unpatch(JsonDiffPatch.clone(right), delta) # => left
JsonDiffPatch.reverse(delta)                             # the delta that undoes it
```

## Why

jsondiffpatch is the JavaScript standard for JSON deltas: audit logs, undo history, syncing documents between a
client and a server, and its HTML and annotated views of what changed. Ruby has good diff gems (`hashdiff`,
`json-diff`), but each has its own format, so a Ruby backend could not create or apply the deltas its jsondiffpatch
frontend sends. No gem implemented the jsondiffpatch format until this one.

- **Same deltas as jsondiffpatch 0.7.7.** The tests diff, patch, reverse and unpatch about 840 random documents with
  every option set in both Ruby and Node.js and compare every result, down to the order of keys in the JSON.
- **Smart arrays.** Items are matched by a key you choose (`object_hash`), moves are detected and stored as moves,
  and long strings can be stored as text diffs.
- **A small fix.** jsondiffpatch sometimes reverses array deltas wrongly when several items were inserted, so its
  unpatch fails; this gem computes those indices directly and unpatches correctly, with the same delta format.
- **No runtime dependencies.** Ruby 3.0 or newer. Text diffs use the optional `diff_match_patch_es` gem
  (Ruby 3.3 or newer).

## Install

```sh
bundle add jsondiffpatch
# For text diffs of long strings (optional, Ruby 3.3+):
bundle add diff_match_patch_es
```

## Usage

### Options

```ruby
differ = JsonDiffPatch.create(
  object_hash: ->(item, index) { item["id"] },  # match objects in arrays by id
  detect_move: true,                            # default
  include_value_on_move: false,                 # default: moved items are stored as ["", new_index, 3]
  text_diff: true,                              # line/character diffs for long strings
  text_diff_min_length: 60,                     # default, in UTF-16 units as in JavaScript
  property_filter: ->(name, context) { name != "updated_at" },  # ignore some properties
  clone_diff_values: false,                     # true: copy values into the delta
  omit_removed_values: false                    # true: smaller deltas that cannot be reversed
)

left  = { "items" => [{ "id" => 1, "v" => 1 }, { "id" => 2 }, { "id" => 3 }] }
right = { "items" => [{ "id" => 3 }, { "id" => 1, "v" => 9 }] }
differ.diff(left, right)
# => { "items" => { "1" => { "v" => [1, 9] }, "_t" => "a", "_1" => [{ "id" => 2 }, 0, 0], "_2" => ["", 0, 3] } }
```

Use the same options with jsondiffpatch in JavaScript (`objectHash`, `arrays.detectMove`, `textDiff.minLength`,
`propertyFilter`, `omitRemovedValues`) and both sides produce the same deltas.

### Patching

`patch` and `unpatch` change hashes and arrays in place and return the result, like jsondiffpatch. Pass a copy
(`JsonDiffPatch.clone(value)`) when you need to keep the original.

Deltas are plain hashes and arrays, so they go to and from JSON as they are:

```ruby
delta = JSON.parse(params[:delta])        # sent by jsondiffpatch in the browser
document = JsonDiffPatch.patch(document, delta)

render json: JsonDiffPatch.diff(old_version, new_version)   # jsondiffpatch.patch() applies it
```

`JsonDiffPatch::PatchError` is raised for a delta that does not fit the value.

### JSON Patch (RFC 6902)

```ruby
JsonDiffPatch::Formatters::JsonPatch.format(JsonDiffPatch.diff({ "a" => 1, "tags" => ["x"] }, { "a" => 2, "tags" => ["x", "y"] }))
# => [{ "op" => "replace", "path" => "/a", "value" => 2 }, { "op" => "add", "path" => "/tags/1", "value" => "y" }]
```

Array moves become `move` operations. JSON Patch cannot express text diffs, so `format` raises `ArgumentError`
for deltas made with `text_diff: true`.

### Dates, symbols and regexps

- `Time` and `Date` values are compared by value. JSON has no dates, so after `JSON.parse`, use
  `JsonDiffPatch.revive_dates(data)` to turn ISO 8601 strings back into `Time` values, like jsondiffpatch's
  `dateReviver`.
- Hashes with symbol keys work too; the delta then uses the same symbol keys for object properties.
- `Regexp` values are diffed as their JavaScript text (`/ab/i`). Ruby's `m` flag (dot matches newline) is written as
  JavaScript's `s` flag.

### The delta format

| Delta | Meaning |
|---|---|
| `[new_value]` | added |
| `[old_value, new_value]` | replaced |
| `[old_value, 0, 0]` | deleted |
| `["@@ -1,5 +1,6 @@...", 0, 2]` | text diff |
| `{ "key" => delta, ... }` | changes inside an object |
| `{ "_t" => "a", "1" => delta, "_3" => [old, 0, 0], "_4" => ["", 1, 3] }` | changes inside an array: `"1"` is an index in the new array, `"_3"` in the old one, and `["", 1, 3]` moves an item to index 1 |

See [jsondiffpatch's delta format](https://github.com/benjamine/jsondiffpatch/blob/master/docs/deltas.md) for the
details.

## Development

```sh
bundle install
cd test/js && npm install && cd ../..   # jsondiffpatch 0.7.7, for the compatibility tests
bundle exec rake test
```

The compatibility tests are skipped when Node.js or the npm package are missing.

## License

MIT. This gem is a port of [jsondiffpatch](https://github.com/benjamine/jsondiffpatch) by Benjamin Eidelman, also MIT
licensed; both notices are in [LICENSE](LICENSE).
