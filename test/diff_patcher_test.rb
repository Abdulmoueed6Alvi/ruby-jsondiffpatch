# frozen_string_literal: true

require_relative "test_helper"

class DiffPatcherTest < Minitest::Test
  def enc(value) = JSON.generate(value)
  def j(text) = JSON.parse(text)

  def test_readme_example
    left = { "name" => "Ada", "langs" => %w[en fr] }
    right = { "name" => "Ada Lovelace", "langs" => %w[en fr it] }
    delta = JsonDiffPatch.diff(left, right)
    assert_equal '{"name":["Ada","Ada Lovelace"],"langs":{"2":["it"],"_t":"a"}}', enc(delta)
    assert_equal right, JsonDiffPatch.patch(JsonDiffPatch.clone(left), delta)
    assert_equal left, JsonDiffPatch.unpatch(JsonDiffPatch.clone(right), delta)
    assert_equal '{"name":["Ada Lovelace","Ada"],"langs":{"_t":"a","_2":["it",0,0]}}', enc(JsonDiffPatch.reverse(delta))
  end

  def test_equal_values_give_nil
    assert_nil JsonDiffPatch.diff(j('{"a":[1,{"b":2}]}'), j('{"a":[1,{"b":2}]}'))
    assert_nil JsonDiffPatch.diff(1, 1.0)
    assert_nil JsonDiffPatch.diff("x", "x")
    assert_equal 5, JsonDiffPatch.patch(5, nil)
    assert_nil JsonDiffPatch.reverse(nil)
  end

  def test_scalars_and_types
    assert_equal [1, "1"], JsonDiffPatch.diff(1, "1")
    assert_equal [nil, 0], JsonDiffPatch.diff(nil, 0)
    assert_equal [[], {}], JsonDiffPatch.diff([], {})
    assert_equal [true, 1], JsonDiffPatch.diff(true, 1)
    assert_equal '{"a":[1,0,0],"b":[2]}', enc(JsonDiffPatch.diff({ "a" => 1 }, { "b" => 2 }))
  end

  def test_javascript_key_order
    delta = JsonDiffPatch.diff(j('{"b":1,"a":1,"10":1,"2":1}'), j('{"b":2,"a":2,"10":2,"2":2}'))
    assert_equal '{"2":[1,2],"10":[1,2],"b":[1,2],"a":[1,2]}', enc(delta)
  end

  def test_array_moves_with_object_hash
    dp = JsonDiffPatch.create(object_hash: ->(obj, _index) { obj["id"] })
    left = j('[{"id":1,"v":1},{"id":2,"v":2},{"id":3}]')
    right = j('[{"id":3},{"id":1,"v":9}]')
    delta = dp.diff(left, right)
    assert_equal '{"1":{"v":[1,9]},"_t":"a","_1":[{"id":2,"v":2},0,0],"_2":["",0,3]}', enc(delta)
    assert_equal right, dp.patch(JsonDiffPatch.clone(left), delta)
    assert_equal left, dp.unpatch(JsonDiffPatch.clone(right), delta)
    with_value = JsonDiffPatch.create(object_hash: ->(obj, _i) { obj["id"] }, include_value_on_move: true)
    assert_equal '[{"id":3},0,3]', enc(with_value.diff(left, right)["_2"])
  end

  def test_no_move_detection
    delta = JsonDiffPatch.create(detect_move: false).diff([1, 2, 3], [3, 1, 2])
    assert_equal '{"0":[3],"_t":"a","_2":[3,0,0]}', enc(delta)
  end

  def test_property_filter
    seen = []
    dp = JsonDiffPatch.create(property_filter: lambda { |name, context|
      seen << name
      assert_kind_of JsonDiffPatch::DiffContext, context
      name != "secret"
    })
    delta = dp.diff({ "a" => 1, "secret" => "x" }, { "a" => 2, "secret" => "y", "b" => 3 })
    assert_equal '{"a":[1,2],"b":[3]}', enc(delta)
    assert_equal %w[a secret a secret b], seen
  end

  def test_omit_removed_values
    dp = JsonDiffPatch.create(omit_removed_values: true)
    delta = dp.diff({ "a" => "long old value", "b" => [1, 2] }, { "a" => "new", "b" => [1] })
    assert_equal '{"a":[0,"new"],"b":{"_t":"a","_1":[0,0,0]}}', enc(delta)
    assert_equal({ "a" => "new", "b" => [1] }, dp.patch({ "a" => "long old value", "b" => [1, 2] }, delta))
  end

  def test_clone_diff_values
    value = { "x" => 1 }
    delta = JsonDiffPatch.create(clone_diff_values: true).diff({}, { "a" => value })
    value["x"] = 2
    assert_equal '{"a":[{"x":1}]}', enc(delta)
  end

  def test_symbol_keys
    left = { name: "Ada", tags: %w[a b] }
    right = { name: "Ada L", tags: %w[b a] }
    delta = JsonDiffPatch.diff(left, right)
    assert_equal({ name: ["Ada", "Ada L"], tags: { "_t" => "a", "_1" => ["", 0, 3] } }, delta)
    assert_equal right, JsonDiffPatch.patch(JsonDiffPatch.clone(left), delta)
    assert_equal left, JsonDiffPatch.unpatch(JsonDiffPatch.clone(right), delta)
  end

  def test_delta_from_javascript_json_applies
    left = j('{"items":[{"id":1},{"id":2},{"id":3}],"title":"x"}')
    delta = j('{"items":{"_t":"a","_1":[{"id":2},0,0],"_2":["",0,3]},"title":["x","y"],"new":[true]}')
    patched = JsonDiffPatch.patch(JsonDiffPatch.clone(left), delta)
    assert_equal '{"items":[{"id":3},{"id":1}],"title":"y","new":true}', enc(patched)
    assert_equal left, JsonDiffPatch.unpatch(patched, delta)
  end

  def test_patch_errors
    assert_raises(JsonDiffPatch::PatchError) { JsonDiffPatch.patch({}, [1, 2, 3, 4]) }
    assert_raises(JsonDiffPatch::PatchError) { JsonDiffPatch.patch("x", { "_t" => "a", "0" => [1] }) }
    assert_raises(JsonDiffPatch::PatchError) { JsonDiffPatch.patch({}, { "_t" => "zz" }) }
    assert_raises(JsonDiffPatch::PatchError) { JsonDiffPatch.patch([1], { "_t" => "a", "_0" => [1, 2] }) }
    assert_raises(TypeError) { JsonDiffPatch.diff({ "f" => 1 }, { "f" => -> {} }) }
  end

  def test_dates_and_regexps
    a = Time.utc(2024, 5, 1, 10, 30)
    b = Time.utc(2024, 5, 1, 10, 30)
    c = Time.utc(2025, 1, 1)
    assert_nil JsonDiffPatch.diff({ "d" => a }, { "d" => b })
    assert_equal [a, c], JsonDiffPatch.diff(a, c)
    revived = JsonDiffPatch.revive_dates(j('{"at":"2024-05-01T10:30:00.250Z","n":"hello","bad":"2024-02-30T00:00:00Z"}'))
    assert_equal Time.utc(2024, 5, 1, 10, 30, Rational(250, 1000)), revived["at"]
    assert_equal "hello", revived["n"]
    assert_equal "2024-02-30T00:00:00Z", revived["bad"]
    assert_equal ["/ab/i", "/ab/s"], JsonDiffPatch.diff(/ab/i, /ab/m)
    assert_equal(/x/i, JsonDiffPatch.patch(/ab/, ["/ab/", "/x/i"]))
  end

  def test_json_patch_formatter
    delta = JsonDiffPatch.diff(j('{"a":1,"a/b":[1,2],"t~":"x"}'), j('{"a":2,"a/b":[1,2,3],"n":null}'))
    ops = JsonDiffPatch::Formatters::JsonPatch.format(delta)
    assert_equal '[{"op":"replace","path":"/a","value":2},{"op":"add","path":"/a~1b/2","value":3},' \
                 '{"op":"remove","path":"/t~0"},{"op":"add","path":"/n","value":null}]', enc(ops)
    moves = JsonDiffPatch::Formatters::JsonPatch.format(JsonDiffPatch.diff([1, 2, 3, 4, 5], [5, 1, 2, 3, 4]))
    assert_equal '[{"op":"move","from":"/4","path":"/0"}]', enc(moves)
  end

  def test_text_diffs
    skip "diff_match_patch_es is not installed" unless text_diff_available?

    dp = JsonDiffPatch.create(text_diff: true)
    long = "The quick brown fox jumps over the lazy dog. Pack my box with five dozen liquor jugs."
    changed = long.sub("lazy", "sleepy")
    delta = dp.diff(long, changed)
    assert_equal JsonDiffPatch::DiffPatcher::TEXT_DIFF, delta[2]
    assert_equal changed, dp.patch(long, delta)
    assert_equal long, dp.unpatch(changed, delta)
    assert_equal %w[short shorter], dp.diff("short", "shorter")
  end
end
