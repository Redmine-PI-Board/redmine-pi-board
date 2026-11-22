# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# PB-908: while a board's data is built, the context answers each card's
# iteration, PI, team and load once; outside that it always reads them anew.
class PiBoardContextMemoTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def test_answers_are_kept_only_while_memoizing
    with_backlog_board do |board|
      context = board.context
      task = board.task(iteration: 1, team: 'Alpha')

      context.memoizing do
        assert_equal board.version(1).id, context.iteration_of(task).id
        task.fixed_version = board.version(2)
        assert_equal board.version(1).id, context.iteration_of(task).id, 'kept while memoizing'
      end
      assert_equal board.version(2).id, context.iteration_of(task).id, 'read anew afterwards'
    end
  end

  def test_nested_memoizing_keeps_the_outer_answers
    with_backlog_board do |board|
      context = board.context
      task = board.task(iteration: 1)

      context.memoizing do
        context.memoizing { context.iteration_of(task) }
        task.fixed_version = board.version(2)
        assert_equal board.version(1).id, context.iteration_of(task).id
      end
    end
  end

  def test_the_iteration_after_another
    with_backlog_board do |board|
      context = board.context
      first, second = context.pi(PiBoardBacklogBoard::PI).iterations

      assert_equal second, context.iteration_after(first)
      assert_nil context.iteration_after(nil)
    end
  end
end
