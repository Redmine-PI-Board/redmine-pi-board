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
