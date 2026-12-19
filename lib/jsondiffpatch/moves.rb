# frozen_string_literal: true

module JsonDiffPatch
  # Turns array position deltas into a sequence of single moves (for JSON Patch).
  # @api private
  module Moves
    module_function

    # Moves that, applied one after another, take each item from :from to :to.
    def from_position_deltas(index_delta)
      ops = []
      pending = index_delta.map(&:dup)
      extra_count = 0
      until pending.empty?
        nxt, extra = pick_next_move(pending)
        if nxt[:from] != nxt[:to]
          ops << { from: nxt[:from], to: nxt[:to] }
          pending.each do |delta|
            raise ArgumentError, "trying to move the same item twice" if nxt[:from] == delta[:from]

            delta[:from] -= 1 if nxt[:from] < delta[:from]
            delta[:from] += 1 if nxt[:to] <= delta[:from]
          end
        end
        next if extra.nil?

        extra_count += 1
        raise ArgumentError, "failed to apply all array moves" if extra_count > 100

        pending << extra
      end
      ops
    end

    def pick_next_move(deltas)
      raise ArgumentError, "no more moves to make" if deltas.empty?
      return [deltas.shift, nil] if deltas.length == 1

      leftmost_to = rightmost_to = deltas[0]
      leftmost_to_i = rightmost_to_i = -1
      deltas.each_with_index do |move, i|
        if leftmost_to_i.negative? || move[:to] < leftmost_to[:to]
          leftmost_to = move
          leftmost_to_i = i
        end
        if rightmost_to_i.negative? || move[:to] > rightmost_to[:to]
          rightmost_to = move
          rightmost_to_i = i
        end
      end

      leftmost_from = rightmost_from = deltas[0]
      leftmost_from_i = rightmost_from_i = -1
      deltas.each_with_index do |move, i|
        if i != leftmost_to_i && (leftmost_from_i.negative? || move[:from] < leftmost_from[:from])
          leftmost_from = move
          leftmost_from_i = i
        end
        if i != rightmost_to_i && (rightmost_from_i.negative? || move[:from] > rightmost_from[:from])
          rightmost_from = move
          rightmost_from_i = i
        end
      end

      if leftmost_from_i.negative? || leftmost_to[:to] < leftmost_from[:from] ||
         (leftmost_to[:to] < leftmost_to[:from] && leftmost_to[:to] == leftmost_from[:from])
        return [deltas.delete_at(leftmost_to_i), nil]
      end
      if rightmost_from_i.negative? || rightmost_to[:to] > rightmost_from[:from] ||
         (rightmost_to[:to] > rightmost_to[:from] && rightmost_to[:to] == rightmost_from[:from])
        return [deltas.delete_at(rightmost_to_i), nil]
      end

      move = deltas.delete_at(leftmost_from_i)
      future_shift = deltas.sum { |m| (m[:to] < move[:to] ? -1 : 0) + (m[:from] < move[:to] ? 1 : 0) }
      corrected_to = move[:to] + future_shift
      [{ from: move[:from], to: corrected_to }, { from: corrected_to, to: move[:to] }]
    end
  end
end
