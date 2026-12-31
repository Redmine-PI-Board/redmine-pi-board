# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_lane_stubs'
require_relative '../support/pi_board_state_support'

# The board's state is read once and then updated by changes; a board gets nothing or the parts that
# differ from those it shows, whichever process answers, and never someone else's.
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

      seen = nil
      assert_equal({ build: 1 }, state_work { seen = refresh(board) })
      assert_equal({}, state_work { assert_nil refresh(board, seen) })
      assert_response :no_content
    end
  end

  def test_a_change_is_sent_as_the_changed_parts
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      other = board.task(iteration: 1, team: 'Alpha')
      seen = refresh(board)
      task.reload.update!(subject: 'Changed meanwhile')

      answer = nil
      assert_equal({ update: 1 }, state_work { answer = refresh(board, seen) })
      assert_equal 'Changed meanwhile', answer['parts']["card-#{task.id}"]['subject']
      assert_not_includes answer['parts'].keys, "card-#{other.id}"
      assert_not_includes answer['parts'].keys, 'frame'
      assert_nil refresh(board, merge_answer(seen, answer))
    end
  end

  def test_a_moved_card_leaves_its_cell_for_the_other
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      seen = refresh(board)
      task.reload.update!(fixed_version: board.version(2))

      assert_equal [[], [task.id]], cards_of(merge_answer(seen, refresh(board, seen)), 'team:Alpha')
    end
  end

  def test_a_card_that_leaves_the_board_is_named_as_gone
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      seen = refresh(board)
      task.reload.destroy

      answer = refresh(board, seen)
      assert_includes answer['stamps'].keys, "card-#{task.id}"
      assert_nil answer['stamps']["card-#{task.id}"]
      assert_equal [[], []], cards_of(merge_answer(seen, answer), 'team:Alpha')
    end
  end

  def test_a_dependency_reaches_both_cards
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 2, team: 'Alpha')
      seen = refresh(board)
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')

      parts = refresh(board, seen)['parts']
      assert_equal 1, parts["card-#{first.id}"]['dependencies']['successors']
      assert_equal 1, parts["card-#{second.id}"]['dependencies']['predecessors']
      assert_equal [[first.id, second.id, 'blue']], parts['dependency_pairs']
    end
  end

  def test_the_panels_come_along_when_they_change
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', estimate: 8)
      seen = refresh(board)
      task.reload.update!(estimated_hours: nil)

      assert_includes refresh(board, seen)['parts']["card-#{task.id}"]['findings'], ['no_estimate']
    end
  end

  # A change that puts a team and a person over their capacity brings both findings along.
  def test_an_update_brings_the_findings_of_the_team_and_the_person
    with_backlog_board do |board|
      anna = board.member
      PiBoardContext.any_instance.stubs(:people).returns([anna])
      task = board.task(iteration: 1, team: 'Alpha', assignee: anna, estimate: 8)
      seen = refresh(board)
      over = PiBoardLoads::Load.new(days: 3, capacity: 2, unestimated: 0)
      PiBoardLoads.any_instance.stubs(:of_team).returns(over)
      PiBoardLoads.any_instance.stubs(:of_person).returns(over)
      task.reload.update!(estimated_hours: 24)

      answer = nil
      assert_equal({ update: 1 }, state_work { answer = refresh(board, seen) })
      assert_empty %w[team_over person_over] - answer['parts']['plan_check'].pluck('kind')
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
        seen = refresh(board)
        task.reload.update!(estimated_hours: nil)

        assert_equal({ update: 1 }, state_work { seen = merge_answer(seen, refresh(board, seen)) })
        listed = findings(assemble_board(seen['parts']))
        assert_includes listed['no_estimate'].map(&:first), task.id
        assert_equal ["Absence of #{anna.name} without start or due date, so it counts nowhere."], listed['undated_absence'].map(&:last)
      end
    end
  end

  # A change of a dependency partner in another project is logged only for
  # the boards of that project; the board's checks still notice it.
  def test_a_change_of_a_partner_in_another_project_reaches_the_board
    with_backlog_board do |board|
      board.version(2).update!(sharing: 'system')
      card = board.task(iteration: 1, team: 'Alpha')
      partner = Issue.generate!(project: Project.generate!, tracker: Tracker.find(1), fixed_version: board.version(2))
      with_settings(cross_project_issue_relations: '1') do
        IssueRelation.create!(issue_from: partner, issue_to: card, relation_type: 'precedes')
      end
      seen = refresh(board)
      assert_not_empty seen['parts']["card-#{card.id}"]['warnings']

      partner.reload.update!(fixed_version: nil)

      travel(PiBoardState::CHECK_AFTER + 1.second) do
        assert_empty refresh(board, seen)['parts']["card-#{card.id}"]['warnings']
      end
    end
  end

  # Redmine also changes issues without callbacks; the board's checks notice it.
  def test_a_change_without_the_log_updates_the_board
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      seen = refresh(board)
      change_unlogged(task, 'Behind the board')

      travel(PiBoardState::CHECK_AFTER + 1.second) do
        answer = nil
        assert_equal({ update: 1 }, state_work { answer = refresh(board, seen) })
        assert_equal 'Behind the board', answer['parts']["card-#{task.id}"]['subject']
      end
    end
  end

  # An unlogged change that lands while the board is built, after its cards
  # were read, is not in the data: the build's checks must not have it either,
  # so the next refresh notices it.
  def test_a_change_during_a_build_is_noticed_by_the_next_refresh
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Before')
      seen = refresh_with_change(board, nil, 'last_journal_number') { change_unlogged(task, 'During the build') }
      assert_equal 'Before', seen['parts']["card-#{task.id}"]['subject']

      travel(PiBoardState::CHECK_AFTER + 1.second) do
        assert_equal 'During the build', refresh(board, seen)['parts']["card-#{task.id}"]['subject']
      end
    end
  end

  # After a change every open board refreshes within seconds (live updates); one check of what the
  # log does not record answers them, so they do not queue on the server. After that a refresh checks again.
  def test_the_refreshes_after_an_update_share_its_check
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      seen = refresh(board)
      task.reload.update!(subject: 'Moved meanwhile')
      seen = merge_answer(seen, refresh(board, seen))
      change_unlogged(task, 'Behind the board')

      assert_nil refresh(board, seen)
      travel(PiBoardState::CHECK_AFTER + 1.second) do
        assert_equal 'Behind the board', refresh(board, seen)['parts']["card-#{task.id}"]['subject']
      end
    end
  end

  # A page that is opened never takes that shared check: whoever saved a
  # capacity, which the log does not record, and opens the board sees it.
  def test_an_opened_page_checks_for_itself_what_the_log_does_not_record
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      seen = refresh(board)
      change_unlogged(task, 'Behind the board')
      assert_nil refresh(board, seen), 'a refresh shares the check'

      travel(1.second) { get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI } }

      assert_equal 'Behind the board', board_data['cards'][task.id.to_s]['subject']
    end
  end

  # They change what the board says about everybody else's work, and the log does not record them.
  def test_an_open_board_follows_the_first_capacity_of_a_pi_and_the_removal_of_the_last
    with_backlog_board do |board|
      alpha, = board.context.teams
      anna, ben = people = [board.member, board.member]
      stub_person_lanes(members: { alpha => people }, team_of: people.index_with(alpha))
      PiBoardContext.any_instance.stubs(:people).returns(people)
      [1, 2].each { |number| board.task(iteration: number, team: 'Alpha', assignee: anna, estimate: 8) }
      view = { lanes: 'people' }
      seen = refresh(board, nil, view)
      # Of Anna's two iterations: the loads in her lane and the findings.
      marked = lambda do
        lanes = seen['parts'].select { |name, _| name.start_with?('row-') }
        [lanes.to_json.scan('1 / ? d').size, seen['parts']['plan_check'].pluck('kind').count('no_capacity')]
      end
      assert_equal [0, 0], marked.call

      { -> { PiBoardCapacity.create!(user: ben, version: board.version(1), days: 5) } => [2, 2],
        -> { PiBoardCapacity.find_by!(user: ben).destroy } => [0, 0] }.each do |change, expected|
        change.call
        travel(PiBoardState::CHECK_AFTER + 1.second)
        seen = merge_answer(seen, refresh(board, seen, view))
        assert_equal expected, marked.call
        PiBoardStateStore.clear
        assert_nil refresh(board, seen, view), 'it shows what a board opened now does'
      end
    end
  end

  # Each Redmine process keeps its own states, and the refreshes of a board reach any of them: one that was
  # not asked for a while, or that read a change before it was logged. A board tells what it shows, so it always
  # gets what is missing.
  def test_a_board_shows_the_plan_as_it_is_whichever_process_answers
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      other = board.task(iteration: 1, team: 'Beta')
      processes = Array.new(3) { {} }
      seen = nil
      [-> {}, -> { move_to_iteration(board, task, 2) }, -> { move_to_iteration(board, task, 1) },
       -> { move_to_iteration(board, other, 2) }, -> { move_to_iteration(board, task, 2) }].each_with_index do |change, turn|
        change.call
        in_another_process(processes[turn % 3]) { seen = merge_answer(seen, refresh(board, seen)) }
        now = [Issue.find(task.id), Issue.find(other.id)].map { |issue| board.version(2) == issue.fixed_version ? [[], [issue.id]] : [[issue.id], []] }
        assert_equal now, [cards_of(seen, 'team:Alpha'), cards_of(seen, 'team:Beta')], "after turn #{turn}"
      end
    end
  end

  # An update reads the log first and then the changed cards. What changes meanwhile is further on in the log, so
  # the next refresh brings it. As in a request, Rails' query cache is on, and the change of another request
  # leaves it as it is.
  def test_a_change_during_an_update_comes_with_the_next_refresh
    with_backlog_board do |board|
      changed = board.task(iteration: 1, team: 'Alpha')
      partner = board.task(iteration: 1, team: 'Beta')
      IssueRelation.create!(issue_from: changed, issue_to: partner, relation_type: 'precedes')
      seen = refresh(board)
      Issue.find(changed.id).update!(subject: 'Renamed')

      ActiveRecord::Base.cache do
        answer = refresh_with_change(board, seen, 'last_journal_number') do
          ActiveRecord::Base.uncached(dirties: false) { move_to_iteration(board, partner, 2) }
        end
        seen = merge_answer(seen, answer)
      end
      assert_equal [[partner.id], []], cards_of(seen, 'team:Beta')

      seen = merge_answer(seen, refresh(board, seen))
      assert_equal [[], [partner.id]], cards_of(seen, 'team:Beta')
    end
  end

  # The card that is read may itself change again before the values of its fields are read.
  def test_an_update_shows_a_card_where_it_is_when_it_changed_after_it_was_read
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      seen = refresh(board)
      Issue.find(task.id).update!(subject: 'Renamed')

      ActiveRecord::Base.cache do
        answer = refresh_with_change(board, seen, 'last_journal_number') do
          ActiveRecord::Base.uncached(dirties: false) { change_team(task, board, 'Beta') }
        end
      end
      seen = merge_answer(seen, refresh(board, seen))

      assert_equal [[task.id], []], cards_of(seen, 'team:Beta')
      assert_equal [[], []], cards_of(seen, 'team:Alpha')
    end
  end

  # Before a PI starts its backlog lists the open tasks of the PI before; their changes are updates like any other.
  def test_before_the_pi_starts_a_change_of_a_task_that_will_spill_over_updates_the_board
    with_backlog_board do |board|
      Version.create!(project: board.project, name: '2026-PI5-I1', status: 'open', effective_date: Date.new(2026, 12, 11))
      task = board.task(iteration: 2, team: 'Alpha')
      travel_to(Time.zone.local(2026, 11, 20)) do
        seen = refresh(board, nil, pi: '2026-PI5')
        task.reload.update!(subject: 'Spills over')

        answer = nil
        assert_equal({ update: 1 }, state_work { answer = refresh(board, seen, pi: '2026-PI5') })
        assert_equal 'Spills over', answer['parts']["card-#{task.id}"]['subject']
      end
    end
  end

  # Redmine saves the PI-Feature of a task that is added; that updates the board as well.
  def test_a_task_added_to_a_feature_updates_the_board
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, iteration: 1, team: 'Alpha')
      seen = refresh(board)
      added = board.task(parent: feature, iteration: 2, team: 'Alpha')

      answer = nil
      assert_equal({ update: 1 }, state_work { answer = refresh(board, seen) })
      assert_equal added.id, answer['parts']["card-#{added.id}"]['id']
    end
  end

  # A PI-Feature without tasks is a finding. Its first task ends it, also a task the board does not show.
  def test_the_first_task_of_a_feature_ends_the_finding_that_it_has_none
    with_backlog_board do |board|
      feature = board.feature
      seen = refresh(board)
      assert_equal [feature.id], features_without_tasks(seen)
      task = board.task(parent: feature, closed: true)

      assert_equal({ update: 1 }, state_work { seen = merge_answer(seen, refresh(board, seen)) })
      assert_empty features_without_tasks(seen)

      task.update!(parent_issue_id: nil)
      seen = merge_answer(seen, refresh(board, seen))
      assert_equal [feature.id], features_without_tasks(seen)
    end
  end

  # A board whose stamps cannot be read, as after an update of the plugin, gets everything.
  def test_a_board_that_does_not_say_what_it_shows_gets_everything
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      all = refresh(board)

      ['', 'nonsense', '[1]'].each do |body|
        post :grid, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }, body: body
        assert_equal all['stamps'], JSON.parse(response.body)['stamps'], body
      end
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
      assert_equal 1, shown_board(board).dig('cards', card.id.to_s, 'dependencies', 'predecessors')

      @request.session[:user_id] = other.id
      assert_equal 0, shown_board(board).dig('cards', card.id.to_s, 'dependencies', 'predecessors').to_i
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
      assert_equal 1, shown_board(board).dig('cards', card.id.to_s, 'dependencies', 'predecessors')

      @request.session[:user_id] = other.id
      assert_equal 0, shown_board(board).dig('cards', card.id.to_s, 'dependencies', 'predecessors')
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
        assert absence_bar(shown_board(board, lanes: 'people'), absence)['edit']

        @request.session[:user_id] = other.id
        assert_nil absence_bar(shown_board(board, lanes: 'people'), absence)['edit']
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
        assert absence_bar(shown_board(board, lanes: 'people'), absence)
        task.reload.update!(subject: 'Changed meanwhile')
        refresh(board, nil, lanes: 'people')

        @request.session[:user_id] = other.id
        assert_nil absence_bar(shown_board(board, lanes: 'people'), absence)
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

  # A filter hides something of a board that everybody shares.
  def test_a_filter_needs_no_state_of_its_own
    with_backlog_board do |board|
      open, closed = [false, true].map { |done| board.task(iteration: 1, team: 'Alpha', closed: done) }
      refresh(board)

      assert_equal({}, state_work { assert_equal [open.id], cards_shown(board, hide_closed: '1') })
      assert_equal({}, state_work { assert_empty cards_shown(board, teams: ['Beta']) })
      assert_equal [open.id, closed.id].sort, cards_shown(board).sort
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

  # In a grown Redmine nearly everyone is a member of other projects too. They do not matter to the board.
  def test_users_who_are_members_of_other_projects_share_a_state
    with_backlog_board do |board|
      users = same_role_users(board)
      users.each { |user| User.add_to_project(user, Project.generate!, Role.generate!(permissions: [:view_issues])) }
      board.task(iteration: 1, team: 'Alpha')

      assert_equal({ build: 1 }, state_work { users.each { |user| refresh_as(user, board) } })
    end
  end

  # A private issue that neither of them sees does not matter to them; whoever sees it has a board of their own.
  def test_users_share_a_state_as_long_as_they_see_the_same_private_issues
    with_backlog_board do |board|
      owner, *others = private_card_users(board, 3)
      secret = board.task(iteration: 1, team: 'Alpha', assignee: owner, subject: 'Secret').tap { |task| task.update_column(:is_private, true) }

      assert_equal({ build: 1 }, state_work { others.each { |user| assert_nil refresh_as(user, board)['parts']["card-#{secret.id}"] } })
      assert_equal({ build: 1 }, state_work { assert_equal 'Secret', refresh_as(owner, board)['parts']["card-#{secret.id}"]['subject'] })
    end
  end

  def test_users_with_other_permissions_never_get_each_others_state
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      refresh(board)
      assert card_url('move', task)

      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id
      data = shown_board(board)

      assert_nil data['urls']['move']
      assert_not data['editable']
      assert_equal [task.id], data['rows'].flat_map { |row| row['cells'] || [] }.flat_map { |cell| cell['cards'] }
    end
  end

  # A private issue may become known while a request works out its key: it must not take the state another one just made
  # for people who do not see it.
  def test_a_key_made_before_a_private_issue_was_known_is_made_again
    with_backlog_board do |board|
      owner, other = private_card_users(board)
      secret = board.task(iteration: 1, team: 'Alpha', assignee: owner).tap { |task| task.update_column(:is_private, true) }
      assert_nil refresh_as(other, board)['parts']["card-#{secret.id}"]

      known = PiBoardStateStore.beyond_roles(board.project.id)
      PiBoardStateStore.stubs(:beyond_roles).returns(Set.new).then.returns(known)
      assert refresh_as(owner, board)['parts']["card-#{secret.id}"]
    end
  end

  # An open board notices it with the next comparison with Redmine, as it does a changed role.
  def test_a_field_that_is_hidden_from_a_role_leaves_its_open_board_and_comes_back
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      user = private_card_users(board, 1).sole
      @request.session[:user_id] = user.id
      shown = refresh(board)
      assert_equal [task.id], cards_of(shown, 'team:Alpha').flatten

      board.team_field.update!(visible: false, roles: [Role.find(1)])
      travel PiBoardState::CHECK_AFTER + 1.second
      shown = merge_answer(shown, refresh(board, shown))
      assert_empty cards_of(shown, 'team:Alpha').flatten
      assert_equal [task.id], cards_of(shown, 'team:').flatten
      assert_equal [task.id], cards_of(refresh_as(User.find(1), board), 'team:Alpha').flatten

      travel PiBoardState::CHECK_AFTER + 1.second
      board.team_field.update!(roles: [Role.find(1), *user.roles_for_project(board.project)])
      @request.session[:user_id] = user.id
      assert_equal [task.id], cards_of(merge_answer(shown, refresh(board, shown)), 'team:Alpha').flatten
    end
  end

  # The same with fields of versions and of people, after which the board is what one without them would be.
  def test_an_open_board_loses_what_comes_from_a_hidden_field_of_versions_or_people
    with_backlog_board do |board|
      user = private_card_users(board, 1).sole
      fields = { 'iteration_start_field_id' => VersionCustomField.create!(name: 'Start', field_format: 'date'),
                 'release_type_field_id' => VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: %w[Release]),
                 'person_team_field_id' => UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Alpha]) }
      start, type, team = fields.values
      user.update!(custom_field_values: { team.id.to_s => 'Alpha' })
      board.version(2).reload.update!(custom_field_values: { start.id.to_s => '2026-11-17', type.id.to_s => 'Release' })
      task = board.task(iteration: 1, team: 'Alpha', assignee: user)
      @request.session[:user_id] = user.id
      left = with_board_settings(board, fields.transform_values { |field| field.id.to_s }.merge('release_types' => %w[Release])) do
        shown = refresh(board, nil, lanes: 'people')
        assert_equal ['11/17/2026 – 11/27/2026', %w[lane]], [shown['parts']['frame']['columns'].last['dates'], row_types(shown) & %w[lane team]]
        assert_equal [[], [board.version(2).name]], (shown['parts']['frame']['milestones'].map { |releases| releases.pluck('name') })

        start.update!(visible: false, roles: [Role.find(1)])
        type.update!(visible: false, roles: [Role.find(1)])
        team.update!(visible: false)
        travel PiBoardState::CHECK_AFTER + 1.second
        shown = merge_answer(shown, refresh(board, shown, lanes: 'people'))
        assert_equal ['11/14/2026 – 11/27/2026', %w[team]], [shown['parts']['frame']['columns'].last['dates'], row_types(shown) & %w[lane team]]
        assert_nil shown['parts']['frame']['milestones']
        assert_equal [task.id], cards_of(shown, 'team:Alpha').flatten
        shown
      end
      without = refresh(board, nil, lanes: 'people') # with none of these settings
      assert_empty differences(assemble_board(without['parts']), assemble_board(left['parts']))
    end
  end

  # A shared version shows its fields to the roles of its own project: who has one there shares no state with who has not.
  def test_people_with_other_roles_in_the_project_of_a_shared_iteration_do_not_share_its_start
    with_backlog_board do |board|
      users = private_card_users(board)
      role = users.first.roles_for_project(board.project).sole
      start = VersionCustomField.create!(name: 'Start', field_format: 'date', visible: false, roles: [role])
      iteration = Version.create!(project: Project.generate!, name: '2026-PI4-I3', effective_date: '2026-12-11', sharing: 'system',
                                  custom_field_values: { start.id.to_s => '2026-12-01' })
      User.add_to_project(users.first, iteration.project, role)
      with_board_settings(board, 'iteration_start_field_id' => start.id.to_s) do
        dates = users.map { |user| refresh_as(User.find(user.id), board)['parts']['frame']['columns'].last['dates'] }

        assert_equal ['12/01/2026 – 12/11/2026', '11/28/2026 – 12/11/2026'], dates
      end
    end
  end

  # Under a role that sees only its own issues, those include the ones assigned to the user's groups: whoever leaves
  # a group loses them at once.
  def test_leaving_a_group_takes_its_issues_off_the_board
    with_backlog_board do |board|
      role = Role.generate!(permissions: [:view_issues, :view_program_board], issues_visibility: 'own')
      WorkflowRule.copy(Tracker.find(1), Role.find(1), Tracker.find(1), role)
      user = User.generate!
      group = Group.generate!
      group.users << user
      [user, group].each { |principal| User.add_to_project(principal, board.project, role) }
      with_settings(issue_group_assignment: '1') do
        task = board.task(iteration: 1, team: 'Alpha', assignee: group)
        assert refresh_as(user, board)['parts']["card-#{task.id}"]

        group.users.delete(user)
        assert_nil refresh_as(user, board)['parts']["card-#{task.id}"]
      end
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

  # It allows none in a closed project that only the absences on the board come from, either.
  def test_a_closed_absence_project_gets_fresh_data
    with_backlog_board do |board|
      elsewhere = Project.generate!(trackers: [Tracker.find(3)])
      with_settings(plugin_redmine_pi_board: absence_settings(board, elsewhere)) do
        absence = people_with_absence(board, *same_role_users(board), project: elsewhere)
        @request.session[:user_id] = 1 # admin
        editable = -> { absence_bar(shown_board(board, lanes: 'people'), absence)['edit'].present? }
        assert editable.call

        elsewhere.close
        assert_not editable.call
        elsewhere.reopen
        assert editable.call
      end
    end
  end

  def test_a_changed_estimate_sends_its_card_its_cell_with_the_load_and_its_pi_feature
    with_backlog_board do |board|
      feature = board.feature(subject: 'Checkout')
      task = board.task(parent: feature, iteration: 1, team: 'Alpha', estimate: 8)
      other = board.task(iteration: 2, team: 'Beta', estimate: 8)
      seen = refresh(board)
      task.reload.update!(estimated_hours: 16)

      parts = refresh(board, seen)['parts']
      assert_includes parts.keys, "card-#{task.id}"
      assert_not_includes parts.keys, "card-#{other.id}"
      assert_equal '2 d', parts['row-team:Alpha']['cells'].first['load']['text']
      assert_not_includes parts.keys, 'row-team:Beta'
      assert_match(/2 d/, parts["feature-#{feature.id}"]['stats'])
    end
  end

  def test_the_board_is_built_anew_after_a_few_minutes_without_a_change
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      seen = refresh(board)

      assert_equal({}, state_work { refresh(board, seen) })
      travel(PiBoardState::REBUILD_AFTER + 1.second) do
        assert_equal({ build: 1 }, state_work { assert_nil refresh(board, seen) })
      end
    end
  end

  # The change log says which issue changed; what reaches a board is built with its user's permissions.
  def test_a_change_to_an_issue_the_user_may_not_see_sends_nothing_of_it
    with_backlog_board do |board|
      secret = board.task(iteration: 1, team: 'Alpha', subject: 'Secret')
      secret.update!(is_private: true)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id
      seen = refresh(board)
      assert_nil seen['parts']["card-#{secret.id}"]

      secret.reload.update!(subject: 'Still secret')
      refresh(board, seen)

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

  def refresh_as(user, board)
    @request.session[:user_id] = user.id
    refresh(board)
  end

  # A move another request makes: with a record of its own, so no query cache is cleared for it.
  def move_to_iteration(board, task, number)
    Issue.find(task.id).update!(fixed_version: board.version(number))
  end

  # The PI-Features the plan check of the board shown lists as not broken down yet.
  def features_without_tasks(seen)
    seen['parts']['plan_check'].select { |finding| finding['kind'] == 'no_tasks' }.pluck('id')
  end

  # Another team, as Redmine's issue form saves it: with a journal, and so with a new version of the issue.
  def change_team(task, board, team)
    issue = Issue.find(task.id)
    issue.init_journal(User.find(1))
    issue.update!(custom_field_values: { board.team_field.id => team })
  end

  # The board's data as a browser puts it together that shows nothing yet.
  def shown_board(board, params = {})
    assemble_board(refresh(board, nil, params)['parts'])
  end

  # The cards in the cells of a board with these parameters.
  def cards_shown(board, params = {})
    data = shown_board(board, params)
    data['rows'].flat_map { |row| row['cells'].flat_map { |cell| cell['cards'] } } - data['hidden'].to_a
  end

  # The cards in the cells of a row a browser shows.
  def row_types(seen) = seen['parts']['frame']['rows'].map { |key| seen['parts']["row-#{key}"]['type'] }.uniq

  def cards_of(seen, key)
    seen['parts']["row-#{key}"]['cells'].pluck('cards')
  end

  def change_unlogged(issue, subject)
    Issue.where(id: issue.id).update_all(subject: subject, lock_version: issue.reload.lock_version + 1)
  end

  # Two users with the same role, which sees all public issues and the private
  # ones of the user (Redmine's default visibility).
  # The role has a workflow for the task tracker, as in a real configuration: Redmine assigns issues to any
  # assignable role, plugins such as Additionals only to roles with a workflow for the tracker.
  def private_card_users(board, count = 2)
    role = Role.generate!(permissions: [:view_issues, :view_program_board], issues_visibility: 'default')
    WorkflowRule.copy(Tracker.find(1), Role.find(1), Tracker.find(1), role)
    Array.new(count) { User.generate!.tap { |user| User.add_to_project(user, board.project, role) } }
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
