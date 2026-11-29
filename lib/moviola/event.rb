# frozen_string_literal: true

module Moviola
  # One recorded step of the program.
  #
  # type   - :call, :line, :return or :raise
  # path   - absolute path of the source file
  # line   - 1-based line number
  # frame  - id of the Frame the step happened in
  # depth  - number of recorded frames on the stack (1 = outermost)
  # locals - Hash of local variable name => inspected value, as they were
  #          right *before* the line ran (for :return, right before leaving)
  # value  - inspected return value (:return) or "Class: message" (:raise)
  Event = Data.define(:index, :type, :path, :line, :frame, :depth, :locals, :value)

  # A method or block activation that appeared in the recording.
  #
  # label    - "Klass#method", "Klass.method" or "block in Klass#method"
  # receiver - inspected self
  # parent   - id of the calling Frame, or nil for the outermost one
  Frame = Data.define(:id, :parent, :label, :path, :line, :receiver)
end
