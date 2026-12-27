# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_lane_stubs'
require_relative '../support/pi_board_state_support'

# The board's state is built once and then updated by changes; a board
# gets nothing, the changed parts or the whole board, and never someone else's.
class BoardStateTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport
  include PiBoardDataSupport
  include PiBoardLaneStubs
  include PiBoardStateSupport

  def setup
    @request.session[:user_id] = 1
    setup_state_cache
  end

  def teardown
    teardown_state_cache
  end

  def test_an_unchanged_board_is_built_once_and_then_answers_nothing
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')

      first = nil
      assert_equal({ build: 1 }, state_work { first = refresh(board) })
      assert_equal({}, state_work { assert_nil refresh(board, first['version']) })
      assert_response :no_content
    end
  end

  def test_a_change_is_sent_as_the_changed_parts
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      other = board.task(iteration: 1, team: 'Alpha')
      data = refresh(board)
      task.reload.update!(subject: 'Changed meanwhile')

      answer = nil
      assert_equal({ update: 1 }, state_work { answer = refresh(board, data['version']) })
      assert answer['delta']
      assert_equal 'Changed meanwhile', answer['delta']['cards'][task.id.to_s]['subject']
      assert_not_includes answer['delta']['cards'].keys, other.id.to_s
      assert_nil refresh(board, answer['version'])
    end
  end

  def test_a_moved_card_leaves_its_cell_for_the_other
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      data = refresh(board)
      task.reload.update!(fixed_version: board.version(2))

      answer = refresh(board, data['version'])
      cells = answer['delta']['cells'].to_h { |key, col, cell| [[key, col], cell['cards']] }
      assert_equal [], cells[['team:Alpha', 0]]
      assert_equal [task.id], cells[['team:Alpha', 1]]
    end
  end

  def test_a_dependency_reaches_both_cards
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 2, team: 'Alpha')
      data = refresh(board)
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')

      delta = refresh(board, data['version'])['delta']
      assert_equal 1, delta['cards'][first.id.to_s]['dependencies']['successors']
      assert_equal 1, delta['cards'][second.id.to_s]['dependencies']['predecessors']
      assert_equal [[first.id, second.id, 'blue']], delta['dependency_pairs']
    end
  end

  def test_the_panels_come_along_when_they_change
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', estimate: 8)
      data = refresh(board)
      task.reload.update!(estimated_hours: nil)

      delta = refresh(board, data['version'])['delta']
      assert_select Nokogiri::HTML5.fragment(delta['panels']['plan_check']), 'h4.pi-plan-check__check', text: /Tasks without estimate/
    end
  end

  # A change that puts a team and a person over their capacity brings both findings along.
  def test_an_update_brings_the_findings_of_the_team_and_the_person
    with_backlog_board do |board|
      anna = board.member
      PiBoardContext.any_instance.stubs(:people).returns([anna])
      task = board.task(iteration: 1, team: 'Alpha', assignee: anna, estimate: 8)
      data = refresh(board)
      over = PiBoardLoads::Load.new(days: 3, capacity: 2, unestimated: 0)
      PiBoardLoads.any_instance.stubs(:of_team).returns(over)
      PiBoardLoads.any_instance.stubs(:of_person).returns(over)
      task.reload.update!(estimated_hours: 24)

      answer = nil
      assert_equal({ update: 1 }, state_work { answer = refresh(board, data['version']) })
      plan_check = Nokogiri::HTML5.fragment(answer['delta']['panels']['plan_check'])
      assert_select plan_check, 'h4.pi-plan-check__check', text: /Teams over capacity/
      assert_select plan_check, 'h4.pi-plan-check__check', text: /People over capacity/
    end
  end

  # An absence is no card, so no change of a card affects its finding: it stays.
  def test_an_update_keeps_the_finding_of_an_absence_without_dates
    with_backlog_board do |board|
      anna = board.member
      board.project.trackers << Tracker.find(3)
      settings = board.settings.merge('absence_project_id' => board.project.id.to_s)
      settings['tracker_roles'] = settings['tracker_roles'].merge('3' => 'absence')
      with_settings(plugin_redmine_pi_board: settings) do
        Issue.generate!(project: board.project, tracker_id: 3, assigned_to: anna)
        task = board.task(iteration: 1, team: 'Alpha', estimate: 8)
        data = refresh(board)
        task.reload.update!(estimated_hours: nil)

        answer = nil
        assert_equal({ update: 1 }, state_work { answer = refresh(board, data['version']) })
        plan_check = Nokogiri::HTML5.fragment(answer['delta']['panels']['plan_check'])
        assert_select plan_check, 'h4.pi-plan-check__check', text: /Tasks without estimate/
        assert_select plan_check, 'h4.pi-plan-check__check', text: /Absences without dates/
        assert_select plan_check, 'li', text: /Absence of #{anna.name} without start or due date/
      end
    end
  end

  # A change of a dependency partner in another project is logged only for
  # the boards of that project; the board's stamp still notices it.
  def test_a_change_of_a_partner_in_another_project_reaches_the_board
    with_backlog_board do |board|
      board.version(2).update!(sharing: 'system')
      card = board.task(iteration: 1, team: 'Alpha')
      partner = Issue.generate!(project: Project.generate!, tracker: Tracker.find(1), fixed_version: board.version(2))
      with_settings(cross_project_issue_relations: '1') do
        IssueRelation.create!(issue_from: partner, issue_to: card, relation_type: 'precedes')
      end
      data = refresh(board)
      assert_not_empty data['cards'][card.id.to_s]['warnings']

      partner.reload.update!(fixed_version: nil)

      answer = refresh(board, data['version'])
      assert answer, 'the refresh has news'
      assert_empty answer['cards'][card.id.to_s]['warnings']
    end
  end

  # Redmine also changes issues without callbacks; the board's stamp notices it.
  def test_a_change_without_the_log_rebuilds_and_sends_the_whole_board
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      data = refresh(board)
      Issue.where(id: task.id).update_all(subject: 'Behind the board', lock_version: task.lock_version + 1)

      answer = nil
      assert_equal({ build: 1 }, state_work { answer = refresh(board, data['version']) })
      assert answer['rows']
      assert_equal 'Behind the board', answer['cards'][task.id.to_s]['subject']
    end
  end

  # An unlogged change that lands while the board is built, after its cards
  # were read, is not in the data: the build's checks must not have it either,
  # so the next refresh notices it.
  def test_a_change_during_a_build_is_noticed_by_the_next_refresh
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Before')
      changed = false
      after_cards_read = lambda do |*, payload|
        next if changed || !query?(payload, 'ORDER BY "issues"."id"')

        changed = true
        change_unlogged(task, 'During the build')
      end
      data = ActiveSupport::Notifications.subscribed(after_cards_read, 'sql.active_record') { refresh(board) }
      assert_equal 'Before', data['cards'][task.id.to_s]['subject']

      answer = refresh(board, data['version'])
      assert answer, 'the refresh has news'
      assert_equal 'During the build', answer['cards'][task.id.to_s]['subject']
    end
  end

  # After a logged change every open board refreshes within seconds (live
  # updates); the update's check of what the log does not record answers them,
  # so they do not queue on the server. After that each refresh checks again.
  def test_the_refreshes_after_an_update_share_its_check
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      data = refresh(board)
      task.reload.update!(subject: 'Moved meanwhile')
      answer = refresh(board, data['version'])
      change_unlogged(task, 'Behind the board')

      assert_nil refresh(board, answer['version'])
      travel(PiBoardState::CHECK_SHARED_FOR + 1.second) do
        assert_equal 'Behind the board', refresh(board, answer['version'])['cards'][task.id.to_s]['subject']
      end
    end
  end

  # A page that is opened never takes that shared check: whoever saved a
  # capacity, which the log does not record, and opens the board sees it.
  def test_an_opened_page_checks_for_itself_what_the_log_does_not_record
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      data = refresh(board)
      task.reload.update!(subject: 'Moved meanwhile')
      answer = refresh(board, data['version'])
      change_unlogged(task, 'Behind the board')
      assert_nil refresh(board, answer['version']), 'a refresh shares the check'

      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_equal 'Behind the board', board_data['cards'][task.id.to_s]['subject']
    end
  end

  # Each Redmine process keeps its own states, and the refreshes of a board
  # reach any of them. A card that changes again while a process applies its
  # change before is in that state already, under the version before the second
  # change; the next update finds the card where it is. A board that another
  # process brought to that version shows the card where it was, and the parts
  # of the update would leave it there as well.
  def test_a_card_changed_again_while_another_process_read_it_leaves_its_cell
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      data = refresh(board)
      other = {}
      in_another_process(other) { refresh(board) }
      task.reload.update!(subject: 'Renamed')
      seen = merge_answer(data, refresh(board, data['version']))

      in_another_process(other) do
        refresh_with_change(board, data['version'], '"pi_board_changes"."issue_id"') { move_to_iteration(board, task, 2) }
        seen = merge_answer(seen, refresh(board, seen['version']))
      end

      assert_equal [[], [task.id]], cards_of(seen, 'team:Alpha')
    end
  end

  # A process that was not asked for a while applies several changes at once and
  # knows the card only before and after them. A board that another process
  # answered in between shows it where this one never saw it.
  def test_a_board_between_two_changes_another_process_applied_at_once_gets_the_whole_board
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      data = refresh(board)
      other = {}
      in_another_process(other) { refresh(board) }
      move_to_iteration(board, task, 2)
      seen = merge_answer(data, refresh(board, data['version']))
      move_to_iteration(board, task, 1)

      in_another_process(other) { seen = merge_answer(seen, refresh(board, seen['version'])) }

      assert_equal [[task.id], []], cards_of(seen, 'team:Alpha')
    end
  end

  # A board can also have the first of two changes before its number says so:
  # the process that answered it read the board while the change was committed.
  # The version of the board says when its data was read, and the log when the
  # change was made, so the process that applies both at once can tell.
  def test_a_board_read_after_the_first_of_two_changes_another_process_applied_at_once_gets_the_whole_board
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      refresh(board)
      seen = nil
      in_another_process({}) do
        seen = refresh_with_change(board, nil, 'SUM(issues.lock_version)') { move_to_iteration(board, task, 2) }
      end
      assert_equal [[], [task.id]], cards_of(seen, 'team:Alpha'), 'read with the change, under the version before it'
      move_to_iteration(board, task, 1)

      seen = merge_answer(seen, refresh(board, seen['version']))

      assert_equal [[task.id], []], cards_of(seen, 'team:Alpha')
    end
  end

  # A version without the time its data was read at, as a board loaded before an
  # update of the plugin sends it, may have been read at any time.
  def test_a_board_without_the_time_it_was_read_at_counts_as_read_after_the_first_of_two_changes
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      build, number = refresh(board)['version'].split('-')
      2.times { |turn| move_to_iteration(board, task, 2 - turn) }

      assert refresh(board, "#{build}-#{number}")['rows']
    end
  end

  # A board several updates behind is checked against each of them: here the
  # two changes of the card are the second of three updates.
  def test_a_board_read_after_the_first_of_two_changes_of_an_update_in_between_gets_the_whole_board
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      other = board.task(iteration: 1, team: 'Beta')
      first = refresh(board)
      [-> { move_to_iteration(board, other, 2) },
       -> { 2.times { |turn| move_to_iteration(board, task, 2 - turn) } },
       -> { move_to_iteration(board, other, 1) }].each do |changes|
        changes.call
        assert refresh(board, first['version'])['delta'], 'an update of its own'
      end
      travel 1.second
      read_later = [*first['version'].split('-').first(2), (Time.current.to_r * 1_000_000).ceil].join('-')

      assert refresh(board, read_later)['rows']
    end
  end

  # One change of an issue needs no such care: a board that was read with it,
  # under the version before it, gets the parts, which show the card where it is.
  def test_a_board_read_with_a_single_change_before_its_version_gets_the_parts
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      refresh(board)
      seen = nil
      in_another_process({}) do
        seen = refresh_with_change(board, nil, 'SUM(issues.lock_version)') { move_to_iteration(board, task, 2) }
      end

      answer = refresh(board, seen['version'])

      assert answer['delta'], 'the parts'
      assert_equal [[], [task.id]], cards_of(merge_answer(seen, answer), 'team:Alpha')
    end
  end

  # A board keeps most of its data when it gets the parts of a change, so they
  # must not make its version older: here a process that read before the first
  # change of the card sends the parts of another card's change to a board that
  # was read after it.
  def test_the_parts_of_a_process_that_read_earlier_keep_the_time_a_board_was_read_at
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      other = board.task(iteration: 1, team: 'Beta')
      first = refresh(board)
      asked_later = {}
      in_another_process(asked_later) { refresh(board) }
      move_to_iteration(board, other, 2)
      refresh(board, first['version'])
      Issue.where(id: task.id).update_all(fixed_version_id: board.version(2).id, lock_version: task.lock_version + 1)
      made = Time.current
      travel 1.second
      seen = built_since(first, board)
      assert_equal [[], [task.id]], cards_of(seen, 'team:Alpha'), 'read with the change, under the version before it'

      seen = merge_answer(seen, refresh(board, seen['version']))
      assert_equal [[], [other.id]], cards_of(seen, 'team:Beta'), 'the parts of the other card'
      PiBoardChange.record([[board.project.id, task.id]], made)
      move_to_iteration(board, task, 1)
      in_another_process(asked_later) { seen = merge_answer(seen, refresh(board, seen['version'])) }

      assert_equal [[task.id], []], cards_of(seen, 'team:Alpha')
    end
  end

  # Changes of other issues before the board's version do no harm: the parts
  # show them as they are now.
  def test_a_board_between_the_changes_of_two_issues_gets_the_parts_from_another_process
    with_backlog_board do |board|
      feature = board.feature
      renamed, moved = Array.new(2) { board.task(parent: feature, iteration: 1, team: 'Alpha') }
      data = refresh(board)
      other = {}
      in_another_process(other) { refresh(board) }
      renamed.reload.update!(subject: 'Renamed')
      seen = merge_answer(data, refresh(board, data['version']))
      move_to_iteration(board, moved, 2)

      in_another_process(other) do
        answer = refresh(board, seen['version'])
        assert answer['delta'], 'the PI-Feature, saved with each of its tasks, does not count'
        seen = merge_answer(seen, answer)
      end

      assert_equal [[renamed.id], [moved.id]], cards_of(seen, 'team:Alpha')
      assert_equal 'Renamed', seen['cards'][renamed.id.to_s]['subject']
    end
  end

  # The same while a process builds the board: its checks are taken before the
  # data, so the build is named like the one of a process that read before the change.
  def test_a_card_changed_while_another_process_built_the_board_leaves_its_cell
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      seen = refresh(board)
      other = {}

      in_another_process(other) do
        built = refresh_with_change(board, nil, 'SUM(issues.lock_version)') { move_to_iteration(board, task, 2) }
        assert_equal seen['version'].split('-').first(2), built['version'].split('-').first(2), 'both processes name their build alike'
        seen = merge_answer(seen, refresh(board, seen['version']))
      end

      assert_equal [[], [task.id]], cards_of(seen, 'team:Alpha')
    end
  end

  # A change is logged after its commit. A process that reads the board in
  # between has the change in its state before the log has it, under the version
  # before. When the entry arrives, the update finds a card where it is, and a
  # card that left the board not at all. A board that another process answered
  # before the change still shows them where they were: it gets the whole board.
  def test_a_change_another_process_read_before_it_was_logged_reaches_a_board_behind
    with_backlog_board do |board|
      moved, closed = Array.new(2) { board.task(iteration: 1, team: 'Alpha') }
      seen = refresh(board)
      made = Time.current
      base = PiBoardChange.latest + 100

      in_another_process({}) do
        built = refresh_with_change(board, nil, 'SUM(issues.lock_version)') do
          Issue.where(id: moved.id).update_all(fixed_version_id: board.version(2).id, lock_version: moved.lock_version + 1)
          Issue.where(id: closed.id).update_all(fixed_version_id: nil, status_id: 5, lock_version: closed.lock_version + 1)
        end
        assert_equal seen['version'].split('-').first(2), built['version'].split('-').first(2), 'both processes name their build alike'
        [moved, closed].each_with_index { |task, index| log_change(board, task, base + index, made) }
        seen = merge_answer(seen, refresh(board, seen['version']))
      end

      assert_equal [[], [moved.id]], cards_of(seen, 'team:Alpha')
      assert_not seen['cards'].key?(closed.id.to_s)
    end
  end

  # Redmine saves a PI-Feature with each of its tasks, and it is logged after
  # the task. It is nowhere a card: its entry never sends the whole board, also
  # when a board asked between the two entries.
  def test_a_feature_logged_after_the_board_was_read_sends_the_parts
    with_backlog_board do |board|
      feature = board.feature
      task = board.task(parent: feature, iteration: 1, team: 'Alpha')
      seen = refresh(board)
      base = PiBoardChange.latest + 100
      Issue.where(id: task.id).update_all(fixed_version_id: board.version(2).id, lock_version: task.lock_version + 1)
      made = Time.current
      travel 1.second
      log_change(board, task, base, made)
      refresh(board)
      log_change(board, feature, base + 1, made)

      answer = refresh(board, seen['version'])

      assert_nil answer['rows'], 'the parts, not the whole board'
      assert_equal [[], [task.id]], cards_of(merge_answer(seen, answer), 'team:Alpha')
    end
  end

  # The log says when a change was made, not when it was committed or logged: a
  # state that was read before that time cannot have the change. The same for a
  # change that only touches the issue, and for its deletion.
  def test_a_change_is_logged_with_the_time_it_was_made
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      changes = { save: ->(issue) { issue.update!(subject: 'Renamed') }, touch: :touch.to_proc, destroy: :destroy.to_proc }

      changes.each_with_index do |(name, change), turn|
        made = (3 - turn).minutes.ago.change(usec: 0)
        Issue.transaction { travel_to(made) { change.call(Issue.find(task.id)) } }

        assert_equal made, PiBoardChange.where(issue_id: task.id).order(:id).last.created_at, name
      end
    end
  end

  # After every update the logged changes must explain every card that changed:
  # a change logged late (its entry committed after a later one's) or not at all
  # next to a logged one rebuilds the board.
  def test_a_change_the_log_does_not_explain_rebuilds_the_board
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      other = board.task(iteration: 1, team: 'Alpha')
      data = refresh(board)
      base = PiBoardChange.latest + 100
      change_unlogged(other, 'Logged')
      log_change(board, other, base + 2)
      answer = nil
      assert_equal({ update: 1 }, state_work { answer = refresh(board, data['version']) })

      change_unlogged(task, 'Logged late')
      log_change(board, task, base + 1)
      change_unlogged(other, 'Logged again')
      log_change(board, other, base + 3)
      assert_equal({ build: 1 }, state_work { answer = refresh(board, answer['version']) })
      assert_equal 'Logged late', answer['cards'][task.id.to_s]['subject']
      assert_equal 'Logged again', answer['cards'][other.id.to_s]['subject']
    end
  end

  # An update also reads cards without a logged change: the dependency partners
  # of the changed cards and the other cards of their lanes and cells. One that
  # changes while the update runs is logged afterwards. Merged as the update read
  # it, it would be in the state before its change is applied, and its old cell
  # would keep it: the board is rebuilt instead. As in a request, Rails' query
  # cache is on, and the change of another request leaves it as it is.
  def test_a_card_that_changes_while_an_update_reads_it_rebuilds_the_board
    with_backlog_board do |board|
      changed = board.task(iteration: 1, team: 'Alpha')
      partner = board.task(iteration: 1, team: 'Beta')
      IssueRelation.create!(issue_from: changed, issue_to: partner, relation_type: 'precedes')
      seen = refresh(board)
      Issue.find(changed.id).update!(subject: 'Renamed')

      work = state_work do
        ActiveRecord::Base.cache do
          answer = refresh_with_change(board, seen['version'], '"issues"."lock_version", "issues"."updated_on"') do
            ActiveRecord::Base.uncached(dirties: false) { move_to_iteration(board, partner, 2) }
          end
          seen = merge_answer(seen, answer)
        end
      end

      assert_equal({ update: 1, build: 1 }, work, 'the update gives up')
      assert_equal [[], [partner.id]], cards_of(seen, 'team:Beta')
      assert_nil refresh(board, seen['version']), 'built with the change of the partner'
    end
  end

  # The same after the update has read the values of the card's fields: the build
  # that follows reads the card anew, not what the update read before.
  def test_a_card_that_changes_after_an_update_read_it_is_shown_where_it_is
    with_backlog_board do |board|
      changed = board.task(iteration: 1, team: 'Alpha')
      partner = board.task(iteration: 1, team: 'Alpha')
      board.task(iteration: 1, team: 'Alpha') # so the update reads the values of several cards at once
      IssueRelation.create!(issue_from: changed, issue_to: partner, relation_type: 'precedes')
      seen = refresh(board)
      Issue.find(changed.id).update!(subject: 'Renamed')

      work = state_work do
        ActiveRecord::Base.cache do
          answer = refresh_with_change(board, seen['version'], '"custom_values"."customized_id" IN (') do
            ActiveRecord::Base.uncached(dirties: false) { change_team(board, partner, 'Beta') }
          end
          seen = merge_answer(seen, answer)
        end
      end

      assert_equal({ update: 1, build: 1 }, work, 'the update gives up')
      assert_equal [[partner.id], []], cards_of(seen, 'team:Beta')
      answer = refresh(board, seen['version'])
      seen = merge_answer(seen, answer) if answer
      assert_equal [[partner.id], []], cards_of(seen, 'team:Beta'), 'and it stays there'
    end
  end

  # Before a PI starts its backlog lists the open tasks of the PI before:
  # a change rebuilds the board, an unchanged board is kept.
  def test_before_the_pi_starts_an_unchanged_board_is_kept_and_a_change_rebuilds_it
    with_backlog_board do |board|
      Version.create!(project: board.project, name: '2026-PI5-I1', status: 'open', effective_date: Date.new(2026, 12, 11))
      task = board.task(iteration: 2, team: 'Alpha')
      travel_to(Time.zone.local(2026, 11, 20)) do
        refresh = -> { get :grid, params: { project_id: board.project.id, pi: '2026-PI5', version: @version } }
        assert_equal({ build: 1 }, state_work { refresh.call })
        @version = JSON.parse(response.body)['version']
        assert_equal({}, state_work { refresh.call })
        assert_response :no_content

        task.reload.update!(subject: 'Spills over')
        assert_equal({ build: 1 }, state_work { refresh.call })
        assert_equal 'Spills over', JSON.parse(response.body)['cards'][task.id.to_s]['subject']
      end
    end
  end

  def test_a_version_ahead_of_the_board_gets_the_whole_board
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      build, number = refresh(board)['version'].split('-')

      assert refresh(board, "#{build}-#{number.to_i + 1}")['rows']
    end
  end

  def test_a_board_of_another_build_gets_the_whole_board
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      refresh(board)

      assert refresh(board, 'other-1')['rows']
      assert refresh(board, 'nonsense')['rows']
    end
  end

  # Redmine shows a private issue only to its author and assignee (and to roles
  # that see all issues), and two users with the same role see the same cards
  # then, so the stamp cannot tell them apart: a private issue that is only the
  # predecessor of a card must still not reach the other user.
  def test_a_private_predecessor_never_reaches_another_user_with_the_same_role
    with_backlog_board do |board|
      owner, other = private_card_users(board)
      card = private_predecessor_card(board, owner)

      @request.session[:user_id] = owner.id
      assert_equal 1, refresh(board).dig('cards', card.id.to_s, 'dependencies', 'predecessors')

      @request.session[:user_id] = other.id
      assert_equal 0, refresh(board).dig('cards', card.id.to_s, 'dependencies', 'predecessors').to_i
    end
  end

  # A dependency partner may be in a project outside the board, where the role
  # sees only the user's own issues: the other user must not get it.
  def test_a_predecessor_in_another_project_never_reaches_another_user_with_the_same_roles
    with_backlog_board do |board|
      owner, other = same_role_users(board)
      elsewhere = project_where_users_see_their_own_issues(owner, other)
      card = board.task(iteration: 1, team: 'Alpha')
      predecessor = Issue.generate!(project: elsewhere, tracker: Tracker.find(1), author: owner)
      with_settings(cross_project_issue_relations: '1') do
        IssueRelation.create!(issue_from: predecessor, issue_to: card, relation_type: 'precedes')
      end

      @request.session[:user_id] = owner.id
      assert_equal 1, refresh(board).dig('cards', card.id.to_s, 'dependencies', 'predecessors')

      @request.session[:user_id] = other.id
      assert_equal 0, refresh(board).dig('cards', card.id.to_s, 'dependencies', 'predecessors')
    end
  end

  # With "Edit own issues" only the author may change an absence: two users
  # with the same roles get different edit controls on it.
  def test_the_edit_control_of_an_own_absence_never_reaches_another_user_with_the_same_role
    with_backlog_board do |board|
      role = Role.generate!(permissions: [:view_issues, :view_program_board, :edit_program_board, :edit_own_issues])
      owner, other = Array.new(2) { User.generate!.tap { |user| User.add_to_project(user, board.project, role) } }
      with_settings(plugin_redmine_pi_board: absence_settings(board, board.project)) do
        absence = people_with_absence(board, owner, other, project: board.project)

        @request.session[:user_id] = owner.id
        assert absence_bar(refresh(board, nil, lanes: 'people'), absence)['edit']

        @request.session[:user_id] = other.id
        assert_nil absence_bar(refresh(board, nil, lanes: 'people'), absence)['edit']
      end
    end
  end

  # Absences may be kept in a project outside the board where each user sees
  # only their own: also right after an update, which shares its check with
  # the refreshes that follow it, the other user never gets them.
  def test_an_absence_in_another_project_never_reaches_another_user_with_the_same_roles
    with_backlog_board do |board|
      owner, other = same_role_users(board)
      elsewhere = project_where_users_see_their_own_issues(owner, other)
      with_settings(plugin_redmine_pi_board: absence_settings(board, elsewhere)) do
        absence = people_with_absence(board, owner, other, project: elsewhere)
        task = board.task(iteration: 1, team: 'Alpha')
        @request.session[:user_id] = owner.id
        data = refresh(board, nil, lanes: 'people')
        assert absence_bar(data, absence)
        task.reload.update!(subject: 'Changed meanwhile')
        refresh(board, data['version'], lanes: 'people')

        @request.session[:user_id] = other.id
        assert_nil absence_bar(refresh(board, nil, lanes: 'people'), absence)
      end
    end
  end

  # What users see elsewhere in Redmine does not matter to a board that shows
  # nothing of there: users with the same roles still share one state.
  def test_users_with_the_same_roles_share_a_state_despite_an_unrelated_project
    with_backlog_board do |board|
      owner, other = same_role_users(board)
      elsewhere = project_where_users_see_their_own_issues(owner, other)
      Issue.generate!(project: elsewhere, is_private: true)
      board.task(iteration: 1, team: 'Alpha')

      @request.session[:user_id] = owner.id
      assert_equal({ build: 1 }, state_work { refresh(board) })
      @request.session[:user_id] = other.id
      assert_equal({}, state_work { refresh(board) })
    end
  end

  # Without absences on the board, "Edit own issues" changes nothing the board shows.
  def test_users_who_edit_their_own_issues_share_a_state_without_absences
    with_backlog_board do |board|
      role = Role.generate!(permissions: [:view_issues, :view_program_board, :edit_program_board, :edit_own_issues])
      owner, other = Array.new(2) { User.generate!.tap { |user| User.add_to_project(user, board.project, role) } }
      board.task(iteration: 1, team: 'Alpha')

      @request.session[:user_id] = owner.id
      assert_equal({ build: 1 }, state_work { refresh(board) })
      @request.session[:user_id] = other.id
      assert_equal({}, state_work { refresh(board) })
    end
  end

  def test_users_with_other_permissions_never_get_each_others_state
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      refresh(board)
      assert card_url('move', task)

      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id
      data = refresh(board)

      assert_nil data['urls']['move']
      assert_not data['editable']
      assert_equal [task.id], data['rows'].flat_map { |row| row['cells'] || [] }.flat_map { |cell| cell['cards'] }
    end
  end

  # A role that loses "Edit program board" sees no drag and drop at the next
  # refresh, although no card changed (the endpoints refuse it either way).
  def test_a_changed_role_gets_fresh_data
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      role = Role.generate!(permissions: [:view_issues, :view_program_board, :edit_program_board])
      user = User.generate!
      User.add_to_project(user, board.project, role)
      @request.session[:user_id] = user.id
      refresh(board)
      assert card_url('move', task)

      role.remove_permission!(:edit_program_board)
      refresh(board)

      assert_nil card_url('move', task)
    end
  end

  # Redmine allows no changes in a closed project: the board loses its edit
  # controls at the next refresh, although no card changed.
  def test_a_closed_board_project_gets_fresh_data
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board, :edit_program_board).id
      refresh(board)
      assert card_url('move', task)

      board.project.close
      refresh(board)

      assert_nil card_url('move', task)
    end
  end

  # After a change the job brings the state of the open views up to date,
  # so the board's refresh only reads it.
  def test_the_refresh_finds_the_state_the_pre_render_updated
    adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test # Redmine's tests run jobs inline, without a background
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      data = refresh(board)                              # the board was open
      task.reload.update!(subject: 'Changed meanwhile')  # schedules the pre-render

      PiBoardPrerenderJob.perform_now(board.project.id)

      answer = nil
      assert_equal({}, state_work { answer = refresh(board, data['version']) })
      assert_equal 'Changed meanwhile', answer['delta']['cards'][task.id.to_s]['subject']
    end
  ensure
    ActiveJob::Base.queue_adapter = adapter
  end

  # A user without a language of their own sees the board in the browser's;
  # the pre-render renders it in that language too, so the refresh finds it ready.
  def test_the_pre_render_renders_in_the_language_the_board_was_shown_in
    adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test # Redmine's tests run jobs inline, without a background
    with_backlog_board do |board|
      user = board.user_with(:view_issues, :view_program_board)
      user.update!(language: '')
      @request.session[:user_id] = user.id
      @request.env['HTTP_ACCEPT_LANGUAGE'] = 'de'
      task = board.task(iteration: 1, team: 'Alpha')
      data = refresh(board)
      task.reload.update!(subject: 'Changed meanwhile')

      PiBoardPrerenderJob.perform_now(board.project.id)

      assert_equal({}, state_work { refresh(board, data['version']) })
    end
  ensure
    ActiveJob::Base.queue_adapter = adapter
  end

  def test_a_changed_estimate_sends_its_card_its_cell_with_the_load_and_its_pi_feature
    with_backlog_board do |board|
      feature = board.feature(subject: 'Checkout')
      task = board.task(parent: feature, iteration: 1, team: 'Alpha', estimate: 8)
      other = board.task(iteration: 2, team: 'Beta', estimate: 8)
      data = refresh(board)
      task.reload.update!(estimated_hours: 16)

      delta = refresh(board, data['version'])['delta']
      assert_includes delta['cards'].keys, task.id.to_s
      assert_not_includes delta['cards'].keys, other.id.to_s
      cells = delta['cells'].to_h { |key, col, cell| [[key, col], cell] }
      assert_equal '2 d', cells[['team:Alpha', 0]]['load']['text']
      assert_not_includes cells.keys, ['team:Beta', 1]
      assert_select Nokogiri::HTML5.fragment(delta['panels']['features']),
                    ".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__stats", text: /2 d/
    end
  end

  # A state keeps the steps of its last updates (PiBoardStateMerge::HISTORY); a board that
  # shows a version from before them gets the whole board.
  def test_a_board_further_behind_than_the_kept_steps_gets_the_whole_board
    data = { version: 'b-20', rows: [], cards: {} }
    state = { build: 'b', since: 10, version: 20, data: data,
              history: [{ version: 15, logged: {}, cards: [], cells: [], loads: [], parts: [] }] }

    assert_equal data, PiBoardState.answer(state, 'b-9')
    assert PiBoardState.answer(state, 'b-10')[:delta]
    assert_nil PiBoardState.answer(state, 'b-20')
  end

  def test_the_board_is_built_anew_after_a_few_minutes_without_a_change
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      version = refresh(board)['version']

      assert_equal({}, state_work { refresh(board, version) })
      travel(PiBoardState::REBUILD_AFTER + 1.second) do
        assert_equal({ build: 1 }, state_work { refresh(board, version) })
      end
    end
  end

  # The change log says which issue changed; what reaches a board is built with its user's permissions.
  def test_a_change_to_an_issue_the_user_may_not_see_sends_nothing_of_it
    with_backlog_board do |board|
      secret = board.task(iteration: 1, team: 'Alpha', subject: 'Secret')
      secret.update!(is_private: true)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id
      data = refresh(board)
      assert_nil data['cards'][secret.id.to_s]

      secret.reload.update!(subject: 'Still secret')
      refresh(board, data['version'])

      assert_no_match(/secret/i, response.body)
      assert_not_includes response.body, %("#{secret.id}")
    end
  end

  private

  # Two users with the same role on the board, which sees all issues there.
  def same_role_users(board)
    role = Role.generate!(permissions: [:view_issues, :view_program_board], issues_visibility: 'all')
    Array.new(2) { User.generate!.tap { |user| User.add_to_project(user, board.project, role) } }
  end

  # A project outside the board where the users see only their own issues.
  def project_where_users_see_their_own_issues(*users)
    project = Project.generate!
    project.trackers << Tracker.find(3) unless project.trackers.include?(Tracker.find(3))
    role = Role.generate!(permissions: [:view_issues], issues_visibility: 'own')
    users.each { |user| User.add_to_project(user, project, role) }
    project
  end

  def absence_settings(board, project)
    board.project.trackers << Tracker.find(3) unless board.project.trackers.include?(Tracker.find(3))
    settings = board.settings.merge('absence_project_id' => project.id.to_s)
    settings.merge('tracker_roles' => settings['tracker_roles'].merge('3' => 'absence'))
  end

  # The people view with both users in team Alpha, and an absence of the owner
  # in the first iteration, made by the owner.
  def people_with_absence(board, owner, other, project:)
    alpha = board.context.teams.first
    stub_person_lanes(members: { alpha => [owner, other] }, team_of: { owner => alpha, other => alpha })
    Issue.generate!(project: project, tracker: Tracker.find(3), author: owner, assigned_to: owner,
                    start_date: '2026-11-04', due_date: '2026-11-05')
  end

  def absence_bar(data, absence)
    data['rows'].flat_map { |row| row['cells'] || [] }.flat_map { |cell| cell['absences'] }.find { |bar| bar['id'] == absence.id }
  end

  # A move another request makes: with a record of its own, so no query cache is cleared for it.
  def move_to_iteration(board, task, number)
    Issue.find(task.id).update!(fixed_version: board.version(number))
  end

  # A change of the team another request makes, with a record of its own for the same reason.
  def change_team(board, task, team)
    Issue.find(task.id).update!(custom_field_values: { board.team_field.id.to_s => team })
  end

  # The cards in the cells of a row of the data.
  def cards_of(data, key)
    data['rows'].find { |row| row['key'] == key }['cells'].pluck('cards')
  end

  # What a third process answers that began to build the board when this answer
  # was current and reads its data only now: a build is named and numbered by
  # what it found before it read the data.
  def built_since(answer, board)
    built = in_another_process({}) { refresh(board) }
    read_at = built['version'].split('-').last
    built.merge('version' => [*answer['version'].split('-').first(2), read_at].join('-'))
  end

  def change_unlogged(issue, subject)
    Issue.where(id: issue.id).update_all(subject: subject, lock_version: issue.reload.lock_version + 1)
  end

  def log_change(board, issue, id, made_at = Time.current)
    PiBoardChange.insert_all([{ id: id, project_id: board.project.id, issue_id: issue.id, created_at: made_at }])
  end

  # Two users with the same role, which sees all public issues and the private
  # ones of the user (Redmine's default visibility).
  # The role has a workflow for the task tracker, as in a real configuration: Redmine assigns issues to any
  # assignable role, plugins such as Additionals only to roles with a workflow for the tracker.
  def private_card_users(board)
    role = Role.generate!(permissions: [:view_issues, :view_program_board], issues_visibility: 'default')
    WorkflowRule.copy(Tracker.find(1), Role.find(1), Tracker.find(1), role)
    Array.new(2) { User.generate!.tap { |user| User.add_to_project(user, board.project, role) } }
  end

  # A card whose only predecessor is a closed private task of the assignee,
  # which is no card itself.
  def private_predecessor_card(board, assignee)
    card = board.task(iteration: 1, team: 'Alpha')
    predecessor = board.task(closed: true, assignee: assignee).tap { |task| task.update_column(:is_private, true) }
    IssueRelation.create!(issue_from: predecessor, issue_to: card, relation_type: 'precedes')
    card
  end
end
