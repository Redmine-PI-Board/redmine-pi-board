# frozen_string_literal: true

# Ranks for the order of cards in a cell (PB-604) and of the PI-Features in the
# PI backlog (PB-404). A rank is a float, spaced apart, so placing a card between
# two others writes only that card. Cards without a rank come after the ranked
# ones, as in the work order, and keep having none: only a card dropped behind
# one of them gives the unranked cards before it a rank, and only a place with
# no gap left between two ranked cards renumbers those.
class PiBoardRanking
  SPACING = 1000.0
  MIN_GAP = 0.001

  # moved: the card being placed. cards: the other cards of the target cell in
  # display order, the ranked ones first (the work order). after_id: the card the
  # moved one goes before (nil: at the end). rank_of: maps a card to its rank or nil.
  # Returns [[card, rank], ...] with the moved card first; any other entries are
  # cards whose rank changes so the moved card can stand where it was dropped.
  def self.plan(moved, cards, after_id, rank_of)
    index = (after_id && cards.index { |card| card.id == after_id }) || cards.size
    ranks = cards.map { |card| rank_of.call(card) }
    ranked = ranks.index(nil) || cards.size
    return rank_unranked(moved, cards, ranks, ranked, index) if index > ranked

    before = index.positive? ? ranks[index - 1] : nil
    after = index < ranked ? ranks[index] : nil
    return [[moved, between(before, after)]] if room?(before, after)

    renumber(moved, cards.first(ranked), index, rank_of)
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

  # Dropped behind unranked cards: those before the drop place are ranked after
  # the last ranked card, then the moved one; the unranked ones behind it stay so.
  def self.rank_unranked(moved, cards, ranks, ranked, index)
    last = ranked.positive? ? ranks[ranked - 1] : 0.0
    entries = (cards[ranked...index] + [moved]).each_with_index.map { |card, i| [card, last + (SPACING * (i + 1))] }
    entries.rotate(-1)
  end

  # No gap between two ranked cards: the ranked cards and the moved one are
  # spaced anew; the unranked cards after them are left alone.
  def self.renumber(moved, cards, index, rank_of)
    entries = cards.dup.insert(index, moved).each_with_index.map { |card, i| [card, SPACING * (i + 1)] }
    changed = entries.reject { |card, rank| !card.equal?(moved) && rank_of.call(card) == rank }
    changed.partition { |card, _| card.equal?(moved) }.flatten(1)
  end

  private_class_method :between, :room?, :rank_unranked, :renumber
end
