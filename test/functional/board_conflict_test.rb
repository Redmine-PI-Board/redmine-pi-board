# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_request_support'
require_relative '../test_helper'

# Several people change the same tasks at the same time. A change is refused only if someone else changed
# the same thing after the user saw it, and then the user is told who and what; every other change is saved,
# and nobody's change is lost.
class BoardConflictTest < Redmine::ControllerTest
  include PiBoardBacklogSupport
  tests ProgramBoardsController
  include PiBoardRequestSupport

  def setup
    @request.session[:user_id] = 1
  end

  # What the board of a user shows of a task: the version its card carries.
  def shown(task) = PiBoardVersion.of(PiBoardVersion.with(Issue).find(task.id))

  def drop(board, task, version, **to)
    request_to PiBoardCardPlacesController, :patch, :update, xhr: true,
               params: { project_id: board.project.identifier, card_id: task.id, pi: PiBoardBacklogBoard::PI, lock_version: version, **to }
  end

  # A change of the task in Redmine by this user, with its entry in the history.
  def change(task, user, **attributes)
    issue = Issue.find(task.id)
    issue.init_journal(user)
    issue.update!(attributes)
  end

  # The block runs while someone else saves the task between its reading and its saving by the board, this many times.
  def overtaken(times:, by:, task:)
    save = PiBoardIssueUpdater.instance_method(:save_all)
    test = self
    PiBoardIssueUpdater.define_method(:save_all) do |*args|
      test.change(task, by, subject: "Overtaken, #{times} to go") if (times -= 1) >= 0
      save.bind_call(self, *args)
    end
    yield
  ensure
    PiBoardIssueUpdater.define_method(:save_all, save)
  end

  def test_a_change_of_something_else_by_someone_else_is_kept_and_the_users_change_is_saved
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      version = shown(task)
      change(task, board.member, subject: 'Better name')

      drop(board, task, version, iteration_id: board.version(2).id)

      assert_response :success
      assert_equal ['Better name', board.version(2)], [task.reload.subject, task.fixed_version]
    end
  end

  def test_a_change_of_the_same_by_someone_else_is_not_overwritten_and_the_user_is_told_who_changed_what
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      version = shown(task)
      other = board.member
      change(task, other, fixed_version_id: nil)

      drop(board, task, version, iteration_id: board.version(2).id)

      assert_response :conflict
      assert_nil task.reload.fixed_version
      assert_equal ["#{other.name} changed ##{task.id} meanwhile (Target version deleted (2026-PI4-I1)), " \
                    'so your change was not saved. If it is still right, make it again.'], response.parsed_body['errors']
    end
  end

  def test_the_message_tells_no_change_the_user_may_not_see
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      version = shown(task)
      change(task, board.member, fixed_version_id: nil)
      Journal.any_instance.stubs(:visible_details).returns([])

      drop(board, task, version, iteration_id: board.version(2).id)

      assert_response :conflict
      assert_equal [I18n.t(:notice_issue_update_conflict)], response.parsed_body['errors']
    end
  end

  # Somebody whose role lost the field while their board was open: the team they see is not the team it is in now.
  def test_a_change_of_a_field_the_user_may_no_longer_see_is_refused_without_its_value
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      version = shown(task)
      change(task, board.member, custom_field_values: { board.team_field.id.to_s => 'Beta' })
      board.team_field.update!(visible: false, roles: [Role.find(2)])
      @request.session[:user_id] = board.user_with(:view_issues, :edit_issues, :view_program_board, :edit_program_board).id

      drop(board, task, version, team_id: 'Alpha')

      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_move_forbidden)], response.parsed_body['errors']
      assert_equal 'Beta', task.reload.custom_field_value(board.team_field)
    end
  end

  def test_the_users_own_changes_never_refuse_the_next_one
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      version = shown(task)

      drop(board, task, version, iteration_id: board.version(2).id)
      drop(board, task, version, iteration_id: '')
      drop(board, task, version, assignee_id: board.member.id)
      drop(board, task, version, iteration_id: board.version(1).id, team_id: 'Alpha')

      assert_response :success
      assert_equal [board.version(1), 'Alpha'], [task.reload.fixed_version, task.custom_field_value(board.team_field)]
      assert_not_nil task.assigned_to
    end
  end

  # A card dropped into a full place renumbers the other cards of the cell, which nobody of the others changed on purpose.
  def test_a_new_order_of_the_cell_by_someone_else_refuses_no_move
    with_backlog_board do |board|
      task = board.task(iteration: 1, rank: 1)
      version = shown(task)
      board.set_rank(task, 2)
      Journal.create!(journalized: task, user: board.member, details: [JournalDetail.new(property: 'cf', prop_key: board.settings['rank_field_id'], old_value: '1', value: '2')])

      drop(board, task, version, iteration_id: board.version(2).id, after_id: '')

      assert_response :success
      assert_equal board.version(2), task.reload.fixed_version
    end
  end

  # A new task changes its PI-Feature too, which must not refuse the next change of the feature.
  def test_a_task_added_by_someone_else_refuses_no_change_of_its_feature
    with_backlog_board do |board|
      feature = board.feature(rank: 1000)
      last = board.feature(rank: 2000)
      version = shown(feature)
      User.current = board.member
      board.task(parent: feature, estimate: 4)

      request_to PiBoardFeaturesController, :patch, :update, params: { project_id: board.project.identifier, pi: PiBoardBacklogBoard::PI,
                                                                       id: feature.id, after_id: '', lock_version: version }

      assert_response :success
      assert_operator board.rank(feature), :>, board.rank(last)
    end
  end

  # A change without an entry in the history, for instance by a script: nobody can tell what it was.
  def test_a_change_the_history_does_not_tell_refuses_the_move
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      version = shown(task)
      task.reload.update!(subject: 'Changed by a script')

      drop(board, task, version, iteration_id: board.version(2).id)

      assert_response :conflict
      assert_equal [I18n.t(:notice_issue_update_conflict)], response.parsed_body['errors']
      assert_equal board.version(1), task.reload.fixed_version
    end
  end

  def test_a_change_overtaken_while_it_is_saved_is_made_again_on_what_is_there_now
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      overtaken(times: 2, by: board.member, task: task) do
        drop(board, task, shown(task), iteration_id: board.version(2).id)
      end

      assert_response :success
      assert_equal ['Overtaken, 0 to go', board.version(2)], [task.reload.subject, task.fixed_version]
    end
  end

  def test_a_carry_over_and_a_proposed_move_overtaken_while_they_are_saved_are_made_again_too
    with_backlog_board do |board|
      carried, proposed = Array.new(2) { board.task(iteration: 1) }
      project = { project_id: board.project.identifier }

      overtaken(times: 2, by: board.member, task: carried) do
        @request.accept = 'application/json'
        request_to PiBoardSpilloversController, :post, :carry_over,
                   params: { **project, card_id: carried.id, lock_version: shown(carried), iteration: board.version(1).id }
      end
      assert_response :success
      overtaken(times: 2, by: board.member, task: proposed) do
        request_to PiBoardMovesController, :post, :create,
                   params: { **project, pi: PiBoardBacklogBoard::PI, moves: [{ id: proposed.id, iteration_id: board.version(2).id, lock_version: shown(proposed) }] }
      end

      assert_equal [[]], response.parsed_body['results'].pluck('errors')
      [carried, proposed].each { |task| assert_equal ['Overtaken, 0 to go', board.version(2)], [task.reload.subject, task.fixed_version] }
    end
  end

  def test_a_change_overtaken_again_and_again_is_refused
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      overtaken(times: 9, by: board.member, task: task) do
        drop(board, task, shown(task), iteration_id: board.version(2).id)
      end

      assert_response :conflict
      assert_equal board.version(1), task.reload.fixed_version
      assert_equal PiBoardBaseController::RUNS, task.journals.count
    end
  end
end
