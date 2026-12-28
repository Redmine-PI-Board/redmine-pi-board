# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

class PiBoardCardFilterTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def card_filter(**) = PiBoardCardFilter.new(**)

  # Whether the filter hides this task's card.
  def hides?(filter, task) = filter.hide?(status_id: task.status_id, closed: task.closed?)

  def test_without_a_choice_nothing_is_hidden_and_the_filter_is_not_active
    with_backlog_board do |board|
      task = board.task(subject: 'Zopf')

      assert_not hides?(card_filter, task)
      assert_not card_filter.active?
    end
  end

  def test_hide_closed_hides_only_closed_tasks
    with_backlog_board do |board|
      open = board.task
      closed = board.task(closed: true)

      assert_not hides?(card_filter(hide_closed: true), open)
      assert hides?(card_filter(hide_closed: true), closed)
    end
  end

  def test_statuses_show_only_the_cards_with_one_of_them
    with_backlog_board do |board|
      open = board.task
      closed = board.task(closed: true)

      assert_not hides?(card_filter(status_ids: [open.status_id]), open)
      assert hides?(card_filter(status_ids: [open.status_id]), closed)
    end
  end

  def test_the_search_matches_a_number_with_or_without_a_hash_or_a_part_of_the_subject
    with_backlog_board do |board|
      task = board.task(subject: 'Sunday Zopf')

      ["##{task.id}", task.id.to_s, 'zopf', 'SUNDAY'].each do |query|
        assert card_filter(query: query).match?(task), query
      end
      assert_not card_filter(query: 'brezel').match?(task)
      assert_not card_filter(query: '#').match?(task)
      assert_not card_filter.match?(task)
    end
  end

  # Review fix: on a large board, "42" must not mark #142 or #420 as well.
  def test_a_number_matches_the_whole_issue_number_only
    task = Struct.new(:id, :subject).new(142, 'Zopf')

    assert card_filter(query: '142').match?(task)
    assert card_filter(query: '#142').match?(task)
    assert_not card_filter(query: '42').match?(task)
    assert_not card_filter(query: '14').match?(task)
  end

  # A term of digits only is an issue number, never a part of a subject.
  def test_a_term_of_digits_matches_no_subject
    task = Struct.new(:id, :subject).new(142, 'Zopf 2026 for 7 people')

    assert_not card_filter(query: '2026').match?(task)
    assert_not card_filter(query: '#7').match?(task)
    assert card_filter(query: 'zopf 2026').match?(task)
  end

  def test_a_search_hides_nothing
    with_backlog_board do |board|
      assert_not hides?(card_filter(query: 'zopf'), board.task(subject: 'Brezel'))
    end
  end

  def test_the_address_keeps_only_known_statuses_and_a_trimmed_search
    known = IssueStatus.first.id.to_s
    params = ActionController::Parameters.new(statuses: [known, '999999'], hide_closed: '1', q: ' zopf ')
    filter = PiBoardCardFilter.from_params(params)

    assert_equal [known], filter.status_ids
    assert filter.hide_closed?
    assert_equal 'zopf', filter.query
  end

  def test_the_parameters_keep_what_is_set_and_nothing_else
    assert_empty card_filter.to_params
    assert_equal({ statuses: ['1'], hide_closed: '1', q: 'a' },
                 card_filter(status_ids: ['1'], hide_closed: true, query: 'a').to_params)
  end
end
