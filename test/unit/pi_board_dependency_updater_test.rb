# frozen_string_literal: true

require_relative '../support/pi_board_dependency_board'

class PiBoardDependencyUpdaterTest < ActiveSupport::TestCase
  include PiBoardDependencySupport

  def updater(board, user = User.current)
    PiBoardDependencyUpdater.new(board.context, user)
  end

  def test_successor_is_stored_as_precedes_from_the_card
    with_dependency_board do |board|
      card = board.task
      other = board.task

      assert_empty updater(board).add(card, other, 'successor')
      relation = IssueRelation.find_by!(issue_from_id: card.id, issue_to_id: other.id)
      assert_equal 'precedes', relation.relation_type
    end
  end

  def test_predecessor_is_stored_as_precedes_from_the_other_task
    with_dependency_board do |board|
      card = board.task
      other = board.task

      assert_empty updater(board).add(card, other, 'predecessor')
      relation = IssueRelation.find_by!(issue_from_id: other.id, issue_to_id: card.id)
      assert_equal 'precedes', relation.relation_type
    end
  end

  def test_blocks_type_is_used_when_configured
    with_dependency_board(relation_type: 'blocks') do |board|
      card = board.task
      other = board.task
      third = board.task

      assert_empty updater(board).add(card, other, 'successor')
      assert_empty updater(board).add(card, third, 'predecessor')
      assert_equal 'blocks', IssueRelation.find_by!(issue_from_id: card.id, issue_to_id: other.id).relation_type
      assert_equal 'blocks', IssueRelation.find_by!(issue_from_id: third.id, issue_to_id: card.id).relation_type
    end
  end

  def test_creating_a_dependency_is_recorded_in_the_history_of_both_issues
    with_dependency_board do |board|
      card = board.task
      other = board.task

      updater(board).add(card, other, 'successor')

      assert_equal 1, card.reload.journals.count
      assert_equal 1, other.reload.journals.count
    end
  end

  def test_a_cycle_is_refused_with_redmines_message
    with_dependency_board do |board|
      first = board.task
      second = board.task
      board.relate(first, second)

      errors = updater(board).add(second, first, 'successor')

      assert errors.any?
      assert_match(/circular/i, errors.join(' '))
      assert_equal 1, IssueRelation.where(issue_from_id: [first.id, second.id]).count
    end
  end

  def test_a_duplicate_is_refused
    with_dependency_board do |board|
      card = board.task
      other = board.task
      assert_empty updater(board).add(card, other, 'successor')

      assert updater(board).add(card, other, 'successor').any?
      assert_equal 1, IssueRelation.where(issue_from_id: card.id, issue_to_id: other.id).count
    end
  end

  # Two people add the same dependency at once: both pass Redmine's check for a duplicate,
  # and the database refuses the second one.
  def test_a_duplicate_added_at_the_same_moment_is_refused_with_a_message
    with_dependency_board do |board|
      card = board.task
      other = board.task
      board.relate(card, other)
      ActiveRecord::Validations::UniquenessValidator.any_instance.stubs(:validate_each)

      assert_equal [I18n.t(:text_pi_board_dependency_exists)], updater(board).add(card, other, 'successor')
      assert_equal 1, IssueRelation.where(issue_from_id: card.id, issue_to_id: other.id).count
    end
  end

  def test_a_task_cannot_depend_on_itself
    with_dependency_board do |board|
      card = board.task

      assert_no_difference 'IssueRelation.count' do
        assert updater(board).add(card, card, 'successor').any?
      end
    end
  end

  def test_user_without_the_right_to_manage_relations_is_refused
    with_dependency_board do |board|
      card = board.task
      other = board.task
      user = board.user_with(:view_issues, :view_program_board, :edit_program_board)

      assert_no_difference 'IssueRelation.count' do
        assert_equal [I18n.t(:text_pi_board_dependency_forbidden)], updater(board, user).add(card, other, 'successor')
      end
    end
  end

  def test_user_without_edit_program_board_is_refused
    with_dependency_board do |board|
      card = board.task
      other = board.task
      user = board.user_with(:view_issues, :view_program_board, :manage_issue_relations)

      assert_no_difference 'IssueRelation.count' do
        assert updater(board, user).add(card, other, 'successor').any?
      end
    end
  end

  def test_user_with_both_permissions_may_create_and_remove
    with_dependency_board do |board|
      card = board.task
      other = board.task
      user = board.user_with(:view_issues, :view_program_board, :edit_program_board, :manage_issue_relations)

      assert_difference 'IssueRelation.count', 1 do
        assert_empty updater(board, user).add(card, other, 'successor')
      end
      relation = IssueRelation.find_by!(issue_from_id: card.id, issue_to_id: other.id)
      assert_difference 'IssueRelation.count', -1 do
        assert_empty updater(board, user).remove(card, relation)
      end
    end
  end

  def test_remove_deletes_the_relation_and_records_it_in_the_history
    with_dependency_board do |board|
      card = board.task
      other = board.task
      relation = board.relate(card, other)

      assert_empty updater(board).remove(card, relation)

      assert_nil IssueRelation.find_by(id: relation.id)
      assert_equal 1, card.reload.journals.count
      assert_equal 1, other.reload.journals.count
    end
  end

  # A relation made in Redmine can come from an issue outside the board. The card shows it, so the card removes it.
  def test_a_dependency_on_an_issue_outside_the_board_can_be_removed_from_the_card
    with_dependency_board do |board|
      card = board.task
      outside = Issue.generate!(project: Project.generate!, author: User.find(1))
      relation = with_settings(cross_project_issue_relations: '1') { board.relate(outside, card) }

      assert_difference 'IssueRelation.count', -1 do
        assert_empty updater(board).remove(card, relation)
      end
    end
  end

  # Redmine stores a predecessor with the other task as the start of the relation. Who may add it from the card,
  # with the relation permission in the card's project only, may also remove it there.
  def test_a_predecessor_in_a_subproject_without_the_relation_permission_can_be_removed_as_it_was_added
    with_dependency_board do |board|
      card = board.task
      subproject = Project.generate_with_parent!(board.project)
      predecessor = Issue.generate!(project: subproject, author: User.find(1))
      user = board.user_with(:view_issues, :view_program_board, :edit_program_board, :manage_issue_relations)
      User.add_to_project(user, subproject, Role.generate!(permissions: [:view_issues]))

      with_settings(cross_project_issue_relations: '1') do
        assert_empty updater(board, user).add(card, predecessor, 'predecessor')
      end
      relation = IssueRelation.find_by!(issue_from_id: predecessor.id, issue_to_id: card.id)

      assert_difference 'IssueRelation.count', -1 do
        assert_empty updater(board, user).remove(card, relation)
      end
    end
  end

  def test_remove_refuses_relations_of_another_type
    with_dependency_board do |board|
      card = board.task
      other = board.task
      relation = board.relate(card, other, 'relates')

      assert updater(board).remove(card, relation).any?
      assert IssueRelation.exists?(relation.id)
    end
  end

  def test_remove_refuses_relations_that_do_not_involve_the_card
    with_dependency_board do |board|
      card = board.task
      relation = board.relate(board.task, board.task)

      assert updater(board).remove(card, relation).any?
      assert IssueRelation.exists?(relation.id)
    end
  end
end
