# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

class PiBoardFeatureCreatorTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  PI = PiBoardBacklogBoard::PI

  def creator(board, user = User.current) = PiBoardFeatureCreator.new(board.context, user)

  def test_creates_a_feature_in_the_pi_with_its_estimate
    with_backlog_board do |board|
      result = creator(board).create(board.project, 'Pre-order', 'Pick up later', '2', PI)

      assert_empty result.errors
      feature = result.issue.reload
      assert_equal 'Pre-order', feature.subject
      assert_equal 'Pick up later', feature.description
      assert_in_delta 16.0, feature.estimated_hours
      assert_equal PI, board.context.pi_of(feature)
      assert_includes board.context.feature_trackers, feature.tracker
    end
  end

  def test_the_estimate_is_optional
    with_backlog_board do |board|
      result = creator(board).create(board.project, 'Pre-order', '', '', PI)

      assert_empty result.errors
      assert_nil result.issue.reload.estimated_hours
    end
  end

  def test_a_comma_is_a_decimal_mark
    with_backlog_board do |board|
      result = creator(board).create(board.project, 'Pre-order', nil, '1,5', PI)

      assert_in_delta 12.0, result.issue.reload.estimated_hours
    end
  end

  def test_a_missing_name_or_a_wrong_estimate_creates_nothing
    with_backlog_board do |board|
      assert_no_difference 'Issue.count' do
        assert_equal [I18n.t(:text_pi_board_feature_subject_missing)],
                     creator(board).create(board.project, ' ', '', '2', PI).errors
        %w[abc 0 -1].each do |days|
          assert_equal [I18n.t(:text_pi_board_feature_days_invalid)],
                       creator(board).create(board.project, 'Pre-order', '', days, PI).errors
        end
      end
    end
  end

  def test_a_feature_redmine_refuses_creates_nothing_and_gives_redmines_reason
    with_backlog_board do |board|
      assert_no_difference 'Issue.count' do
        result = creator(board).create(board.project, 'x' * 256, '', '2', PI)

        assert_nil result.issue
        assert_equal ['Subject is too long (maximum is 255 characters)'], result.errors
      end
    end
  end

  def test_a_user_who_may_not_add_issues_creates_nothing
    with_backlog_board do |board|
      user = board.user_with(:view_issues, :view_program_board, :edit_program_board)

      assert_no_difference 'Issue.count' do
        assert_equal [I18n.t(:text_pi_board_feature_no_tracker)],
                     creator(board, user).create(board.project, 'Pre-order', '', '2', PI).errors
      end
    end
  end

  # With a feature estimate field the days go there, unconverted.
  def test_the_estimate_goes_into_an_integer_feature_estimate_field_without_decimals
    assert_estimate_in_field('int', '3')
  end

  def test_the_estimate_goes_into_a_float_feature_estimate_field
    assert_estimate_in_field('float', '3.0')
  end

  def assert_estimate_in_field(format, stored)
    with_backlog_board do |board|
      field = IssueCustomField.create!(name: 'Estimation', field_format: format, is_for_all: true,
                                       trackers: board.context.feature_trackers)
      with_settings(plugin_redmine_pi_board: board.settings.merge('feature_estimate_field_id' => field.id.to_s)) do
        result = creator(board).create(board.project, 'Pre-order', '', '3', PI)

        assert_empty result.errors
        assert_equal stored, result.issue.reload.custom_field_value(field)
        assert_nil result.issue.estimated_hours
      end
    end
  end

  def test_an_integer_feature_estimate_field_takes_whole_days_only
    with_backlog_board do |board|
      field = IssueCustomField.create!(name: 'Estimation', field_format: 'int', is_for_all: true,
                                       trackers: board.context.feature_trackers)
      with_settings(plugin_redmine_pi_board: board.settings.merge('feature_estimate_field_id' => field.id.to_s)) do
        assert_no_difference 'Issue.count' do
          assert_equal [I18n.t(:text_pi_board_feature_days_whole, field: 'Estimation')],
                       creator(board).create(board.project, 'Pre-order', '', '1,5', PI).errors
        end
      end
    end
  end

  def test_without_estimated_time_and_feature_estimate_field_an_estimate_is_refused_with_the_reason
    with_backlog_board do |board|
      board.context.feature_trackers.each { |tracker| tracker.update!(core_fields: tracker.core_fields - ['estimated_hours']) }

      assert_no_difference 'Issue.count' do
        assert_equal [I18n.t(:text_pi_board_feature_no_estimate)],
                     creator(board).create(board.project, 'Pre-order', '', '2', PI).errors
      end
      assert_empty creator(board).create(board.project, 'Pre-order', '', '', PI).errors
    end
  end

  def test_the_estimate_is_converted_with_the_hours_per_day_setting
    with_backlog_board do |board|
      with_settings(plugin_redmine_pi_board: board.settings.merge('hours_per_day' => '1')) do
        result = creator(board).create(board.project, 'Pre-order', '', '2', PI)

        assert_in_delta 2.0, result.issue.reload.estimated_hours
      end
    end
  end

  def test_an_estimate_with_more_than_two_decimals_is_refused_with_the_reason
    with_backlog_board do |board|
      assert_no_difference 'Issue.count' do
        assert_equal [I18n.t(:text_pi_board_days_too_fine)],
                     creator(board).create(board.project, 'Pre-order', '', '0.333', PI).errors
      end
    end
  end
end
