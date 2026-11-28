# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_tags_support'

class PiBoardTagsTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport
  include PiBoardTagsSupport

  def tags_of(issues, issue, user = User.current) = PiBoardTags.new(issues, user).of(issue)
  def reader(board) = board.user_with(:view_issues, :view_program_board, :view_issue_tags)

  def test_the_tags_of_a_card_come_sorted
    with_backlog_board do |board|
      task = board.task

      with_tags({ task.id => %w[beta Alpha] }) { assert_equal %w[Alpha beta], tags_of([task], task) }
    end
  end

  def test_without_the_plugin_nothing_is_read
    with_backlog_board do |board|
      task = board.task

      with_tags({ task.id => ['x'] }, present: false) do |reads|
        assert_empty tags_of([task], task)
        assert_empty reads
      end
    end
  end

  def test_without_the_right_to_see_tags_nothing_is_read_or_shown
    with_backlog_board do |board|
      task = board.task
      user = board.user_with(:view_issues, :view_program_board)

      with_tags({ task.id => ['x'] }) do |reads|
        assert_empty tags_of([task], task, user)
        assert_empty reads
      end
    end
  end

  def test_with_the_right_the_tags_are_shown
    with_backlog_board do |board|
      task = board.task

      with_tags({ task.id => ['x'] }) { assert_equal ['x'], tags_of([task], task, reader(board)) }
    end
  end

  def test_all_cards_are_read_at_once_and_their_tags_are_not_mixed_up
    with_backlog_board do |board|
      first = board.task
      second = board.task
      tags = PiBoardTags.new([first, second])

      with_tags({ first.id => ['a'], second.id => ['b'] }) do |reads|
        assert_equal [['a'], ['b']], [tags.of(first), tags.of(second)]
        assert_equal 1, reads.size
      end
    end
  end

  # The one place that asks the plugin itself: with Additional Tags installed (the pipeline's job
  # "other-plugins") and its tags of issues switched on, a card shows the tags the plugin saved.
  def test_the_tags_are_read_from_additional_tags_where_it_is_installed
    skip 'needs the plugin Additional Tags' unless Issue.reflect_on_association(:tags)

    with_backlog_board do |board|
      task = board.task
      task.tag_list = %w[urgent Backend]
      task.save!
      other_plugin = Setting.plugin_additional_tags.merge(active_issue_tags: '1') # off unless switched on

      with_settings(plugin_additional_tags: other_plugin) do
        assert_equal %w[Backend urgent], tags_of([task], task, reader(board))
      end
    end
  end

  def test_without_additional_tags_the_tags_of_issues_count_as_switched_on
    skip 'Additional Tags is installed: its own setting decides' if defined?(::AdditionalTags)

    assert PiBoardTags.issue_tags_active?
  end

  # Without the plugin installed, a stand-in with its setting takes its place for this test.
  def test_with_additional_tags_its_setting_switches_the_tags_of_issues_on_and_off
    stand_in = Object.const_set(:AdditionalTags, Module.new { def self.setting?(_name) = true }) unless defined?(::AdditionalTags)
    ::AdditionalTags.stubs(:setting?).with(:active_issue_tags).returns(false)
    assert_not PiBoardTags.issue_tags_active?

    ::AdditionalTags.stubs(:setting?).with(:active_issue_tags).returns(true)
    assert PiBoardTags.issue_tags_active?
  ensure
    Object.send(:remove_const, :AdditionalTags) if stand_in
  end

  def test_a_card_without_tags_has_an_empty_list
    with_backlog_board do |board|
      task = board.task

      with_tags({}) { assert_empty tags_of([task], task) }
    end
  end
end

class PiBoardTagsStyleTest < ActiveSupport::TestCase
  def css = File.read(File.expand_path('../../assets/stylesheets/pi_board.css', __dir__))

  def test_all_tags_show_on_hover_and_on_keyboard_focus
    assert_not_includes css, '.pi-card__tag--more'
    assert_not_includes css, '.pi-card__tags:hover'
    assert_includes css, '.pi-tag-tip'
  end
end
