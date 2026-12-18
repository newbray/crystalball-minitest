# frozen_string_literal: true

require "coverage"
require "crystalball/minitest"

module Crystalball
  module Minitest
    # Coverage only sees files loaded *after* it starts, so a map generated from a
    # test_helper that has already booted Rails attributes every eagerly-loaded file
    # to nothing. Requiring this file as the first line of test_helper.rb — before
    # config/environment — is what makes the map trustworthy.
    #
    #   require "crystalball/minitest/boot"   # first line of test/test_helper.rb
    #
    # It does nothing unless CRYSTALBALL_MAP is set, so a normal run is unaffected.
    def self.boot!
      return false if ENV["CRYSTALBALL_MAP"].to_s.empty?
      return false if Coverage.running?

      Coverage.start
      true
    end
  end
end

Crystalball::Minitest.boot!
