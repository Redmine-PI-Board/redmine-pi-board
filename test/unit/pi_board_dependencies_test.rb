require_relative '../support/pi_board_dependency_board'

class PiBoardDependenciesTest < ActiveSupport::TestCase
  include PiBoardDependencySupport

  def dependencies(board, tasks, user = User.current)
    PiBoardDependencies.new(PiBoardSettings.new(board.settings), tasks.map(&:id), user)
  end

  def ids(links)
    links.map { |link| link.issue.id }
  end

  def test_precedes_relation_gives_a_predecessor_and_a_successor
    with_dependency_board do |board|
      first = board.task
      second = board.task
      board.relate(first, second)
      deps = dependencies(board, [first, second])

      assert_equal [second.id], ids(deps.successors(first))
      assert_equal [first.id], ids(deps.predecessors(second))
      assert_empty deps.predecessors(first)
      assert_empty deps.successors(second)
    end
  end

  def test_blocks_relation_is_read_when_configured
    with_dependency_board(relation_type: 'blocks') do |board|
      blocker = board.task
      blocked = board.task
      board.relate(blocker, blocked, 'blocks')
      deps = dependencies(board, [blocker, blocked])

      assert_equal [blocked.id], ids(deps.successors(blocker))
      assert_equal [blocker.id], ids(deps.predecessors(blocked))
    end
  end

  def test_relations_of_the_other_dependency_type_are_ignored
    with_dependency_board(relation_type: 'blocks') do |board|
      first = board.task
      second = board.task
      board.relate(first, second, 'precedes')

      assert_empty dependencies(board, [first, second]).successors(first)
    end
  end

  def test_other_relation_types_are_no_dependencies
    with_dependency_board do |board|
      first = board.task
      second = board.task
      board.relate(first, second, 'relates')
      board.relate(second, first, 'duplicates')
      deps = dependencies(board, [first, second])

      assert_equal({ predecessors: 0, successors: 0 }, deps.counts(first))
      assert_equal({ predecessors: 0, successors: 0 }, deps.counts(second))
    end
  end

  def test_links_carry_the_relation_and_are_ordered_by_issue_number
    with_dependency_board do |board|
      card = board.task
      later = board.task
      earlier = board.task
      board.relate(card, later)
      board.relate(card, earlier)
      links = dependencies(board, [card]).successors(card)

      assert_equal [later.id, earlier.id].sort, ids(links)
      assert(links.all? { |link| link.relation.is_a?(IssueRelation) })
    end
  end

  def test_issues_the_user_may_not_see_are_left_out
    with_dependency_board do |board|
      card = board.task
      secret = board.task
      board.relate(card, secret)
      Issue.where(id: secret.id).update_all(is_private: true)
      limited = board.user_with(:view_issues, :view_program_board)

      assert_equal [secret.id], ids(dependencies(board, [card]).successors(card))
      assert_empty dependencies(board, [card], limited).successors(card)
    end
  end

  def test_stamp_part_changes_with_the_dependencies
    with_dependency_board do |board|
      first = board.task
      second = board.task
      settings = PiBoardSettings.new(board.settings)
      before = PiBoardDependencies.stamp_part(settings, [first.id, second.id])
      relation = board.relate(first, second)
      with_relation = PiBoardDependencies.stamp_part(settings, [first.id, second.id])
      relation.destroy

      assert_not_equal before, with_relation
      assert_equal before, PiBoardDependencies.stamp_part(settings, [first.id, second.id])
    end
  end

  def test_settings_default_to_precedes_and_accept_blocks
    assert_equal 'precedes', PiBoardSettings.new({}).dependency_relation_type
    assert_equal 'blocks', PiBoardSettings.new('dependency_relation_type' => 'blocks').dependency_relation_type
    assert_equal 'precedes', PiBoardSettings.new('dependency_relation_type' => 'relates').dependency_relation_type
  end
end
