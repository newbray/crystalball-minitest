# frozen_string_literal: true

module Crystalball
  module Minitest
    # Crystalball::ExampleGroupMap only ever calls #id and #file_path on the object it
    # is handed (it documents an RSpec example, but the contract is that duck type).
    # A Minitest test satisfies it through this struct.
    #
    # The id must be "<test file>[<Class>#<test name>]": Crystalball::Predictor#filter
    # splits on "[" to recover the file path and drops predictions whose file is gone.
    Example = Struct.new(:id, :file_path)
  end
end
