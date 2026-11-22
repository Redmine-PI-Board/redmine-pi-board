# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# PB-402: features are put into a PI or taken out of it, and found by number or subject.
class PiBoardFeaturePiTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  PI = PiBoardBacklogBoard::PI
  OTHER = PiBoardBacklogBoard::OTHER_PI

  def updater(board, user = User.current) = PiBoardIssueUpdater.new(board.context, user)
  def pi_of(board, feature) = board.context.pi_of(Issue.find(feature.id))

  def search(board, query)
    PiBoardFeatureSearch.new(board.context, board.pi, board.scope).search(query)
  end

  def test_a_feature_of_another_pi_is_put_into_this_one
    with_backlog_board do |board|
      feature = board.feature(pi: OTHER)

      assert_empty updater(board).set_pi(feature, PI)

      assert_equal PI, pi_of(board, feature)
    end
  end

  def test_the_change_is_an_ordinary_issue_change_with_a_history_entry
    with_backlog_board do |board|
      feature = board.feature(pi: OTHER)

      assert_difference 'Journal.count', 1 do
        updater(board).set_pi(feature, PI)
      end
    end
  end

  def test_a_nil_name_takes_the_feature_out_of_its_pi_and_deletes_nothing
    with_backlog_board do |board|
      feature = board.feature

      assert_no_difference 'Issue.count' do
        assert_empty updater(board).set_pi(feature, nil)
      end

      assert pi_of(board, feature).blank?
    end
  end

  def test_a_user_without_the_right_changes_nothing
    with_backlog_board do |board|
      feature = board.feature(pi: OTHER)
      user = board.user_with(:view_issues, :view_program_board)

      assert_equal [I18n.t(:text_pi_board_feature_pi_forbidden)], updater(board, user).set_pi(feature, PI)

      assert_equal OTHER, pi_of(board, feature)
    end
  end

  def test_a_feature_changed_in_the_meantime_is_not_overwritten
    with_backlog_board do |board|
      feature = board.feature(pi: OTHER)
      stale = feature.lock_version
      Issue.where(id: feature.id).update_all('lock_version = lock_version + 1')

      assert_raises(ActiveRecord::StaleObjectError) do
        updater(board).set_pi(Issue.find(feature.id), PI, lock_version: stale)
      end
    end
  end

  def test_the_search_finds_open_features_that_are_not_in_this_pi
    with_backlog_board do |board|
      candidate = board.feature(subject: 'Sunday Zopf', pi: OTHER)
      board.feature(subject: 'Sunday Brezel')

      assert_equal [candidate.id], search(board, 'sunday').pluck(:id)
    end
  end

  def test_the_search_finds_a_feature_by_its_number
    with_backlog_board do |board|
      candidate = board.feature(subject: 'Zopf', pi: OTHER)

      assert_equal [candidate.id], search(board, "##{candidate.id}").pluck(:id)
    end
  end

  def test_the_search_leaves_out_closed_features_and_a_blank_query_finds_nothing
    with_backlog_board do |board|
      closed = board.feature(subject: 'Old', pi: OTHER)
      closed.update_columns(status_id: IssueStatus.where(is_closed: true).first.id)

      assert_empty search(board, 'old')
      assert_empty search(board, '  ')
    end
  end
end
