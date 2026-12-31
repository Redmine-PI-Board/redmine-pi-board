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

  # What Redmine says does not tell what to do.
  def test_a_cycle_is_refused_with_a_way_out
    with_dependency_board do |board|
      first = board.task
      second = board.task
      board.relate(first, second)

      assert_equal [I18n.t(:text_pi_board_dependency_circular)], updater(board).add(second, first, 'successor')
      assert_equal 1, IssueRelation.where(issue_from_id: [first.id, second.id]).count
    end
  end

  def test_a_subtask_another_relation_and_another_project_are_refused_with_a_way_out
    with_dependency_board do |board|
      card = board.task
      subtask = Issue.generate!(project: board.project, parent_issue_id: card.id, author: User.find(1))
      related = board.task
      board.relate(card, related, 'relates')
      elsewhere = Issue.generate!(project: Project.generate_with_parent!(board.project), author: User.find(1))

      with_settings(cross_project_issue_relations: '0') do
        { subtask => :text_pi_board_dependency_subtask, related => :text_pi_board_dependency_exists,
          elsewhere => :text_pi_board_dependency_other_project }.each do |other, reason|
          assert_equal [I18n.t(reason)], updater(board).add(card.reload, other.reload, 'successor')
        end
      end
    end
  end

  def test_a_refusal_of_another_plugin_is_shown_in_its_own_words
    with_dependency_board do |board|
      refusal = ActiveModel::Errors.new(IssueRelation.new)
      refusal.add(:base, 'Not in the last week of a PI')
      IssueRelation.any_instance.stubs(save: false, errors: refusal)

      assert_equal ['Not in the last week of a PI'], updater(board).add(board.task, board.task, 'successor')
    end
  end

  def test_a_dependency_that_exists_counts_as_added
    with_dependency_board do |board|
      card = board.task
      other = board.task
      assert_empty updater(board).add(card, other, 'successor')

      assert_empty updater(board).add(card, other, 'successor')
      assert_empty updater(board).add(other, card, 'predecessor')
      assert_equal 1, IssueRelation.where(issue_from_id: card.id, issue_to_id: other.id).count
      assert_equal 1, card.reload.journals.count
    end
  end

  # Both pass the checks for a relation that is there, and the database refuses the second one.
  def test_two_people_who_add_the_same_dependency_at_once_both_succeed
    with_dependency_board do |board|
      card = board.task
      other = board.task
      board.relate(card, other)
      ActiveRecord::Validations::UniquenessValidator.any_instance.stubs(:validate_each)

      IssueRelation.stubs(:exists?).returns(false, true)
      assert_empty updater(board).add(card, other, 'successor')

      # The other one made a relation of another type.
      IssueRelation.stubs(:exists?).returns(false, false)
      assert_equal [I18n.t(:text_pi_board_dependency_exists)], updater(board).add(card, other, 'successor')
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
