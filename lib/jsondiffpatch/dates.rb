# frozen_string_literal: true

require "date"

module JsonDiffPatch
  # Turning ISO 8601 strings back into times, like jsondiffpatch's dateReviver.
  module Dates
    ISO = /\A(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d*))?(Z|([+-])(\d{2}):(\d{2}))\z/

    module_function

    # A UTC Time for an ISO 8601 string, otherwise +value+ unchanged. Like
    # jsondiffpatch's dateReviver, the offset is ignored and the time is read
    # as UTC, with millisecond precision.
    def reviver(value)
      return value unless value.is_a?(String)

      m = ISO.match(value)
      return value unless m

      year, month, day, hour, minute, second = (1..6).map { |i| m[i].to_i }
      return value unless Date.valid_date?(year, month, day)

      millis = m[7] && !m[7].empty? ? m[7].to_i : 0
      Time.utc(year, month, day) + (hour * 3600) + (minute * 60) + second + Rational(millis, 1000)
    end

    # Apply #reviver to every string inside +value+ (hashes and arrays are rebuilt).
    # Use it on parsed JSON: +JsonDiffPatch.revive_dates(JSON.parse(text))+.
    def revive(value)
      case value
      when Hash then value.to_h { |k, v| [k, revive(v)] }
      when Array then value.map { |v| revive(v) }
      else reviver(value)
      end
    end
  end
end
