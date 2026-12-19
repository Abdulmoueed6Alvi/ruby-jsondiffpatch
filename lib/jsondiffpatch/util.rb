# frozen_string_literal: true

require "date"

module JsonDiffPatch
  # Stands for JavaScript's +undefined+: a key that is not there.
  MISSING = Object.new
  def MISSING.inspect
    "JsonDiffPatch::MISSING"
  end

  def MISSING.to_s
    inspect
  end
  MISSING.freeze

  # Small helpers that reproduce the JavaScript behaviour jsondiffpatch relies on.
  # @api private
  module Util
    module_function

    PRIMITIVES = %w[number string boolean null].freeze

    # JavaScript's typeof for each kind: arrays, dates and regexps are "object".
    JS_TYPEOF = {
      "null" => "null", "boolean" => "boolean", "number" => "number", "string" => "string",
      "array" => "object", "object" => "object", "date" => "object", "regexp" => "object", "other" => "object"
    }.freeze

    # The JavaScript-style type of a JSON-like value: null, boolean, number,
    # string, array, object, date, regexp, or other.
    def kind(value)
      case value
      when nil then "null"
      when true, false then "boolean"
      when Numeric then "number"
      when String, Symbol then "string"
      when Array then "array"
      when Hash then "object"
      when Time, Date then "date"
      when Regexp then "regexp"
      else "other"
      end
    end

    # JavaScript's typeof, where null is an "object".
    def js_typeof(value)
      value.nil? ? "object" : JS_TYPEOF.fetch(kind(value))
    end

    # JavaScript's ===: primitives compare by value, containers by identity.
    def strict_equal?(a, b)
      ka = kind(a)
      kb = kind(b)
      if PRIMITIVES.include?(ka) || PRIMITIVES.include?(kb)
        return false if ka != kb
        return false if ka == "number" && ((a.is_a?(Float) && a.nan?) || (b.is_a?(Float) && b.nan?))

        return a == b
      end
      a.equal?(b)
    end

    # Length of +text+ in UTF-16 code units, as JavaScript's String#length counts it.
    def js_length(text)
      text = text.to_s
      text.length + text.each_char.count { |ch| ch.ord > 0xFFFF }
    end

    def array_index?(key)
      return key >= 0 && key < 4_294_967_295 if key.is_a?(Integer)

      text = key.is_a?(Symbol) ? key.to_s : key
      text.is_a?(String) && text.match?(/\A(?:0|[1-9][0-9]*)\z/) && text.to_i < 4_294_967_295
    end

    # Keys in the order of JavaScript's Object.keys: integer-like keys first, ascending.
    def js_key_order(keys)
      keys = keys.to_a
      numeric = keys.select { |k| array_index?(k) }
      return keys if numeric.empty?

      numeric.sort_by { |k| k.to_s.to_i } + keys.reject { |k| array_index?(k) }
    end

    # +hash+ with its keys in JavaScript order (rebuilt only when needed).
    def js_ordered(hash)
      order = js_key_order(hash.keys)
      return hash if order == hash.keys

      order.to_h { |k| [k, hash[k]] }
    end

    # Render a Regexp like JavaScript's RegExp#toString. Ruby's MULTILINE
    # (dot matches newline) is JavaScript's "s" flag.
    def regexp_to_string(pattern)
      flags = +""
      flags << "i" if pattern.options.anybits?(Regexp::IGNORECASE)
      flags << "s" if pattern.options.anybits?(Regexp::MULTILINE)
      "/#{pattern.source}/#{flags}"
    end

    # Deep copy of a JSON-like value (hashes, arrays, strings, dates, regexps).
    def deep_clone(value)
      case value
      when Array then value.map { |v| deep_clone(v) }
      when Hash then value.to_h { |k, v| [k, deep_clone(v)] }
      when String then value.dup
      when Time then value.dup
      when Regexp then Regexp.new(value.source, value.options)
      else value
      end
    end

    # A stable sort (Ruby's sort_by is not stable; JavaScript's sort is).
    def stable_sort_by(items, &block)
      items.each_with_index.sort_by { |item, i| [block.call(item), i] }.map(&:first)
    end

    def callable?(value)
      value.is_a?(Proc) || value.is_a?(Method) || value.is_a?(UnboundMethod)
    end
  end
end
