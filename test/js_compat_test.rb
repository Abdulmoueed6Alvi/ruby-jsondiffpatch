# frozen_string_literal: true

# Compares this gem with jsondiffpatch 0.7.7, the JavaScript library it ports,
# by running test/js/compat.mjs with Node.js. Skipped when Node.js or the npm
# package are missing (install with: cd test/js && npm install). Set
# JSONDIFFPATCH_REQUIRE_JS=1 to make a missing setup an error, as CI does.

require_relative "test_helper"
require "open3"

class JsCompatTest < Minitest::Test
  JS_DIR = File.expand_path("js", __dir__)
  HAVE_JS = system("node --version", out: File::NULL, err: File::NULL) &&
            File.directory?(File.join(JS_DIR, "node_modules", "jsondiffpatch"))
  HAVE_DMP = text_diff_available?

  WORDS = ["alpha", "beta", "gamma", "δέλτα", "東京", "café", "naïve", "x", "", "a/b", "c~d", "10", "2", "_t", "id"].freeze
  # jsondiffpatch cannot patch objects that have a "_t" key (it marks array deltas).
  KEYS = (WORDS - ["_t"] + %w[k1 k2 k3 nested]).freeze
  LONG_TEXT = "The quick brown fox jumps over the lazy dog. Pack my box with five dozen liquor jugs. " \
              "How vexingly quick daft zebras jump! Sphinx of black quartz, judge my vow. "

  OPTION_SETS = [
    {},
    { "object_hash_key" => "id" },
    { "object_hash_key" => "id", "include_value_on_move" => true },
    { "detect_move" => false },
    { "object_hash_key" => "id", "detect_move" => false },
    { "match_by_position" => true },
    { "match_by_position" => false },
    { "object_hash_index" => true },
    { "exclude" => %w[k2 _t] },
    { "omit_removed_values" => true, "object_hash_key" => "id" }
  ] + (HAVE_DMP ? [{ "text_diff" => true }, { "text_diff" => true, "text_diff_min_length" => 20, "object_hash_key" => "id" }] : [])

  HANDPICKED = [
    { "left" => [1, 2, 3, 4, 5], "right" => [5, 1, 2, 3, 4] },
    { "left" => [1, 2, 3, 4, 5, 6, 7], "right" => [7, 3, 1, 6, 2, 5, 4] },
    { "left" => %w[a b c d], "right" => %w[d c b a] },
    { "left" => [1, 2, 3], "right" => [1, 2, 3, 4, 5] },
    { "left" => [1, 2, 3, 4, 5], "right" => [1, 5] },
    { "left" => [{ "id" => 1, "v" => 1 }, { "id" => 2, "v" => 2 }, { "id" => 3 }],
      "right" => [{ "id" => 3 }, { "id" => 1, "v" => 9 }], "options" => { "object_hash_key" => "id" } },
    { "left" => [{ "a" => 1 }, { "b" => 2 }], "right" => [{ "a" => 2 }, { "b" => 2 }, { "c" => 3 }] },
    { "left" => [nil, { "a" => 1 }], "right" => [{ "b" => 1 }, { "a" => 1 }] },
    { "left" => { "a/b" => 1, "c~d" => [1, 2] }, "right" => { "a/b" => 2, "c~d" => [2, 1] } },
    { "left" => { "10" => 1, "2" => 2, "b" => 3, "a" => 4 }, "right" => { "10" => 0, "2" => 0, "b" => 0, "a" => 0, "1" => 9 } },
    { "left" => 1, "right" => "1" },
    { "left" => true, "right" => 1 },
    { "left" => [], "right" => {} },
    { "left" => nil, "right" => { "a" => nil } },
    { "left" => { "x" => [1, [2, [3, 4]]] }, "right" => { "x" => [1, [2, [4, 3, 5]]] } },
    { "left" => LONG_TEXT, "right" => LONG_TEXT.sub("lazy", "sleepy"), "options" => { "text_diff" => true } },
    { "left" => { "t" => LONG_TEXT * 3 }, "right" => { "t" => (LONG_TEXT * 3).gsub("box", "crate") },
      "options" => { "text_diff" => true } },
    { "left" => "short", "right" => "shorter", "options" => { "text_diff" => true } }
  ].freeze

  def setup
    return if HAVE_JS
    raise "Node.js and test/js/node_modules/jsondiffpatch are required" if ENV["JSONDIFFPATCH_REQUIRE_JS"]

    skip "Node.js or the jsondiffpatch npm package is not installed"
  end

  # jsondiffpatch caches its text-diff engine once any instance uses it, so
  # scenarios with and without text diffs run in separate processes.
  def run_js(scenarios)
    groups = scenarios.each_index.partition { |i| !(scenarios[i]["options"] || {})["text_diff"] }
    results = Array.new(scenarios.length)
    groups.each do |group|
      next if group.empty?

      out, err, status = Open3.capture3("node", "compat.mjs", stdin_data: JSON.generate(group.map { |i| scenarios[i] }),
                                                              chdir: JS_DIR)
      raise "compat.mjs failed: #{err}" unless status.success?

      group.zip(JSON.parse(out)).each { |i, res| results[i] = res }
    end
    results
  end

  def make_patcher(options)
    kwargs = {}
    if options.key?("object_hash_key")
      key = options["object_hash_key"]
      kwargs[:object_hash] = ->(obj, _index) { obj.is_a?(Hash) ? obj[key] : nil }
    end
    kwargs[:object_hash] = ->(_obj, index) { "$$index:#{index}" } if options["object_hash_index"]
    kwargs[:match_by_position] = options["match_by_position"] if options.key?("match_by_position")
    kwargs[:detect_move] = options["detect_move"] if options.key?("detect_move")
    kwargs[:include_value_on_move] = options["include_value_on_move"] if options.key?("include_value_on_move")
    kwargs[:text_diff] = true if options["text_diff"]
    kwargs[:text_diff_min_length] = options["text_diff_min_length"] if options.key?("text_diff_min_length")
    if options.key?("exclude")
      names = options["exclude"]
      kwargs[:property_filter] = ->(name, _context) { !names.include?(name) }
    end
    kwargs[:omit_removed_values] = true if options["omit_removed_values"]
    JsonDiffPatch.create(**kwargs)
  end

  # -- random documents and edits -------------------------------------------------

  def rand_scalar(rng)
    r = rng.rand
    return rng.rand(-5..50) if r < 0.2
    return rng.rand(-10.0..10.0).round(3) if r < 0.3
    return [true, false].sample(random: rng) if r < 0.4
    return nil if r < 0.45
    return LONG_TEXT[0, rng.rand(40..LONG_TEXT.length)] if r < 0.55

    WORDS.sample(random: rng)
  end

  def rand_value(rng, depth, next_id)
    r = rng.rand
    return rand_scalar(rng) if depth > 3 || r < 0.5
    return Array.new(rng.rand(0..7)) { rand_value(rng, depth + 1, next_id) } if r < 0.75

    if r < 0.85 # array of objects with ids
      return Array.new(rng.rand(0..6)) do
        next_id[0] += 1
        { "id" => next_id[0], "name" => WORDS.sample(random: rng), "v" => rand_scalar(rng) }
      end
    end
    obj = {}
    rng.rand(0..6).times { obj[KEYS.sample(random: rng)] = rand_value(rng, depth + 1, next_id) }
    obj
  end

  def mutate(rng, value, next_id, depth = 0)
    case value
    when Hash
      out = {}
      value.each do |k, v|
        r = rng.rand
        next if r < 0.15 # removed

        out[k] = r < 0.5 ? mutate(rng, v, next_id, depth + 1) : v
      end
      out[(KEYS + %w[new1 new2]).sample(random: rng)] = rand_value(rng, depth + 1, next_id) if rng.rand < 0.4
      out
    when Array
      items = value.map { |v| rng.rand < 0.3 ? mutate(rng, v, next_id, depth + 1) : v }
      rng.rand(0..3).times do
        op = rng.rand
        if op < 0.3 && !items.empty?
          items.delete_at(rng.rand(items.length))
        elsif op < 0.6
          items.insert(rng.rand(0..items.length), rand_value(rng, depth + 1, next_id))
        elsif !items.empty?
          item = items.delete_at(rng.rand(items.length))
          items.insert(rng.rand(0..items.length), item)
        end
      end
      items
    when String
      if value.length > 30 && rng.rand < 0.7
        cut = rng.rand(value.length)
        return value[0, cut] + [" brave new ", "", "!", " lazy "].sample(random: rng) + (value[(cut + 5)..] || "")
      end
      rng.rand < 0.6 ? rand_scalar(rng) : value
    else
      rng.rand < 0.6 ? rand_scalar(rng) : value
    end
  end

  def make_scenarios(count, seed)
    rng = Random.new(seed)
    Array.new(count) do |i|
      next_id = [0]
      left = rand_value(rng, 0, next_id)
      if rng.rand < 0.7
        left = { "root" => left, "list" => rand_value(rng, 2, next_id), "objs" => rand_value(rng, 3, next_id) }
      end
      right = mutate(rng, Marshal.load(Marshal.dump(left)), next_id)
      { "left" => left, "right" => right, "options" => OPTION_SETS[i % OPTION_SETS.length] }
    end
  end

  def deep(value) = Marshal.load(Marshal.dump(value))

  # assert_equal that also accepts nil (Minitest wants assert_nil for that).
  def assert_value(expected, actual, message = nil)
    expected.nil? ? assert_nil(actual, message) : assert_equal(expected, actual, message)
  end

  def ruby_results(scenario)
    options = scenario["options"] || {}
    dp = make_patcher(options)
    res = {}
    delta = dp.diff(deep(scenario["left"]), deep(scenario["right"]))
    res["delta"] = delta
    unless delta.nil?
      unless options["omit_removed_values"]
        res["reverse"] = dp.reverse(deep(delta))
        res["unpatched"] = dp.unpatch(deep(scenario["right"]), deep(delta))
      end
      res["patched"] = dp.patch(deep(scenario["left"]), deep(delta))
      begin
        res["jsonpatch"] = JsonDiffPatch::Formatters::JsonPatch.format(deep(delta))
      rescue ArgumentError
        res["jsonpatch_error"] = true
      end
    end
    res
  rescue StandardError => e
    { "error" => e.inspect }
  end

  # Order every hash the way JavaScript orders object keys, and write whole
  # floats as JavaScript does (2.0 -> 2).
  def js_like(value)
    case value
    when Hash then JsonDiffPatch::Util.js_key_order(value.keys).to_h { |k| [k, js_like(value[k])] }
    when Array then value.map { |v| js_like(v) }
    when Float then value.finite? && value == value.round ? value.to_i : value
    else value
    end
  end

  def check(scenarios)
    scenarios = scenarios.reject { |s| !HAVE_DMP && (s["options"] || {})["text_diff"] }
    js_results = run_js(scenarios)
    mismatches = []
    fixed = []
    scenarios.zip(js_results).each_with_index do |(s, js), i|
      rb = ruby_results(s)
      if js.key?("error") && !rb.key?("error") && rb["unpatched"] == s["left"]
        # jsondiffpatch failed to unpatch (wrong reversed index); this gem did not.
        mismatches << [i, "delta", s, rb["delta"], js["delta"]] if js["delta"] != rb["delta"]
        fixed << i
        next
      end
      if js.key?("error") || rb.key?("error")
        mismatches << [i, "error", s, rb["error"], js["error"]]
        next
      end
      broke = false
      %w[delta reverse patched unpatched jsonpatch jsonpatch_error].each do |key|
        next if rb[key] == js[key]

        if %w[reverse unpatched].include?(key) && js["unpatched"] != s["left"] && rb["unpatched"] == s["left"]
          # jsondiffpatch reversed this array delta wrongly; this gem fixes that.
          fixed << i
          next
        end
        mismatches << [i, key, s, rb[key], js[key]]
        broke = true
        break
      end
      next if broke

      # Same key order too, so the JSON text is identical.
      rb_json = JSON.generate(js_like(rb["delta"]))
      if js["delta_json"] != "null" && rb_json != js["delta_json"]
        mismatches << [i, "delta key order", s, rb_json, js["delta_json"]]
      end
    end
    assert_empty mismatches, mismatches.first(2).inspect
    assert_operator fixed.uniq.length, :<=, [2, scenarios.length / 10].max, "scenarios where jsondiffpatch's reverse failed: #{fixed.uniq}"
  end

  def test_handpicked
    check(HANDPICKED)
  end

  [1, 2, 3].each do |seed|
    define_method("test_random_documents_seed_#{seed}") { check(make_scenarios(240, seed)) }
  end

  def test_ruby_deltas_apply_in_javascript
    scenarios = make_scenarios(120, 9).reject { |s| !HAVE_DMP && (s["options"] || {})["text_diff"] }
    scenarios.each { |s| s["foreign_delta"] = make_patcher(s["options"] || {}).diff(deep(s["left"]), deep(s["right"])) }
    js_reverse_bug = 0
    run_js(scenarios).zip(scenarios).each do |js, s|
      next if s["foreign_delta"].nil?

      assert((s["options"] || {})["omit_removed_values"] || js["foreign_patched"] == s["right"])
      next if (s["options"] || {})["omit_removed_values"] || js["foreign_unpatched"] == s["left"]

      # jsondiffpatch's reverse picks a wrong index for some array deltas (its
      # unpatch of its own, identical delta fails too); this gem's unpatch works.
      dp = make_patcher(s["options"] || {})
      assert_value s["left"], dp.unpatch(deep(s["right"]), deep(s["foreign_delta"]))
      js_reverse_bug += 1
    end
    assert_operator js_reverse_bug, :<=, 3
  end

  def test_round_trip_for_every_option_set
    make_scenarios(400, 42).each do |s|
      options = s["options"] || {}
      next if options["exclude"] || (options["text_diff"] && !HAVE_DMP)

      dp = make_patcher(options)
      delta = dp.diff(s["left"], s["right"])
      assert_value s["right"], dp.patch(deep(s["left"]), deep(delta))
      next if options["omit_removed_values"]

      assert_value s["left"], dp.unpatch(deep(s["right"]), deep(delta))
      assert_value delta, dp.reverse(dp.reverse(delta))
    end
  end
end
