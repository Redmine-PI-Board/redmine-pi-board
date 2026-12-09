# frozen_string_literal: true

# The card filters of the board, from the URL (statuses[], hide_closed, q), so they survive
# a reload and a refresh and can be shared. They only hide cards: the loads, the capacities and the
# plan check still count them. A search hides nothing, it marks the matching cards.
class PiBoardCardFilter
  attr_reader :status_ids, :query

  # Only statuses that exist are kept; a typo in the URL does not hide everything.
  def self.from_params(params)
    known = IssueStatus.ids.map(&:to_s)
    new(status_ids: Array(params[:statuses]).map(&:to_s) & known, hide_closed: params[:hide_closed] == '1',
        query: params[:q])
  end

  def initialize(status_ids: [], hide_closed: false, query: nil)
    @status_ids = Array(status_ids).map(&:to_s).reject(&:blank?).uniq
    @hide_closed = hide_closed
    @query = query.to_s.strip
  end

  def hide_closed? = @hide_closed
  def searching? = !query.empty?
  def active? = status_ids.any? || hide_closed? || searching?

  # Whether a card is left out of the board.
  def hide?(task)
    (hide_closed? && task.closed?) || (status_ids.any? && !status_ids.include?(task.status_id.to_s))
  end

  # Whether a card matches the search: a term of digits only (with or without #) by its whole issue
  # number, so "42" does not mark #142 or #420; any other term by part of the subject.
  def match?(task)
    term = query.delete_prefix('#').downcase
    return false if term.empty?

    term.match?(/\A\d+\z/) ? task.id.to_s == term : task.subject.downcase.include?(term)
  end

  # The URL parameters that keep the filters.
  def to_params
    { statuses: status_ids, hide_closed: ('1' if hide_closed?), q: (query if searching?) }.reject { |_, value| value.blank? }
  end
end
