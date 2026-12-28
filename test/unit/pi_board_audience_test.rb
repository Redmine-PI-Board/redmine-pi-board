# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_audience_support'
require_relative '../support/pi_board_state_support'

# Which open boards get a change sent, and which are only told that something changed (PiBoardOpenBoards,
# PiBoardAudience).
class PiBoardAudienceTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport
  include PiBoardAudienceSupport
  include PiBoardStateSupport

  def setup
    setup_state_cache
  end

  def teardown
    forget_boards
    teardown_state_cache
  end

  # Two people with the same role, whose boards know of each other after the first message.
  def with_audience
    with_backlog_board do |board|
      role = Role.generate!(permissions: [:view_issues, :view_program_board, :edit_issues, :edit_program_board])
      role.copy_workflow_rules(Role.find(1)) # Additionals lets nobody be an assignee whose role has no workflow
      people = Array.new(2) { User.generate!.tap { |user| User.add_to_project(user, board.project, role) } }
      task = board.task(subject: 'Before', iteration: 1, team: 'Alpha')
      boards = people.map { |user| listening_board(user, board.project) }
      tell(board.project)
      boards.each { |listener| listener.messages.clear }
      yield board, task, boards, role
    end
  end

  def leave(board, listener) = Member.find_by(user_id: listener.current_user.id, project_id: board.project.id)&.destroy

  def test_what_changed_is_worked_out_once_and_sent_to_both
    with_audience do |board, task, boards, _|
      task.update!(subject: 'After')
      work = state_work { tell(board.project) }

      assert_equal 1, work[:update]
      message = boards.first.messages.sole
      assert_equal message, boards.second.messages.sole
      assert_equal ['After'], sent_cards(message).pluck('subject')
    end
  end

  # With them a board can tell whether it shows everything; if not, it asks (board_live_updates_system_test.rb).
  def test_a_message_names_the_version_of_the_whole_board
    with_audience do |board, task, boards, _|
      shown = PiBoardAudience.shown_on(boards.first).stamps
      2.times { |n| task.update!(subject: "Subject #{n}") && tell(board.project) }

      boards.first.messages.each do |message|
        answer = JSON.parse(message[:answer])
        shown = shown.merge(answer['stamps']).compact
        assert_equal PiBoardParts.version(shown.values), answer['version']
      end
      assert_equal 2, boards.first.messages.size
    end
  end

  # Whoever made the change waits for the message with it.
  def test_a_change_that_no_board_shows_tells_how_far_the_boards_are
    with_audience do |board, _, boards, _|
      board.project.trackers << (neither = Tracker.find(3)) # neither for tasks nor for PI-Features
      Issue.generate!(project: board.project, tracker: neither)
      tell(board.project)

      answer = JSON.parse(boards.first.messages.last[:answer])
      assert_equal [{}, {}], answer.values_at('stamps', 'parts')
      assert_operator answer['seen'].to_i, :>=, PiBoardChange.maximum(:id)
    end
  end

  def test_who_is_removed_from_the_project_is_not_sent_the_change
    with_audience do |board, task, (gone, stays), _|
      leave(board, gone)
      task.update!(subject: 'Secret')
      tell(board.project) # worked out for the first of them, who may not see the board any more: all ask
      assert_equal [[CHANGED], [CHANGED]], [gone.messages, stays.messages]

      2.times { |n| task.update!(subject: "Secret #{n}") && tell(board.project) }
      assert_equal [CHANGED], gone.messages.uniq
      assert_equal 'Secret 1', sent_cards(stays.messages.last).sole['subject']
    end
  end

  def test_the_others_still_get_it_when_somebody_else_s_rights_changed
    with_audience do |board, task, (stays, gone), _|
      leave(board, gone)
      task.update!(subject: 'Secret')
      tell(board.project)

      assert_equal 'Secret', sent_cards(stays.messages.sole).sole['subject']
      assert_equal [CHANGED], gone.messages
    end
  end

  # Told that something changed, they ask, and Redmine answers with what they still may see.
  def assert_only_told(gone, stays, task, project)
    task.update!(subject: 'Secret')
    tell(project)
    assert_equal [CHANGED], gone.messages
    assert_equal 'Secret', sent_cards(stays.messages.sole).sole['subject']
  end

  def test_who_loses_a_right_is_not_sent_the_change
    with_audience do |board, task, (stays, gone), _|
      reader = Role.generate!(permissions: [:view_program_board])
      2.times { tell(board.project) } # the first one finds a new role
      [stays, gone].each { |listener| listener.messages.clear }
      Member.find_by(user_id: gone.current_user.id, project_id: board.project.id).update!(role_ids: [reader.id])
      assert_not task.visible?(User.find(gone.current_user.id))

      assert_only_told(gone, stays, task, board.project)
    end
  end

  def test_who_may_no_longer_see_a_field_is_not_sent_its_values
    with_audience do |board, task, boards, _|
      IssueCustomField.find(board.team_field.id).update!(visible: false, roles: [Role.find(1)])
      board.set_team(task, 'Beta')
      tell(board.project)
      assert_equal [[CHANGED], [CHANGED]], boards.map(&:messages)

      2.times { |n| task.reload.update!(subject: "Task #{n}") && tell(board.project) }
      assert_equal 'Task 1', sent_cards(boards.first.messages.last).sole['subject']
    end
  end

  # The start of an iteration is on no card, but in the frame of the board that is sent when the start changes.
  def test_who_may_not_see_the_start_dates_is_sent_none
    with_audience do |board, _, (sees, does_not), role|
      planner = Role.generate!(permissions: role.permissions)
      Member.find_by(user_id: sees.current_user.id, project_id: board.project.id).update!(role_ids: [planner.id])
      field = VersionCustomField.create!(name: 'Start', field_format: 'date', visible: false, roles: [planner])
      with_board_settings(board, 'iteration_start_field_id' => field.id.to_s) do
        change = lambda do |n, day|
          board.version(2).reload.update!(custom_field_values: { field.id.to_s => day })
          board.task(subject: "Task #{n}", iteration: 1)
          travel PiBoardState::CHECK_AFTER + 1.second
          tell(board.project)
        end
        2.times { |n| change.call(n, "2026-11-1#{n + 6}") }
        [sees, does_not].each { |listener| listener.messages.clear }
        change.call(2, '2026-11-19')

        dates = [sees, does_not].map { |listener| JSON.parse(listener.messages.sole[:answer]).dig('parts', 'frame', 'columns', -1, 'dates') }
        assert_equal ['11/19/2026 – 11/27/2026', nil], dates
        assert_equal ['Task 2'], sent_cards(does_not.messages.sole).pluck('subject')
      end
    end
  end

  # Under Redmine's default visibility the members of a group see the private issues that are assigned to it.
  def test_who_leaves_a_group_is_not_sent_the_change
    with_audience do |board, task, (stays, gone), _|
      group = Group.generate! # without a role in the project: only who sees the task depends on it
      group.users << [stays, gone].map(&:current_user)
      task.update_columns(is_private: true, assigned_to_id: group.id)
      2.times { |n| task.reload.update!(subject: "Task #{n}") && tell(board.project) }
      assert_same stays.audience, gone.audience
      [stays, gone].each { |listener| listener.messages.clear }

      group.users.delete(gone.current_user)
      assert_not task.reload.visible?(User.find(gone.current_user.id))
      assert_only_told(gone, stays, task, board.project)
    end
  end

  def test_who_no_longer_may_see_a_private_task_is_not_sent_the_change
    with_audience do |board, task, (stays, gone), _|
      task.update!(is_private: true, author: stays.current_user, assigned_to: gone.current_user)
      2.times { tell(board.project) }
      assert_same stays.audience, gone.audience
      [stays, gone].each { |listener| listener.messages.clear }

      task.update!(assigned_to: nil)
      3.times { |n| task.update!(subject: "Secret #{n}") && tell(board.project) }
      assert_equal CHANGED, gone.messages.first
      assert_no_match(/Secret|card-/, gone.messages.to_json)
      assert_equal 'Secret 2', sent_cards(stays.messages.last).sole['subject']
    end
  end

  def test_who_signed_out_is_not_sent_the_change
    with_audience do |board, task, (stays, gone), _|
      Rails.application.config.stubs(:redmine_verify_sessions).returns(true)
      [stays, gone].each { |listener| listener.session_token = listener.current_user.generate_session_token }
      Token.find_by(value: gone.session_token).destroy
      task.update!(subject: 'Secret')
      tell(board.project)

      assert_equal 'Secret', sent_cards(stays.messages.sole).sole['subject']
      assert_equal [CHANGED], gone.messages
    end
  end

  # The changes are worked out with the rights of the first of them. If these have grown, they are not for the others.
  def test_what_one_of_them_may_see_since_just_now_is_not_sent_to_the_others
    with_audience do |board, task, (first, second), _|
      secret = board.task(subject: 'Secret', iteration: 1)
      secret.update!(is_private: true)
      listening_board(User.find(1), board.project) # an administrator, whose board has shown it here before
      3.times { |n| task.update!(subject: "Task #{n}") && tell(board.project) }
      assert_same first.audience, second.audience
      [first, second].each { |listener| listener.messages.clear }

      first.current_user.update!(admin: true)
      secret.update!(subject: 'Secret plan')
      tell(board.project)
      assert_equal [[CHANGED], [CHANGED]], [first.messages, second.messages]
    end
  end

  # The rights are read after the changes, so they are at least as new.
  def test_who_loses_a_right_while_the_changes_are_worked_out_is_not_sent_them
    with_audience do |board, task, (stays, gone), _|
      task.update!(subject: 'Secret')
      ActiveSupport::Notifications.subscribed(->(*) { leave(board, gone) }, 'update.pi_board') { tell(board.project) }

      assert_equal 'Secret', sent_cards(stays.messages.sole).sole['subject']
      assert_equal [CHANGED], gone.messages
    end
  end

  # A key that is no longer right when a board gets its audience: the rights read before it tell with the next change.
  def test_who_loses_a_right_while_their_board_joins_is_not_sent_changes
    with_audience do |board, task, (stays, gone), _|
      gone.audience = nil
      key_known = ->(*, payload) { leave(board, gone) if query?(payload, "FROM #{PiBoardChange.table_name}") && User.current == gone.current_user }
      ActiveSupport::Notifications.subscribed(key_known, 'sql.active_record') { tell(board.project) }
      assert_same stays.audience, gone.audience
      assert_not User.find(gone.current_user.id).member_of?(board.project)

      task.update!(subject: 'Secret')
      tell(board.project)
      assert_equal 'Secret', sent_cards(stays.messages.last).sole['subject']
      assert_equal [CHANGED], gone.messages.uniq
    end
  end

  # A new day may end an iteration, and it does not begin for everybody at the same time.
  def test_who_has_another_day_is_not_sent_the_same
    travel_to Time.utc(2026, 11, 13, 9) # the last day of the iteration, in Auckland too
    with_audience do |board, task, (here, auckland), _|
      auckland.current_user.pref.update!(time_zone: 'Auckland')
      2.times { tell(board.project) } # the first one finds the other time zone, but no other day
      assert_same here.audience, auckland.audience

      travel_to Time.utc(2026, 11, 13, 12)
      task.update!(subject: 'After')
      tell(board.project)
      assert_equal 'After', sent_cards(here.messages.last).sole['subject']
      assert_equal CHANGED, auckland.messages.last
    end
  end

  # Under Redmine's default visibility only the author and the assignee see a private issue.
  def test_a_task_that_becomes_private_is_sent_to_nobody
    with_audience do |board, task, boards, _|
      task.update!(is_private: true, subject: 'Secret', assigned_to: boards.second.current_user)
      tell(board.project)

      assert_equal [[CHANGED], [CHANGED]], boards.map(&:messages)
    end
  end

  def test_who_sees_a_private_task_shares_nothing_with_who_does_not
    with_audience do |board, task, (other, assignee), _|
      task.update!(is_private: true, assigned_to: assignee.current_user)
      2.times { tell(board.project) }
      [other, assignee].each { |listener| listener.messages.clear }
      task.update!(subject: 'Secret')
      tell(board.project)

      assert_equal 'Secret', sent_cards(assignee.messages.sole).sole['subject']
      assert_not_includes other.messages.to_json, 'Secret'
    end
  end

  def test_a_role_for_own_issues_only_shares_nothing
    with_audience do |board, task, boards, role|
      role.update!(issues_visibility: 'own')
      task.update!(author: boards.first.current_user)
      3.times { |n| task.update!(subject: "Task #{n}") && tell(board.project) }

      assert_equal [CHANGED], boards.flat_map(&:messages).uniq
      assert_equal [false, false], boards.map(&:audience)
    end
  end

  # People of the board in a project where the user has no role: whom Redmine shows them depends on all their projects.
  def test_who_does_not_see_everybody_of_the_board_shares_nothing
    with_audience do |board, task, boards, _|
      Project.generate_with_parent!(board.project, is_public: false)
      3.times { |n| task.update!(subject: "Task #{n}") && tell(board.project) }

      assert_equal [CHANGED], boards.flat_map(&:messages).uniq
      assert_equal [false, false], boards.map(&:audience)
    end
  end

  def test_another_language_is_another_audience
    with_audience do |board, task, (english, german), _|
      german.current_user.update!(language: 'de')
      3.times { |n| task.update!(subject: "Task #{n}") && tell(board.project) }

      nobody = [:en, :de].map { |locale| I18n.t(:label_pi_board_unassigned, locale: locale) }
      assert_equal(nobody, [english, german].map { |listener| sent_cards(listener.messages.last).sole['assignee'] })
      assert_not_same english.audience, german.audience
    end
  end

  # The filters of a board's address are applied to what it is sent, as they are to what it asks for.
  def test_another_filter_is_another_audience
    with_audience do |board, task, (first, _), _|
      open_only = listening_board(first.current_user, board.project, { hide_closed: '1' })
      tell(board.project)
      task.update!(status: IssueStatus.find_by(is_closed: true))
      tell(board.project)

      assert_equal([nil, [task.id]], [first, open_only].map { |listener| JSON.parse(listener.messages.last[:answer]).dig('parts', 'frame', 'hidden') })
    end
  end

  def test_after_an_error_everybody_asks
    with_audience do |board, task, boards, _|
      task.update!(subject: 'After')
      PiBoardRights.stubs(:of).raises(ActiveRecord::StatementInvalid, 'connection lost')
      Rails.logger.expects(:warn).with(regexp_matches(/\API board changes not sent: .*connection lost/))
      tell(board.project)

      assert_equal [[CHANGED], [CHANGED]], boards.map(&:messages)
    end
  end

  def test_a_board_whose_audience_cannot_be_found_asks
    with_backlog_board do |board|
      listener = listening_board(board.member, board.project)
      PiBoardRights.stubs(:of).raises(ActiveRecord::StatementInvalid, 'connection lost')
      Rails.logger.expects(:warn).with(regexp_matches(/\API board without an audience: .*connection lost/))
      tell(board.project)

      assert_equal [CHANGED], listener.messages
      assert_nil listener.audience, 'is looked for with the next change'
    end
  end

  # What a board says it shows comes from its browser.
  def test_a_board_that_cannot_be_shown_does_not_keep_the_others_from_an_audience
    with_audience do |board, _, (broken, listener), _|
      [broken, listener].each { |asking| asking.audience = nil }
      broken.stubs(:view_params).raises(Rack::QueryParser::InvalidParameterError, 'invalid %-encoding')
      Rails.logger.expects(:warn).with(regexp_matches(/\API board without an audience: .*invalid %-encoding/))
      tell(board.project)

      assert_nil broken.audience
      assert_instance_of PiBoardAudience, listener.audience
    end
  end

  def test_a_board_whose_user_is_gone_asks
    with_backlog_board do |board|
      listener = listening_board(User.generate!, board.project)
      User.find(listener.current_user.id).destroy
      tell(board.project)

      assert_equal [CHANGED], listener.messages
    end
  end

  # Both boards hear of the change in the same moment.
  def test_the_worker_tells_all_boards_together
    with_audience do |board, task, boards, _|
      task.update!(subject: 'After')
      2.times { PiBoardOpenBoards.changed(board.project) }
      wait_for_worker

      assert_equal [1, 1], boards.map { |listener| listener.messages.size }
    end
  end

  # The thread pool itself says nothing about an error.
  def test_an_error_of_the_worker_is_logged_and_the_next_change_is_told
    with_audience do |board, _, boards, _|
      { Setting => :check_cache, Rails.application.executor => :wrap }.each do |object, method|
        object.stubs(method).raises(ActiveRecord::ConnectionNotEstablished, 'no database')
        Rails.logger.expects(:warn).with(regexp_matches(/\API board changes not told: .*no database/))
        PiBoardOpenBoards.changed(board.project)
        wait_for_worker
        object.unstub(method)
      end
      assert_equal [0, 0], boards.map { |listener| listener.messages.size }

      PiBoardOpenBoards.changed(board.project)
      wait_for_worker
      assert_equal [1, 1], boards.map { |listener| listener.messages.size }
    end
  end

  def wait_for_worker
    done = Concurrent::Event.new
    PiBoardOpenBoards.instance_variable_get(:@worker).post { done.set }
    assert done.wait(10), 'the worker is done'
  end
end
