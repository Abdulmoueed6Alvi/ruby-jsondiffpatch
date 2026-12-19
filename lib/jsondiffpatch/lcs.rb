# frozen_string_literal: true

module JsonDiffPatch
  # Longest common subsequence, as jsondiffpatch computes it (same tie breaking).
  # @api private
  module Lcs
    module_function

    # Matched indices in +array1+ and +array2+. +match+ is called as
    # match.call(array1, array2, index1, index2).
    def lcs(array1, array2, match)
      len1 = array1.length
      len2 = array2.length
      matrix = Array.new(len1 + 1) { Array.new(len2 + 1, 0) }
      (1..len1).each do |x|
        row = matrix[x]
        before = matrix[x - 1]
        (1..len2).each do |y|
          row[y] = if match.call(array1, array2, x - 1, y - 1)
                     before[y - 1] + 1
                   else
                     [before[y], row[y - 1]].max
                   end
        end
      end

      indices1 = []
      indices2 = []
      i1 = len1
      i2 = len2
      while i1 != 0 && i2 != 0
        if match.call(array1, array2, i1 - 1, i2 - 1)
          indices1 << (i1 - 1)
          indices2 << (i2 - 1)
          i1 -= 1
          i2 -= 1
        elsif matrix[i1][i2 - 1] > matrix[i1 - 1][i2]
          i2 -= 1
        else
          i1 -= 1
        end
      end
      [indices1.reverse, indices2.reverse]
    end
  end
end
