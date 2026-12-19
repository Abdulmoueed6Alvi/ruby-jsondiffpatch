# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "json"
require "minitest/autorun"
require "jsondiffpatch"

def text_diff_available?
  require "diff_match_patch_es"
  true
rescue LoadError
  false
end
