# frozen_string_literal: true

module JsonDiffPatch
  module Formatters
    # Converts a delta into JSON Patch (RFC 6902) operations, like jsondiffpatch's
    # jsonpatch formatter.
    #
    #   JsonDiffPatch::Formatters::JsonPatch.format(JsonDiffPatch.diff({ "a" => 1 }, { "a" => 2 }))
    #   # => [{ "op" => "replace", "path" => "/a", "value" => 2 }]
    module JsonPatch
      module_function

      TEXT_DIFF_ERROR = "JSONPatch (RFC 6902) doesn't support text diffs, disable the text_diff option"

      # Escape a property name for a JSON Pointer ("~" -> "~0", "/" -> "~1").
      def format_property_name(name)
        name = name.to_s
        return name unless name.include?("/") || name.include?("~")

        name.gsub("~", "~0").gsub("/", "~1")
      end

      # The JSON Patch operations equivalent to +delta+. Raises ArgumentError for
      # text diffs, which JSON Patch cannot express.
      def format(delta)
        ops = []
        stack = [{ path: "", delta: delta }]
        until stack.empty?
          current = stack.pop
          d = current[:delta]
          break if d.nil? || d == false

          path = current[:path]
          if d.is_a?(Array)
            ops << { "op" => "add", "path" => path, "value" => d[0] } if d.length == 1
            ops << { "op" => "replace", "path" => path, "value" => d[1] } if d.length == 2
            ops << { "op" => "remove", "path" => path } if d.length > 2 && d[2] == 0
            raise ArgumentError, TEXT_DIFF_ERROR if d.length > 2 && d[2] == 2
          elsif d.fetch("_t", d[:_t]) == "a"
            format_array(d, path, ops, stack)
          else
            Util.js_key_order(d.keys).reverse_each do |key|
              stack << { path: "#{path}/#{format_property_name(key)}", delta: d[key] }
            end
          end
        end
        ops
      end

      def format_array(d, path, ops, stack)
        deletes = []
        index_delta = []
        inserts = []
        updates = []
        Util.js_key_order(d.keys).each do |raw_key|
          key = raw_key.to_s
          next if key == "_t"

          item = d[raw_key]
          next if item.nil?

          if key.start_with?("_")
            index = key[1..].to_i
            if !item.is_a?(Array)
              updates << { to: index, delta: item }
            elsif item.length == 3
              if item[2] == 3
                index_delta << { from: index, to: item[1] }
              elsif item[2] == 0
                deletes << index
              end
            end
          else
            index = key.to_i
            if !item.is_a?(Array)
              updates << { to: index, delta: item }
            elsif item.length == 1
              inserts << { to: index, value: item[0] }
            elsif item.length == 2
              updates << { to: index, delta: item }
            elsif item.length == 3 && item[2] == 3
              raise ArgumentError, TEXT_DIFF_ERROR
            end
          end
        end
        inserts = Util.stable_sort_by(inserts) { |i| i[:to] }
        deletes.sort.reverse_each do |index|
          ops << { "op" => "remove", "path" => "#{path}/#{index}" }
          index_delta.each { |move| move[:from] -= 1 if index < move[:from] }
        end
        unless index_delta.empty?
          inserts.reverse_each do |insert|
            index_delta.each { |move| move[:to] -= 1 if insert[:to] < move[:to] }
          end
          Moves.from_position_deltas(index_delta).each do |move|
            ops << { "op" => "move", "from" => "#{path}/#{move[:from]}", "path" => "#{path}/#{move[:to]}" }
          end
        end
        inserts.each { |insert| ops << { "op" => "add", "path" => "#{path}/#{insert[:to]}", "value" => insert[:value] } }
        stack_updates = []
        updates.each do |update|
          item = update[:delta]
          if item.is_a?(Array)
            ops << { "op" => "replace", "path" => "#{path}/#{update[:to]}", "value" => item[1] } if item.length == 2
          else
            stack_updates << { path: "#{path}/#{update[:to]}", delta: item }
          end
        end
        stack.concat(stack_updates.reverse)
      end
    end
  end
end
