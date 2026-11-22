# frozen_string_literal: true

# Ranks for the order of cards in a cell (PB-604). A rank is a float, spaced
# apart, so placing a card between two others normally writes only that card.
# Only a cell without a gap, or with cards that have no rank yet, is renumbered.
class PiBoardRanking
  SPACING = 1000.0
  MIN_GAP = 0.001

  # moved: the card being placed. cards: the other cards of the target cell in
  # display order. after_id: the card the moved one goes before (nil: at the
  # end). rank_of: maps a card to its rank or nil.
  # Returns [[card, rank], ...] with the moved card first; any other entries are
  # the cards of a renumbered cell whose rank changes.
  def self.plan(moved, cards, after_id, rank_of)
    index = (after_id && cards.index { |card| card.id == after_id }) || cards.size
    before = index.positive? ? rank_of.call(cards[index - 1]) : nil
    after = cards[index] ? rank_of.call(cards[index]) : nil
    return [[moved, between(before, after)]] if cards.all? { |card| rank_of.call(card) } && room?(before, after)

    renumber(moved, cards, index, rank_of)
  end

  def self.between(before, after)
    if before && after then (before + after) / 2.0
    elsif before then before + SPACING
    elsif after then after - SPACING
    else SPACING
    end
  end

  def self.room?(before, after)
    before.nil? || after.nil? || after - before >= 2 * MIN_GAP
  end

  def self.renumber(moved, cards, index, rank_of)
    entries = cards.dup.insert(index, moved).each_with_index.map { |card, i| [card, SPACING * (i + 1)] }
    changed = entries.reject { |card, rank| !card.equal?(moved) && rank_of.call(card) == rank }
    changed.partition { |card, _| card.equal?(moved) }.flatten(1)
  end

  private_class_method :between, :room?, :renumber
end
