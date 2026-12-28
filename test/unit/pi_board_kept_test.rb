# frozen_string_literal: true

require_relative '../test_helper'

# A piece of the board's data is made again only when something it was made of differs.
class PiBoardKeptTest < ActiveSupport::TestCase
  def test_a_piece_is_made_again_when_what_it_was_made_of_differs
    made = []
    build = ->(before, card) { PiBoardKept.new(before).tap { |kept| kept.piece(:card, card) { made << card } } }

    first = build.call(nil, 'a')
    second = build.call(first, 'a')
    build.call(second, 'b')

    assert_equal %w[a b], made
  end

  # What a build did not ask for is gone with the next one.
  def test_keeps_only_what_the_last_build_asked_for
    first = PiBoardKept.new.tap { |kept| kept.piece(:gone) { 1 } }
    second = PiBoardKept.new(first)

    assert_equal(2, PiBoardKept.new(second).piece(:gone) { 2 })
  end
end
