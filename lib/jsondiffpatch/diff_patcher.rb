# frozen_string_literal: true

module JsonDiffPatch
  # A delta cannot be applied or reversed.
  class PatchError < StandardError; end

  # A text diff is needed but the diff_match_patch_es gem is not installed.
  class TextDiffUnavailableError < StandardError; end

  # What a +property_filter+ receives besides the property name: the two
  # objects being compared, the context of the enclosing object (nil at the
  # top) and this object's property or index in it.
  DiffContext = Struct.new(:left, :right, :parent, :child_name)

  # Computes and applies deltas between JSON-like Ruby values (hashes, arrays,
  # strings, numbers, booleans, nil, plus Time/Date and Regexp).
  #
  # Deltas use jsondiffpatch's format, so they can be exchanged with the
  # JavaScript library: a delta made here can be applied, reversed or shown by
  # jsondiffpatch in a browser, and the other way round.
  class DiffPatcher
    ARRAY_MOVE = 3
    TEXT_DIFF = 2
    DEFAULT_MIN_LENGTH = 60
    UNSAFE_KEYS = ["__proto__", :__proto__].freeze

    attr_reader :object_hash, :match_by_position, :detect_move, :include_value_on_move, :text_diff,
                :text_diff_min_length, :property_filter, :clone_diff_values, :omit_removed_values

    # @param object_hash [Proc, nil] +->(item, index) { key }+ identifying objects inside arrays
    #   (for example +->(o, _) { o["id"] }+), so moved or edited items are matched instead of
    #   replaced. Return nil when an item has no key.
    # @param match_by_position [Boolean, nil] without object_hash, match objects in arrays by
    #   position. By default this is decided per array, as jsondiffpatch does.
    # @param detect_move [Boolean] detect items that moved inside arrays (default true)
    # @param include_value_on_move [Boolean] keep a moved item's value in the delta (default false)
    # @param text_diff [Boolean] make line/character diffs of long strings with the
    #   diff_match_patch_es gem (default false, like jsondiffpatch's default entry point)
    # @param text_diff_min_length [Integer] shorter strings (in UTF-16 units) are replaced whole
    # @param property_filter [Proc, nil] +->(name, context) { bool }+, false to ignore a property
    # @param clone_diff_values [Boolean, Proc] copy values put in the delta (true, or a copy proc)
    # @param omit_removed_values [Boolean] leave old values out of the delta; smaller deltas that
    #   cannot be reversed or unpatched
    def initialize(object_hash: nil, match_by_position: nil, detect_move: true, include_value_on_move: false,
                   text_diff: false, text_diff_min_length: DEFAULT_MIN_LENGTH, property_filter: nil,
                   clone_diff_values: false, omit_removed_values: false)
      @object_hash = object_hash
      @match_by_position = match_by_position
      @detect_move = detect_move
      @include_value_on_move = include_value_on_move
      @text_diff = text_diff
      @text_diff_min_length = text_diff_min_length.to_i.positive? ? text_diff_min_length : DEFAULT_MIN_LENGTH
      @property_filter = property_filter
      @clone_diff_values = clone_diff_values
      @omit_removed_values = omit_removed_values
    end

    # The delta that turns +left+ into +right+, or nil when they are equal.
    def diff(left, right)
      none(diff_values(left, right, nil, nil))
    end

    # Apply +delta+ to +left+ and return the result. Like jsondiffpatch, hashes
    # and arrays inside +left+ are changed in place; pass +JsonDiffPatch.clone(left)+
    # to keep the original.
    def patch(left, delta)
      return left if delta.nil?

      none(patch_value(left, delta))
    end

    # The delta that undoes +delta+.
    def reverse(delta)
      return nil if delta.nil?

      none(reverse_delta(delta, nil))
    end

    # Undo +delta+ on +right+ (changes hashes and arrays in place, like #patch).
    def unpatch(right, delta)
      patch(right, reverse(delta))
    end

    def inspect
      "#<JsonDiffPatch::DiffPatcher detect_move=#{@detect_move} text_diff=#{@text_diff}>"
    end

    private

    def none(value)
      value.equal?(MISSING) ? nil : value
    end

    # -- diff ---------------------------------------------------------------

    # jsondiffpatch's prepareDeltaResult for a leaf delta.
    def prepare(result)
      if @omit_removed_values && result.length > 1 && (result.length == 2 || [0, ARRAY_MOVE].include?(result[2]))
        result[0] = 0
      end
      if @clone_diff_values
        copy = Util.callable?(@clone_diff_values) ? @clone_diff_values : Util.method(:deep_clone)
        [0, 1].each do |i|
          next unless i < result.length && !result[i].nil? && Util::JS_TYPEOF[Util.kind(result[i])] == "object"

          result[i] = copy.call(result[i])
        end
      end
      result
    end

    def diff_values(left, right, parent, name)
      if !left.equal?(MISSING) && !right.equal?(MISSING) && Util.strict_equal?(left, right)
        return MISSING
      end
      if left.equal?(MISSING)
        return MISSING if right.equal?(MISSING)
        raise TypeError, "functions are not supported" if Util.callable?(right)

        return prepare([right])
      end
      return prepare([left, 0, 0]) if right.equal?(MISSING)
      raise TypeError, "functions are not supported" if Util.callable?(left) || Util.callable?(right)

      lk = Util.kind(left)
      rk = Util.kind(right)
      lt = Util::JS_TYPEOF[lk]
      rt = Util::JS_TYPEOF[rk]
      return prepare([left, right]) if lt != rt || %w[boolean number].include?(lt)
      return prepare([left, right]) if (lk == "array") != (rk == "array")

      if lk == "regexp"
        return prepare([Util.regexp_to_string(left), Util.regexp_to_string(right)]) if rk == "regexp"

        return prepare([left, right])
      end
      if lk == "date"
        return MISSING if rk == "date" && left == right && left.instance_of?(right.class)

        return prepare([left, right])
      end
      return prepare([left, right]) if rk == "date"

      if lt == "string"
        left = left.to_s
        right = right.to_s
        if Util.js_length(left) < @text_diff_min_length || Util.js_length(right) < @text_diff_min_length || !@text_diff
          return prepare([left, right])
        end

        return prepare([text_engine.diff(left, right), 0, TEXT_DIFF])
      end
      return (left == right ? MISSING : prepare([left, right])) if lk == "other" || rk == "other"

      context = DiffContext.new(left, right, parent, name)
      lk == "object" ? diff_objects(left, right, context) : diff_arrays(left, right, context)
    end

    def diff_objects(left, right, context)
      children = []
      left.each do |name, value|
        next if @property_filter && !@property_filter.call(name, context)

        children << [name, value, right.fetch(name, MISSING)]
      end
      right.each do |name, value|
        next if @property_filter && !@property_filter.call(name, context)

        children << [name, MISSING, value] unless left.key?(name)
      end
      return MISSING if children.empty?

      result = nil
      children.each do |name, lv, rv|
        child = diff_values(lv, rv, context, name)
        next if child.equal?(MISSING)

        (result ||= {})[name] = child
      end
      result.nil? ? MISSING : Util.js_ordered(result)
    end

    # Caches object hashes and decides how array items match.
    class MatchContext
      attr_accessor :match_by_position, :hash_cache1, :hash_cache2
      attr_reader :object_hash

      def initialize(object_hash, match_by_position)
        @object_hash = object_hash
        @match_by_position = match_by_position
        @hash_cache1 = {}
        @hash_cache2 = {}
      end

      def match?(array1, array2, index1, index2)
        value1 = array1[index1]
        value2 = array2[index2]
        return true if Util.strict_equal?(value1, value2)
        return false if Util.js_typeof(value1) != "object" || Util.js_typeof(value2) != "object"
        return @match_by_position == true && index1 == index2 if @object_hash.nil?

        hash1 = @hash_cache1.key?(index1) ? @hash_cache1[index1] : (@hash_cache1[index1] = @object_hash.call(value1, index1))
        return false if hash1.nil?

        hash2 = @hash_cache2.key?(index2) ? @hash_cache2[index2] : (@hash_cache2[index2] = @object_hash.call(value2, index2))
        return false if hash2.nil?

        Util.strict_equal?(hash1, hash2)
      end
    end
    private_constant :MatchContext

    def arrays_have_match_by_ref?(array1, array2)
      array1.each_with_index do |v1, i1|
        array2.each_with_index do |v2, i2|
          return true if i1 != i2 && Util.strict_equal?(v1, v2)
        end
      end
      false
    end

    def diff_arrays(array1, array2, context)
      ctx = MatchContext.new(@object_hash, @match_by_position)
      len1 = array1.length
      len2 = array2.length
      children = [] # [index2, left item, right item]
      if len1.positive? && len2.positive? && ctx.object_hash.nil? && ![true, false].include?(ctx.match_by_position)
        ctx.match_by_position = !arrays_have_match_by_ref?(array1, array2)
      end

      common_head = 0
      while common_head < len1 && common_head < len2 && ctx.match?(array1, array2, common_head, common_head)
        children << [common_head, array1[common_head], array2[common_head]]
        common_head += 1
      end
      common_tail = 0
      while common_tail + common_head < len1 && common_tail + common_head < len2 &&
            ctx.match?(array1, array2, len1 - 1 - common_tail, len2 - 1 - common_tail)
        i1 = len1 - 1 - common_tail
        i2 = len2 - 1 - common_tail
        children << [i2, array1[i1], array2[i2]]
        common_tail += 1
      end

      if common_head + common_tail == len1
        result = nil
        if len1 != len2
          # a block of items was added
          result = { "_t" => "a" }
          (common_head...(len2 - common_tail)).each { |index| result[index.to_s] = prepare([array2[index]]) }
        end
        return collect_array(result, children, context)
      end
      if common_head + common_tail == len2
        # a block of items was removed
        result = { "_t" => "a" }
        (common_head...(len1 - common_tail)).each { |index| result["_#{index}"] = prepare([array1[index], 0, 0]) }
        return collect_array(result, children, context)
      end

      ctx.hash_cache1 = {}
      ctx.hash_cache2 = {}
      trimmed1 = array1[common_head...(len1 - common_tail)]
      trimmed2 = array2[common_head...(len2 - common_tail)]
      indices1, indices2 = Lcs.lcs(trimmed1, trimmed2, ctx.method(:match?))
      in_seq1 = indices1.to_h { |i| [i, true] }
      pos_in_seq2 = indices2.each_with_index.to_h
      removed_items = []
      result = { "_t" => "a" }
      (common_head...(len1 - common_tail)).each do |index|
        next if in_seq1.key?(index - common_head)

        result["_#{index}"] = prepare([array1[index], 0, 0])
        removed_items << index
      end

      (common_head...(len2 - common_tail)).each do |index|
        seq_pos = pos_in_seq2[index - common_head]
        if seq_pos.nil?
          is_move = false
          if @detect_move && !removed_items.empty?
            removed_items.each_with_index do |index1, k|
              item = result["_#{index1}"]
              next unless item && ctx.match?(trimmed1, trimmed2, index1 - common_head, index - common_head)

              item[1] = index
              item[2] = ARRAY_MOVE
              item[0] = "" unless @include_value_on_move
              children << [index, array1[index1], array2[index]]
              removed_items.delete_at(k)
              is_move = true
              break
            end
          end
          result[index.to_s] = prepare([array2[index]]) unless is_move
        else
          index1 = indices1[seq_pos] + common_head
          index2 = indices2[seq_pos] + common_head
          children << [index2, array1[index1], array2[index2]]
        end
      end
      collect_array(result, children, context)
    end

    def collect_array(result, children, context)
      children.each do |index, lv, rv|
        child = diff_values(lv, rv, context, index)
        next if child.equal?(MISSING)

        (result ||= {})[index.to_s] = child
      end
      return MISSING if result.nil?

      result["_t"] = "a"
      Util.js_ordered(result)
    end

    # -- patch ----------------------------------------------------------------

    def array_delta?(delta)
      delta.fetch("_t", delta[:_t]) == "a"
    end

    def leaf_type(delta)
      delta.length == 3 && delta[2].is_a?(Numeric) ? delta[2] : nil
    end

    def patch_value(left, delta)
      return left if delta.nil? || delta.equal?(MISSING)

      if delta.is_a?(Array)
        case delta.length
        when 1 then return delta[0]
        when 2
          if left.is_a?(Regexp) && delta[1].is_a?(String) && (m = delta[1].match(%r{\A/(.*)/([gimyus]+)\z}m)) && !m[1].empty?
            options = 0
            options |= Regexp::IGNORECASE if m[2].include?("i")
            options |= Regexp::MULTILINE if m[2].include?("s")
            return Regexp.new(m[1], options)
          end
          return delta[1]
        end
        return MISSING if leaf_type(delta) == 0
        if leaf_type(delta) == TEXT_DIFF
          raise PatchError, "a text diff can only be applied to a string" unless left.is_a?(String)

          return text_engine.patch(left, delta[0])
        end
        raise PatchError, "cannot apply delta #{delta.inspect}"
      end
      raise PatchError, "invalid delta: #{delta.inspect}" unless delta.is_a?(Hash)
      return patch_array(left, delta) if array_delta?(delta)

      type = delta.fetch("_t", delta[:_t])
      raise PatchError, "unknown delta type: #{type.inspect}" if type

      patch_object(left, delta)
    end

    def patch_object(left, delta)
      is_hash = left.is_a?(Hash)
      results = []
      Util.js_key_order(delta.keys).each do |name|
        next if UNSAFE_KEYS.include?(name)

        left_value = is_hash ? left.fetch(name, MISSING) : MISSING
        results << [name, patch_value(left_value, delta[name])]
      end
      return left if results.empty? || !is_hash

      results.each do |name, value|
        if value.equal?(MISSING)
          left.delete(name)
        elsif !left.key?(name) || !Util.strict_equal?(left[name], value)
          left[name] = value
        end
      end
      left
    end

    def patch_array(array, delta)
      raise PatchError, "an array delta can only be applied to an array" unless array.is_a?(Array)

      to_remove = []
      to_insert = []
      to_modify = []
      items = delta.to_h { |k, v| [k.to_s, v] }
      Util.js_key_order(items.keys).each do |key|
        next if key == "_t"

        item = items[key]
        if key.start_with?("_")
          unless item.is_a?(Array) && [0, ARRAY_MOVE].include?(leaf_type(item))
            type = item.is_a?(Array) && item.length > 2 ? item[2] : nil
            raise PatchError,
                  "only removal or move can be applied at original array indices, invalid diff type: #{type.inspect}"
          end
          to_remove << key[1..].to_i
        elsif item.is_a?(Array) && item.length == 1
          to_insert << [key.to_i, item[0]]
        else
          to_modify << [key.to_i, item]
        end
      end

      to_remove.sort.reverse_each do |index1|
        item = items["_#{index1}"]
        removed = index1 < array.length ? array.delete_at(index1) : MISSING
        to_insert << [item[1], removed] if item && item[2] == ARRAY_MOVE
      end
      Util.stable_sort_by(to_insert, &:first).each do |index, value|
        value = nil if value.equal?(MISSING)
        if index >= array.length
          array.push(value)
        else
          array.insert(index, value)
        end
      end
      to_modify.each do |index, item_delta|
        current = index >= 0 && index < array.length ? array[index] : MISSING
        value = patch_value(current, item_delta)
        array[index] = value.equal?(MISSING) ? nil : value
      end
      array
    end

    # -- reverse ----------------------------------------------------------------

    def reverse_delta(delta, child_name)
      return MISSING if delta.nil? || delta.equal?(MISSING)

      if delta.is_a?(Array)
        case delta.length
        when 1 then return [delta[0], 0, 0]
        when 2 then return [delta[1], delta[0]]
        end
        case leaf_type(delta)
        when 0 then return [delta[0]]
        when TEXT_DIFF then return [reverse_text_delta(delta[0]), 0, TEXT_DIFF]
        when ARRAY_MOVE
          return [delta[0], child_name[1..].to_i, ARRAY_MOVE] unless child_name.nil?
        end
        raise PatchError, "cannot reverse delta #{delta.inspect}"
      end
      raise PatchError, "invalid delta: #{delta.inspect}" unless delta.is_a?(Hash)
      return reverse_array(delta) if array_delta?(delta)

      result = {}
      Util.js_key_order(delta.keys).each do |name|
        next if UNSAFE_KEYS.include?(name)

        child = reverse_delta(delta[name], nil)
        result[name] = child unless child.equal?(MISSING)
      end
      result
    end

    def reverse_array(delta)
      items = delta.to_h { |k, v| [k.to_s, v] }
      result = { "_t" => "a" }
      Util.js_key_order(items.keys).each do |name|
        next if name == "_t"

        item = items[name]
        new_name = nil
        if item.is_a?(Array) && leaf_type(item) == ARRAY_MOVE
          raise PatchError, "a move must be at an original index, not #{name.inspect}" unless name.start_with?("_")

          new_name = "_#{item[1]}"
          child = [item[0], name[1..].to_i, ARRAY_MOVE]
        else
          child = reverse_delta(item, name)
        end
        new_name ||= reverse_array_delta_index(items, name, child).to_s
        result[new_name] = child
      end
      Util.js_ordered(result)
    end

    # Where an item of the new array was in the old one, for reversing an array delta.
    #
    # jsondiffpatch adjusts the index while walking the delta and can get it
    # wrong when several items were inserted before it (its unpatch then
    # fails). This computes it directly: items that were not inserted or moved
    # keep their order, so the k-th of them in the new array is the k-th old
    # item that was not removed or moved away.
    def reverse_array_delta_index(delta, index, item_delta)
      return index[1..].to_i if index.start_with?("_")
      return "_#{index}" if item_delta.is_a?(Array) && item_delta.length > 2 && item_delta[2] == 0

      new_index = index.to_i
      removed = {}
      targets = []
      delta.each do |key, item|
        next if key == "_t" || !item.is_a?(Array)

        if key.start_with?("_")
          removed[key[1..].to_i] = true if item.length > 2 && [0, ARRAY_MOVE].include?(item[2])
          if item.length > 2 && item[2] == ARRAY_MOVE
            return key[1..].to_i if item[1] == new_index

            targets << item[1]
          end
        elsif item.length == 1
          targets << key.to_i
        end
      end
      remaining = new_index - targets.uniq.count { |t| t < new_index }
      old_index = 0
      loop do
        unless removed.key?(old_index)
          return old_index if remaining.zero?

          remaining -= 1
        end
        old_index += 1
      end
    end

    def reverse_text_delta(delta)
      header = /\A@@ +-(\d+),(\d+) +\+(\d+),(\d+) +@@\z/
      lines = delta.split("\n", -1)
      lines.each_index do |i|
        line = lines[i]
        case line[0]
        when "@"
          m = header.match(line)
          lines[i] = "@@ -#{m[3]},#{m[4]} +#{m[1]},#{m[2]} @@" if m
        when "+"
          lines[i] = "-#{line[1..]}"
          lines[i], lines[i - 1] = lines[i - 1], lines[i] if i.positive? && lines[i - 1][0] == "+"
        when "-"
          lines[i] = "+#{line[1..]}"
        end
      end
      lines.join("\n")
    end

    # -- text diffs ---------------------------------------------------------------

    def text_engine
      @text_engine ||= TextDiff.new
    end

    # Line and character diffs with the diff_match_patch_es gem (a port of the
    # same diff-match-patch code jsondiffpatch uses).
    class TextDiff
      def initialize
        begin
          require "diff_match_patch_es"
        rescue LoadError
          raise TextDiffUnavailableError,
                "Text diffs need the diff_match_patch_es gem: add gem \"diff_match_patch_es\" to your Gemfile"
        end
        @dmp = DiffMatchPatchES
      end

      def diff(text1, text2)
        @dmp.patch_to_text(@dmp.patch_make(text1, text2))
      end

      def patch(text, patch_text)
        result, applied = @dmp.patch_apply(@dmp.patch_from_text(patch_text), text)
        raise PatchError, "text patch failed" unless applied.all?

        result
      end
    end
    private_constant :TextDiff
  end
end
