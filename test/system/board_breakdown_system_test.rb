# frozen_string_literal: true

require_relative '../support/pi_board_system_case'
require_relative '../support/pi_board_people_support'

# Creating tasks: the "Add task" dialog and the breakdown of a PI-Feature.
class BoardBreakdownSystemTest < PiBoardSystemCase
  include PiBoardPeopleSupport

  # The feature search of "Add task" takes non-matching features out
  # of the list (Safari shows hidden options), and they come back.
  def test_the_feature_search_of_add_task_narrows_the_list
    with_backlog_board do |board|
      login = board.feature(subject: 'Login', rank: 1000)
      board.feature(subject: 'Billing', rank: 2000)
      board.task(iteration: 1, team: 'Alpha', parent: login)
      open_board(board)

      first('.pi-cell__add-task').click
      within('#pi-board-cell-task') do
        fill_in 'pi-cell-task-feature-query', with: 'log'
        # Taken out of the list, not only hidden: Safari would still show a hidden option.
        assert_equal ["##{login.id} Login"], all('#pi-cell-task-feature option', visible: :all).map { |option| option.text(:all) }
        fill_in 'pi-cell-task-feature-query', with: '', fill_options: { clear: :backspace }
        assert_equal 2, all('#pi-cell-task-feature option', visible: :all).size
      end
    end
  end

  # "Add task" starts with the cell's team and iteration, names each missing field next to it, shows
  # Redmine's own refusal with the full form, and puts the new task into its cell without a reload.
  def test_add_task_names_what_is_missing_and_puts_the_task_into_its_cell
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      person = board.member
      board.task(iteration: 1, team: 'Alpha', parent: feature)
      cost_center = IssueCustomField.create!(name: 'Cost center', field_format: 'string', is_required: true,
                                             is_for_all: true, tracker_ids: [1])
      open_board(board)
      execute_script('window.piBoardNotReloaded = true')

      find(".pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(1).id}'] .pi-cell__add-task").click
      within('#pi-board-cell-task') do
        assert_equal ['Alpha', board.version(1).id.to_s], [find('#pi-cell-task-team').value, find('#pi-cell-task-iteration').value]
        click_button I18n.t(:label_pi_board_task_create)
        { subject: :text_pi_board_task_subject_missing, feature: :text_pi_board_task_feature_missing,
          days: :text_pi_board_task_days_invalid, assignee: :text_pi_board_task_assignee_missing }.each do |field, key|
          assert_selector ".pi-cell-task__row:has(#pi-cell-task-#{field}) .pi-cell-task__error[data-field='#{field}']", text: I18n.t(key)
        end

        select 'Beta', from: 'pi-cell-task-team'
        select board.version(2).name, from: 'pi-cell-task-iteration'
        select "##{feature.id} Login", from: 'pi-cell-task-feature'
        fill_in 'pi-cell-task-subject', with: 'Sign in with Apple'
        fill_in 'pi-cell-task-days', with: '2'
        select person.name, from: 'pi-cell-task-assignee'
        assert_no_difference 'Issue.count' do
          click_button I18n.t(:label_pi_board_task_create)
          assert_selector '.pi-cell-task__message', text: 'Cost center cannot be blank'
        end
        assert_selector ".pi-cell-task__message a[href*='/issues/new']", text: I18n.t(:label_pi_board_breakdown_full_form)
        assert_no_selector '.pi-cell-task__error', visible: true
      end

      cost_center.update!(is_required: false)
      click_button I18n.t(:label_pi_board_task_create)

      assert_no_selector '#pi-board-cell-task[open]'
      target = ".pi-cell[data-team-id='Beta'][data-iteration-id='#{board.version(2).id}']"
      assert_selector "#{target} .pi-card .pi-card__subject", text: 'Sign in with Apple'
      assert evaluate_script('window.piBoardNotReloaded')
      task = Issue.find_by!(subject: 'Sign in with Apple')
      assert_equal [User.find(1), person, feature.id], [task.author, task.assigned_to, task.parent_id]
    end
  end

  # The predecessor search of "Add task" lists the tasks found; one chosen goes into the list of predecessors.
  def test_add_task_chooses_a_predecessor_from_the_search
    with_backlog_board do |board|
      predecessor = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread', parent: board.feature(subject: 'Login'))
      open_board(board)

      first('.pi-cell__add-task').click
      within('#pi-board-cell-task') do
        fill_in 'pi-cell-task-pred-query', with: 'Bake'
        find('.pi-cell-task__results li', text: "##{predecessor.id} Bake the bread").find('button.pi-cell-task__pick').click
        assert_selector ".pi-cell-task__chosen li[data-id='#{predecessor.id}']", text: "##{predecessor.id} Bake the bread"
      end
    end
  end

  # "Add task" offers a PI-Feature added after the page was loaded, once the board has refreshed.
  def test_add_task_offers_a_feature_added_after_the_page_loaded
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha', parent: board.feature(subject: 'Login', rank: 1000))
      open_board(board)

      late = board.feature(subject: 'Billing', rank: 2000)
      refresh
      assert_selector '#pi-board-features .pi-feature__select', text: 'Billing'
      first('.pi-cell__add-task').click

      within('#pi-board-cell-task') do
        assert_selector "#pi-cell-task-feature option[value='#{late.id}']", text: "##{late.id} Billing", visible: :all
      end
    end
  end

  # A refresh that changes an open breakdown keeps the focus in the list the user is in.
  def test_an_open_breakdown_keeps_the_focus_through_a_refresh
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      task = board.task(team: 'Alpha', parent: feature, subject: 'First step', assignee: board.member)
      open_board(board)

      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click # "Break down" shows on the selected feature
      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
      find("#assign_iteration_#{task.id}").execute_script('this.focus()')
      board.task(iteration: 1, team: 'Alpha', parent: feature, subject: 'Second step')
      execute_script("document.querySelector('.pi-board-refresh').click()") # the dialog is modal

      within('#pi-board-breakdown') { assert_text 'Second step' }
      assert_equal "assign_iteration_#{task.id}", evaluate_script('document.activeElement.id')
    end
  end

  # What someone else changes in the task of an open list leaves the list alone: the browser closes a list
  # whose element is replaced. The rest of the breakdown shows the change.
  def test_a_change_by_someone_else_leaves_the_list_a_user_is_in_open
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      task = board.task(team: 'Alpha', parent: feature, subject: 'First step', assignee: board.member)
      open_board(board)
      open_breakdown(feature)
      find("#assign_iteration_#{task.id}").execute_script('this.focus(); this.isTheOneOpened = true;')

      task.reload.update!(subject: 'Renamed by someone else')
      execute_script("document.querySelector('.pi-board-refresh').click()") # the dialog is modal

      within('#pi-board-breakdown') { assert_text 'Renamed by someone else' }
      assert evaluate_script('document.activeElement.isTheOneOpened')

      # Also when the list itself is out of date: the new choice shows when the user leaves it.
      task.reload.update!(fixed_version: board.version(2))
      board.task(parent: feature, subject: 'Second step')
      execute_script("document.querySelector('.pi-board-refresh').click()")

      within('#pi-board-breakdown') { assert_text 'Second step' }
      assert evaluate_script('document.activeElement.isTheOneOpened')
      find('#pi-breakdown-name').click
      assert_selector "#assign_iteration_#{task.id} option[selected]", text: board.version(2).name
    end
  end

  # Tasks are added one right after the other, without waiting for the server, and what is typed
  # meanwhile stays. All of it runs in one go in the page, so the server has answered nothing yet.
  def test_the_next_task_is_typed_and_added_while_the_one_before_is_saved
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      open_board(board)
      open_breakdown(feature)

      execute_script(<<~JS)
        const { subject, days } = document.querySelector('.pi-breakdown__form').elements;
        ['First step', 'Second step'].forEach((name) => { subject.value = name; days.value = '1'; subject.form.requestSubmit(); });
        subject.value = 'Third st';
      JS

      within('#pi-board-breakdown') do
        assert_selector '.pi-save-state', text: I18n.t(:label_pi_board_saved)
        assert_selector '.pi-breakdown__row[data-task-id]', count: 2
        assert_equal 'Third st', find('#pi-breakdown-name').value
      end
      assert_equal ['First step', 'Second step'], Issue.where(parent_id: feature.id).order(:id).pluck(:subject)
    end
  end

  # A task that is refused while the next one is being typed stays in the list with the reason, and the
  # typing is left alone. It comes back into the form when the user asks for it.
  def test_a_refused_task_waits_in_the_list_until_it_is_edited_again
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      open_board(board)
      open_breakdown(feature)

      execute_script(<<~JS)
        const { subject, days } = document.querySelector('.pi-breakdown__form').elements;
        subject.value = 'First step'; days.value = 'much'; subject.form.requestSubmit();
        subject.value = 'Second st';
      JS

      within('#pi-board-breakdown') do
        assert_selector '.pi-breakdown__row--refused', text: 'First step'
        assert_selector '.pi-save-state', text: I18n.t(:label_pi_board_save_refused)
        assert_equal 'Second st', find('#pi-breakdown-name').value
        click_button I18n.t(:label_pi_board_breakdown_restore)
        assert_equal ['First step', 'much'], [find('#pi-breakdown-name').value, find('#pi-breakdown-days').value]
        assert_no_selector '.pi-breakdown__row'
      end
      assert_empty Issue.where(parent_id: feature.id)
    end
  end

  # Redmine has the task already when the board is refreshed, but the answer to it is still on its way.
  def test_a_task_that_is_saved_while_the_board_refreshes_is_listed_once
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      open_board(board)
      open_breakdown(feature)
      # The answer to the second task waits until the test calls it.
      execute_script(<<~JS)
        const { http } = window.PiBoard;
        const { send } = http;
        let answers = 0;
        http.send = (...args) => send(...args).then((data) => {
          answers += 1;
          return answers === 2 ? new Promise((resolve) => { window.answer = () => resolve(data); }) : data;
        });
        const { subject, days } = document.querySelector('.pi-breakdown__form').elements;
        ['First step', 'Second step'].forEach((name) => { subject.value = name; days.value = '1'; subject.form.requestSubmit(); });
      JS
      Timeout.timeout(5) { sleep 0.05 until evaluate_script('Boolean(window.answer)') }

      # What the board shows after the answer has the task as well.
      execute_script(<<~JS)
        document.addEventListener('pi-board:rendered', (e) => { window.shown = Object.keys(e.detail.data.cards).length; });
        window.answer();
        document.querySelector('.pi-board-refresh').click();
      JS
      Timeout.timeout(5) { sleep 0.05 until evaluate_script('window.shown') == 2 }

      assert_selector '#pi-board-breakdown .pi-save-state', text: I18n.t(:label_pi_board_saved)
      assert_equal ['First step', 'Second step'], all('.pi-breakdown__row td:nth-child(2)').map(&:text)
    end
  end

  # The board has no card for such a task; it comes with the PI-Feature.
  def test_a_changed_task_of_another_pi_follows_with_the_next_change_of_the_board
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      elsewhere = board.task(parent: feature, subject: 'Planned later')
      elsewhere.update!(fixed_version: Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::OTHER_PI}-I1", effective_date: Date.new(2027, 2, 5)))
      other = board.task(iteration: 1, team: 'Alpha')
      open_board(board)
      open_breakdown(feature)
      within('#pi-board-breakdown') { assert_text 'Planned later' }

      elsewhere.reload.update!(subject: 'Planned much later')
      other.reload.update!(subject: 'Something else')
      execute_script("document.querySelector('.pi-board-refresh').click()")

      within('#pi-board-breakdown') { assert_text 'Planned much later' }
    end
  end

  # A choice that someone else overtook is not saved: the user is told who changed what, the state of
  # the changes says so, and the list shows what is there. Chosen again, it is saved.
  def test_a_choice_overtaken_by_someone_else_is_refused_and_can_be_made_again
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      task = board.task(team: 'Alpha', parent: feature, subject: 'First step', assignee: board.member)
      open_board(board)
      open_breakdown(feature)
      other = board.member
      task.reload.init_journal(other)
      task.update!(fixed_version: board.version(2))
      list = "#assign_iteration_#{task.id}"

      find(list).select(board.version(1).name)

      within('#pi-board-breakdown') do
        assert_selector '.pi-breakdown__message', text: "#{other.name} changed ##{task.id} meanwhile (Target version set to #{board.version(2).name})"
        assert_selector '.pi-save-state', text: I18n.t(:label_pi_board_save_refused)
        assert_selector "#{list} option[selected]", text: board.version(2).name
        find(list).select(board.version(1).name)
        assert_selector '.pi-save-state', text: I18n.t(:label_pi_board_saved)
      end
      assert_equal board.version(1), task.reload.fixed_version
    end
  end

  # An open breakdown follows the board's refresh instead of polling
  # on its own.
  def test_an_open_breakdown_follows_the_board
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      board.task(iteration: 1, team: 'Alpha', parent: feature, subject: 'First step')
      open_board(board)

      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click # "Break down" shows on the selected feature
      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
      within('#pi-board-breakdown') { assert_text 'First step' }
      board.task(iteration: 1, team: 'Alpha', parent: feature, subject: 'Second step')
      execute_script("document.querySelector('.pi-board-refresh').click()") # the dialog is modal

      within('#pi-board-breakdown') { assert_text 'Second step' }
    end
  end

  # Type, name and estimate stand in one line, each under its label, and
  # "Add" comes last, set apart from the data fields.
  def test_the_breakdown_form_is_one_line_with_add_set_apart
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      open_board(board)

      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click # "Break down" shows on the selected feature
      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
      within('#pi-board-breakdown') { find('#pi-breakdown-name') }
      boxes = evaluate_script(<<~JS)
        ['#pi-breakdown-tracker', '#pi-breakdown-name', '#pi-breakdown-days', '.pi-breakdown__actions button',
         'label[for="pi-breakdown-name"]'].map((selector) => {
          const box = document.querySelector(`#pi-board-breakdown ${selector}`).getBoundingClientRect();
          return { left: box.left, right: box.right, top: box.top, bottom: box.bottom };
        })
      JS
      type, name, days, add, label = boxes

      assert_equal 1, [type, name, days, add].map { |box| box['bottom'].round }.uniq.size, 'fields and Add share one line'
      assert_operator type['right'], :<, name['left']
      assert_operator name['right'], :<, days['left']
      assert_operator add['left'] - days['right'], :>=, 2 * (days['left'] - name['right']), 'Add is set apart'
      assert_operator label['bottom'], :<=, name['top'], 'the label stands above its field'
    end
  end

  # Name and days are
  # separate fields, Enter in the type list adds the task, the focus goes back
  # to the name and the type stays.
  def test_the_breakdown_adds_a_task_from_its_name_and_days
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      board.task(iteration: 1, team: 'Alpha', parent: feature)
      open_board(board)

      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click # "Break down" shows on the selected feature
      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
      within('#pi-board-breakdown') do
        tracker = find('.pi-breakdown__tracker').value
        fill_in 'pi-breakdown-name', with: 'Sign in with Apple'
        fill_in 'pi-breakdown-days', with: '1,5'
        find('.pi-breakdown__tracker').send_keys(:enter)

        assert_text 'Sign in with Apple'
        assert_equal '', find('.pi-breakdown__name').value
        assert_equal tracker, find('.pi-breakdown__tracker').value
        assert_equal 'pi-breakdown-name', evaluate_script('document.activeElement.id')
      end
      task = Issue.find_by!(subject: 'Sign in with Apple')
      assert_equal [feature.id, 12.0], [task.parent_id, task.estimated_hours]
    end
  end

  # A task's iteration chosen in the breakdown is saved (the
  # list sent the move with the wrong method before).
  def test_the_breakdown_plans_a_task_in_an_iteration
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      task = board.task(team: 'Alpha', parent: feature, subject: 'Unplanned step', assignee: board.member)
      open_board(board)

      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click # "Break down" shows on the selected feature
      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
      within('#pi-board-breakdown') do
        find(".pi-breakdown__assign[name='iteration_id']").select(board.version(1).name)
      end

      assert_equal board.version(1).id, wait_for { task.reload.fixed_version_id }
    end
  end

  # The lists offer the iterations that take tasks and what the task has now, also a person without a lane. A done task
  # and one of another PI have none: the choice would take it out of there.
  def test_the_lists_offer_only_what_the_board_can_save
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000)
      person = board.member
      board.version(2).update!(status: 'locked')
      later = Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::OTHER_PI}-I1", effective_date: Date.new(2027, 2, 5))
      free = board.task(parent: feature, assignee: person, iteration: 1)
      done = board.task(parent: feature, closed: true)
      elsewhere = board.task(parent: feature).tap { |task| task.update!(fixed_version: later) }
      open_board(board)
      open_breakdown(feature)

      within('#pi-board-breakdown') do
        assert_equal ['–', board.version(1).name], find("#assign_iteration_#{free.id}").all('option').map(&:text)
        assert_equal person.name, find("#assign_assignee_#{free.id} option[selected]").text
        [done, elsewhere].each do |task|
          within(".pi-breakdown__row[data-task-id='#{task.id}']") do
            assert_selector 'a[target=_blank][rel~=noopener]', text: "##{task.id}"
            assert_no_selector 'select'
          end
        end
        assert_selector ".pi-breakdown__row[data-task-id='#{elsewhere.id}']", text: later.name
      end
    end
  end

  # The breakdown opened from the PI backlog sums the tasks against the feature's estimate, names
  # what Redmine requires with the full form, keeps what is typed while others add tasks, and the
  # new task shows under its feature in the backlog.
  def test_the_breakdown_from_the_backlog_sums_the_tasks_and_keeps_what_is_typed
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', rank: 1000, estimate: 40)
      board.task(parent: feature, subject: 'Apple', estimate: 16)
      cost_center = IssueCustomField.create!(name: 'Cost center', field_format: 'string', is_required: true,
                                             is_for_all: true, tracker_ids: [1])
      open_board(board)

      find('#pi-side-tab-unplanned').click
      find(".pi-backlog__feature[data-feature-id='#{feature.id}'] .pi-backlog__breakdown").click
      within('#pi-board-breakdown') do
        assert_selector '.pi-breakdown__estimate', text: '5 d'
        assert_selector '.pi-breakdown__sum', text: '2 d'
        assert_selector '.pi-breakdown__gap--open', text: '3 d'
        fill_in 'pi-breakdown-name', with: 'Google'
        fill_in 'pi-breakdown-days', with: '1'
        click_button I18n.t(:label_pi_board_breakdown_add)
        assert_selector '.pi-breakdown__message', text: 'Cost center cannot be blank'
        assert_selector ".pi-breakdown__message a[href*='/issues/new']", text: I18n.t(:label_pi_board_breakdown_full_form)
      end

      cost_center.update!(is_required: false)
      board.task(parent: feature, subject: 'Microsoft', estimate: 8) # added by someone else
      execute_script("document.querySelector('.pi-board-refresh').click()") # the dialog is modal
      within('#pi-board-breakdown') do
        assert_selector '.pi-breakdown__row', text: 'Microsoft'
        assert_equal ['Google', '1'], [find('#pi-breakdown-name').value, find('#pi-breakdown-days').value]
        click_button I18n.t(:label_pi_board_breakdown_add)
        assert_selector '.pi-breakdown__row', text: 'Google'
        assert_selector '.pi-breakdown__sum', text: '4 d'
      end
      find('.pi-breakdown-close').click

      assert_selector "#pi-backlog .pi-backlog__feature[data-feature-id='#{feature.id}'] .pi-card__subject", text: 'Google'
    end
  end

  # Tab goes from the type to the name, the estimate and "Add"; Enter in the name or in the estimate
  # adds the task, and the type chosen stays for the next one.
  def test_tab_follows_the_fields_and_enter_in_any_field_adds_the_task
    with_backlog_board do |board|
      board.project.trackers << Tracker.find(3)
      IssueCustomField.where(name: %w[Team Rank]).find_each { |field| field.trackers << Tracker.find(3) } # a complete configuration
      roles = board.settings['tracker_roles'].merge('3' => 'task')
      with_settings(plugin_redmine_pi_board: board.settings.merge('tracker_roles' => roles)) do
        feature = board.feature(subject: 'Login', rank: 1000)
        open_board(board)
        focused = -> { evaluate_script("document.activeElement.id || document.activeElement.closest('.pi-breakdown__actions')?.className") }

        find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click # "Break down" shows on the selected feature
        find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
        within('#pi-board-breakdown') do
          find('#pi-breakdown-tracker').select(Tracker.find(3).name)
          find('#pi-breakdown-tracker').send_keys(:tab)
          assert_equal 'pi-breakdown-name', focused.call
          find(':focus').send_keys(:tab)
          assert_equal 'pi-breakdown-days', focused.call
          find(':focus').send_keys(:tab)
          assert_equal 'pi-breakdown__actions', focused.call

          fill_in 'pi-breakdown-name', with: 'Sign in'
          fill_in 'pi-breakdown-days', with: '1'
          find('#pi-breakdown-name').send_keys(:enter)
          assert_selector '.pi-breakdown__row', text: 'Sign in'
          fill_in 'pi-breakdown-name', with: 'Sign up'
          fill_in 'pi-breakdown-days', with: '2'
          find('#pi-breakdown-days').send_keys(:enter)
          assert_selector '.pi-breakdown__row', text: 'Sign up'
          assert_equal '3', find('#pi-breakdown-tracker').value
          assert_equal 'pi-breakdown-name', focused.call
          assert_selector '.pi-save-state', text: I18n.t(:label_pi_board_saved)
        end
        assert_equal [3, 3], Issue.where(subject: ['Sign in', 'Sign up']).pluck(:tracker_id)
      end
    end
  end

  # In the People view a task given a person and an iteration in the breakdown lands in that person's
  # lane, with the lane's load and the plan check updated; a task dragged from the PI backlog onto a
  # lane is planned the same way.
  def test_tasks_are_planned_on_a_persons_lane_from_the_breakdown_and_from_the_backlog
    with_backlog_board do |board|
      with_people(board, 'Alpha') do |anna|
        feature = board.feature(subject: 'Login', rank: 1000)
        first = board.task(parent: feature, subject: 'First step', estimate: 8, team: 'Alpha')
        second = board.task(parent: feature, subject: 'Second step', estimate: 8, team: 'Alpha')
        open_board(board)
        lane = ->(number) { lane_cell(anna, board.version(number)) }
        finding = "#pi-board-plan-check .pi-plan-check__finding a[href='/issues/#{first.id}']"
        find('#pi-side-tab-plan_check').click # its list is drawn while the tab is open; the two tasks are folded into a group
        assert_selector finding, visible: :all
        find('#pi-side-tab-features').click

        find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click # "Break down" shows on the selected feature
        find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
        within('#pi-board-breakdown') do
          # One right after the other: the second waits for the first and is saved too.
          find("#assign_assignee_#{first.id}").select(anna.name)
          find("#assign_iteration_#{first.id}").select(board.version(1).name)
          assert_selector '.pi-save-state', text: I18n.t(:label_pi_board_saved)
        end
        assert_equal [anna.id, board.version(1).id], first.reload.values_at(:assigned_to_id, :fixed_version_id)
        find('.pi-breakdown-close').click

        assert_selector "#{lane.call(1)} .pi-card[data-issue-id='#{first.id}']"
        assert_selector "#{lane.call(1)} .pi-cell__load", text: '1 d'
        find('#pi-side-tab-plan_check').click
        assert_no_selector finding, visible: :all

        find('#pi-side-tab-unplanned').click
        drag(find("#pi-backlog .pi-card[data-issue-id='#{second.id}']"), "#{lane.call(2)} .pi-cell__cards")
        assert_selector "#{lane.call(2)} .pi-card[data-issue-id='#{second.id}']"
        assert_equal [anna.id, board.version(2).id], wait_for { second.reload.fixed_version_id && [second.assigned_to_id, second.fixed_version_id] }
      end
    end
  end

  private

  def open_breakdown(feature)
    find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click # "Break down" shows on the selected feature
    find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
    assert_selector '#pi-board-breakdown[open] .pi-breakdown__title', text: "##{feature.id}"
  end
end
