# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# Creating tasks: the "Add task" dialog and the breakdown of a PI-Feature.
class BoardBreakdownSystemTest < PiBoardSystemCase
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
        find(".pi-breakdown__assign[data-kind='iteration']").select(board.version(1).name)
      end

      assert_equal board.version(1).id, wait_for { task.reload.fixed_version_id }
    end
  end
end
