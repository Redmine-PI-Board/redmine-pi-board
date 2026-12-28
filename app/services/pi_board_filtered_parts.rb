# frozen_string_literal: true

# The parts of a board (PiBoardParts) as the filters of its address show them (PiBoardLaneFilter, PiBoardCardFilter).
# A filter only hides lanes and cards; the loads and the plan check still count them. So the filters are no part
# of a board's state (PiBoardState), which everybody shares whatever they filter: the frame names the rows to show
# and the cards to leave out.
class PiBoardFilteredParts
  include Redmine::I18n

  # view: the PiBoardView with the filters. state: the state of the whole board (PiBoardState::State).
  def self.of(view, state)
    view.lane_filter.active? || view.card_filter.hides? ? new(view, state).parts : state.parts
  end

  def initialize(view, state)
    @lanes = view.lane_filter
    @cards = view.card_filter
    @state = state
    @data = state.data
  end

  def parts
    rows = shown_rows
    no_lanes = l(:text_pi_board_filter_no_lanes) if rows.empty? && @lanes.active?
    @state.parts.merge('frame' => PiBoardParts.frame(@data.merge(rows: rows), hidden: hidden_cards, no_lanes: no_lanes))
  end

  private

  def hidden_cards
    @state.snapshot.tasks.values.select { |card| @cards.hide?(status_id: card.status_id, closed: card.closed?) }.map(&:id).sort
  end

  # The rows the lane filter shows: teams, or lanes with the headers of their teams.
  def shown_rows
    shown = @data[:rows].select { |row| row[:cells]&.first && shown?(row[:cells].first) }
    return shown unless @data[:people]

    teams = shown.to_set { |row| row[:cells].first[:team_id] }
    @data[:rows].select { |row| row[:cells] ? shown.include?(row) : teams.include?(row[:team_id]) }
  end

  def shown?(cell)
    @data[:people] ? @lanes.show?(cell[:team_id], cell[:assignee_id]) : @lanes.show_team?(cell[:team_id])
  end
end
