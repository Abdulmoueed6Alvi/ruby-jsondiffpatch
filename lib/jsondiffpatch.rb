# frozen_string_literal: true

require_relative "jsondiffpatch/version"
require_relative "jsondiffpatch/util"
require_relative "jsondiffpatch/lcs"
require_relative "jsondiffpatch/diff_patcher"
require_relative "jsondiffpatch/moves"
require_relative "jsondiffpatch/dates"
require_relative "jsondiffpatch/formatters/json_patch"

# Diff and patch JSON-like Ruby values, compatible with jsondiffpatch (JavaScript).
#
#   left  = { "name" => "Ada", "langs" => ["en", "fr"] }
#   right = { "name" => "Ada Lovelace", "langs" => ["en", "fr", "it"] }
#   delta = JsonDiffPatch.diff(left, right)
#   # => { "name" => ["Ada", "Ada Lovelace"], "langs" => { "2" => ["it"], "_t" => "a" } }
#   JsonDiffPatch.patch(JsonDiffPatch.clone(left), delta) == right    # => true
#   JsonDiffPatch.unpatch(JsonDiffPatch.clone(right), delta) == left  # => true
module JsonDiffPatch
  class << self
    # A DiffPatcher with options (object_hash:, text_diff:, ...).
    def create(**options)
      DiffPatcher.new(**options)
    end

    # The delta that turns +left+ into +right+, or nil when they are equal.
    def diff(left, right)
      default.diff(left, right)
    end

    # Apply +delta+ to +left+ (hashes and arrays are changed in place) and return the result.
    def patch(left, delta)
      default.patch(left, delta)
    end

    # Undo +delta+ on +right+ (hashes and arrays are changed in place) and return the result.
    def unpatch(right, delta)
      default.unpatch(right, delta)
    end

    # The delta that undoes +delta+.
    def reverse(delta)
      default.reverse(delta)
    end

    # A deep copy of a JSON-like value.
    def clone(value)
      Util.deep_clone(value)
    end

    # Turn ISO 8601 strings inside parsed JSON back into Time values.
    def revive_dates(value)
      Dates.revive(value)
    end

    private

    def default
      @default ||= DiffPatcher.new
    end
  end
end
