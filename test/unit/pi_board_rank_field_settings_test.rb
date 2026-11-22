# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

class PiBoardRankFieldSettingsTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def errors(board, field)
    PiBoardSettings.new(board.settings.merge('rank_field_id' => field.id.to_s)).configuration_errors
  end

  def test_rank_field_must_be_enabled_for_the_feature_trackers_too
    with_backlog_board(rank: false) do |board|
      field = IssueCustomField.create!(name: 'Rank 2', field_format: 'float', is_for_all: true, tracker_ids: [1])

      assert_includes errors(board, field), :text_pi_board_rank_field_trackers
      field.update!(tracker_ids: [1, 2])
      assert_not_includes errors(board, field), :text_pi_board_rank_field_trackers
    end
  end
end
