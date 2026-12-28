# frozen_string_literal: true

# The board's context for cards (PiBoardCard): what the fields of an issue mean on the board was worked out when its
# card was read, so the answers are on the card. Everything else is the context's.
class PiBoardCardContext < DelegateClass(PiBoardContext)
  def pi_of(card) = card.pi_name
  def iteration_of(card) = card.iteration
  def team_for(card) = card.team
  def estimate_of(card) = card.estimate
  def remaining_estimate_of(card) = card.remaining
  def load_of(card) = (card.remaining unless card.closed) || card.estimate
  def may_overlap?(card) = card.may_overlap
  def work_order_key(card) = card.work_order
  def in_work_order(cards) = cards.sort_by(&:work_order)
  def feature_priority_of(card) = card.feature_priority
  def feature_estimate_of(card) = card.feature_estimate
end
