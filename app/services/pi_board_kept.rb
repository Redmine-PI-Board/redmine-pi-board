# frozen_string_literal: true

# What a board's data was made of, so that the next build makes only what differs (PiBoardData). Every build works
# everything out; formatting it and writing it as JSON is the larger part, and a change alters a few of a
# thousand pieces.
class PiBoardKept
  Piece = Data.define(:inputs, :result)

  # before: what the last build kept.
  def initialize(before = nil)
    @before = before&.pieces || {}
    @pieces = {}
  end

  # The block's result, or the last build's if it was made of the same.
  def piece(name, *inputs)
    piece = @before[name]
    piece = Piece.new(inputs, yield) unless piece && piece.inputs == inputs
    (@pieces[name] = piece).result
  end

  protected

  attr_reader :pieces
end
