# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# Redmine's own issue form with the estimates in days.
class IssueEstimatesSystemTest < PiBoardSystemCase
  def test_an_estimate_is_entered_in_days_and_saved_in_hours
    with_estimates do |board|
      task = board.task(iteration: 1, team: 'Alpha', estimate: 8)
      sign_in
      visit "/issues/#{task.id}"
      assert_selector '.estimated-hours .value', exact_text: '1 d'
      page.first(:link, 'Edit').click
      assert_field 'Estimated time', with: '1'
      assert_selector '#attributes p', text: /\AEstimated time\s+days\z/
      fill_in 'Estimated time', with: '0,33'
      fill_in 'Remaining', with: '0.25'
      click_button 'Submit'
      assert_selector '.estimated-hours .value', exact_text: '0.33 d'
      assert_selector ".cf_#{@remaining.id} .value", exact_text: '0.25 d'
      assert_equal [2.64, '2'], [task.reload.estimated_hours, task.custom_field_value(@remaining)]

      open_board(board)
      assert_selector ".pi-card[data-issue-id='#{task.id}']", text: '0.25 / 0.33 d'
    end
  end

  def test_days_with_the_decimal_sign_of_the_user
    with_estimates do |board|
      task = board.task(estimate: 12)
      User.find(1).update!(language: 'de')
      sign_in
      visit "/issues/#{task.id}/edit"
      assert_field 'issue_estimated_hours_days', with: '1,5'
      fill_in 'issue_estimated_hours_days', with: '0,33'
      fill_in "issue_custom_field_values_#{@remaining.id}_days", with: '0,13'
      find('#issue-form > input[type=submit]').click
      assert_selector '.estimated-hours .value', exact_text: '0,33 T'
      assert_equal [2.64, '1.04'], [task.reload.estimated_hours, task.custom_field_value(@remaining)]
    end
  end

  def test_an_estimate_that_nobody_changed_keeps_its_hours
    with_estimates do |board|
      sign_in
      [2.64, 1.0, 1 / 3.0, 0.01].each do |hours|
        task = board.task(estimate: hours)
        visit "/issues/#{task.id}/edit"
        shown = find_field('Estimated time').value
        fill_in 'Estimated time', with: '7'
        fill_in 'Estimated time', with: shown
        fill_in 'issue_notes', with: 'Only a note'
        click_button 'Submit'
        assert_selector '#history', text: 'Only a note'
        assert_equal task.estimated_hours, task.reload.estimated_hours
        assert_empty task.journals.last.details
      end
    end
  end

  def test_a_text_that_is_no_number_of_days_is_not_sent
    with_estimates do |board|
      task = board.task(estimate: 8)
      sign_in
      visit "/issues/#{task.id}/edit"
      ['2h', '1:30', '-1', 'x'].each do |text|
        fill_in 'Estimated time', with: text
        click_button 'Submit'
        assert_equal false, evaluate_script("document.getElementById('issue_estimated_hours_days').validity.valid"), text
        assert_current_path "/issues/#{task.id}/edit"
      end
      # When Redmine draws the form anew, the last number of days is there again.
      new_form { select 'Feature request', from: 'Tracker' }
      assert_field 'Estimated time', with: '1'
      fill_in 'Estimated time', with: ''
      click_button 'Submit'
      assert_selector '#flash_notice'
      assert_nil task.reload.estimated_hours
    end
  end

  # Redmine draws the form anew when the tracker, the status or the project changes.
  def test_the_days_stay_when_the_form_is_drawn_anew
    with_estimates do |board|
      other = Project.generate!(name: 'Without a board')
      other.trackers = board.project.trackers
      sign_in
      visit '/issues/new'
      new_form { select board.project.name, from: 'Project' }
      fill_in 'Subject', with: 'Bake'
      fill_in 'Estimated time', with: '0.5'
      new_form { select 'Feature request', from: 'Tracker' }
      assert_field 'Estimated time', with: '0.5'
      new_form { select 'Without a board', from: 'Project' }
      assert_field 'issue_estimated_hours', with: '4:00'
      assert_no_selector '[id$=_days]', visible: :all
      fill_in 'issue_estimated_hours', with: '2h'
      new_form { select board.project.name, from: 'Project' }
      assert_field 'Estimated time', with: '0.25'
      assert_selector '[id$=_days]', count: 2
      click_button 'Create'
      assert_selector '.estimated-hours .value', exact_text: '0.25 d'
      assert_equal 2.0, Issue.last.estimated_hours
    end
  end

  # What is typed while Redmine's answer is on its way.
  def test_days_typed_while_the_form_is_drawn_anew_stay
    with_estimates do |board|
      sign_in
      visit "/projects/#{board.project.identifier}/issues/new"
      fill_in 'Estimated time', with: '0.5'
      execute_script(<<~JS)
        const replace = window.replaceIssueFormWith;
        window.replaceIssueFormWith = (html) => {
          const days = document.getElementById('issue_estimated_hours_days');
          days.value = '0,75';
          days.dispatchEvent(new Event('input'));
          replace(html);
        };
      JS
      new_form { select 'Feature request', from: 'Tracker' }
      assert_field 'Estimated time', with: '0,75'
      assert_equal '6', find('#issue_estimated_hours', visible: :all).value
    end
  end

  def test_an_error_keeps_the_days_and_marks_the_field
    with_estimates do |board|
      sign_in
      visit "/projects/#{board.project.identifier}/issues/new"
      fill_in 'Estimated time', with: '0.33'
      click_button 'Create'
      assert_selector '#errorExplanation', text: 'Subject cannot be blank'
      assert_field 'Estimated time', with: '0.33'
      assert_equal '2.64', find('#issue_estimated_hours', visible: :all).value
    end
  end

  def test_days_that_were_typed_before_the_user_left_the_page_are_there_after_back
    with_estimates do |board|
      task = board.task(estimate: 8)
      sign_in
      visit "/issues/#{task.id}/edit"
      fill_in 'Estimated time', with: '3'
      # Chrome loads a page that has opened a window anew after "Back"; others it keeps whole, with the hidden hours.
      execute_script('window.onbeforeunload = null; $(window).off("beforeunload"); window.open("about:blank")')
      visit '/projects'
      go_back
      assert_field 'Estimated time', with: '3'
      assert_selector '#issue_estimated_hours[value="24"]', visible: :all
      click_button 'Submit'
      assert_selector '.estimated-hours .value', exact_text: '3 d'
    end
  end

  def test_a_required_estimate_that_is_missing_is_marked
    with_estimates do |board|
      user = board.user_with(:view_issues, :add_issues)
      WorkflowPermission.create!(role: user.members.first.roles.first, tracker: Tracker.find(1), old_status_id: 1, field_name: 'estimated_hours', rule: 'required')
      user.update!(password: PASSWORD, password_confirmation: PASSWORD)
      page.driver.browser.execute_cdp('Network.clearBrowserCookies')
      log_user(user.login, PASSWORD)
      visit "/projects/#{board.project.identifier}/issues/new"
      fill_in 'Subject', with: 'Bake'
      click_button 'Create'
      assert_selector '#errorExplanation', text: 'Estimated time cannot be blank'
      assert_selector 'label.error + #issue_estimated_hours_days'
      fill_in 'Estimated time', with: '1'
      click_button 'Create'
      assert_selector '.estimated-hours .value', exact_text: '1 d'
    end
  end

  # Somebody else saved the issue in the meantime: Redmine shows the form again, with the other's changes.
  def test_a_conflict_shows_days
    with_estimates do |board|
      task = board.task(estimate: 8)
      sign_in
      visit "/issues/#{task.id}/edit"
      task.reload.init_journal(User.find(2))
      task.update!(estimated_hours: 16)
      fill_in 'Estimated time', with: '3'
      click_button 'Submit'
      assert_selector '.conflict-details', text: 'Estimated time changed from 1 d to 2 d'
      choose 'Apply my changes anyway', allow_label_click: true
      first(:button, 'Submit').click
      assert_selector '.estimated-hours .value', exact_text: '3 d'
      assert_equal 24.0, task.reload.estimated_hours
    end
  end

  def test_other_hours_per_day
    with_estimates('hours_per_day' => '7.6') do |board|
      task = board.task(estimate: 7.6)
      sign_in
      visit "/issues/#{task.id}/edit"
      assert_field 'Estimated time', with: '1'
      fill_in 'Estimated time', with: '0.33'
      click_button 'Submit'
      assert_selector '.estimated-hours .value', exact_text: '0.33 d'
      assert_equal 2.508, task.reload.estimated_hours
      visit "/projects/#{board.project.identifier}/issues/#{task.id}/copy"
      assert_field 'Estimated time', with: '0.33'
      click_button 'Create'
      assert_selector '#flash_notice'
      assert_equal 2.508, Issue.last.estimated_hours
    end
  end

  # Teams that type days into Redmine's field.
  def test_an_hour_is_a_day
    with_estimates('hours_per_day' => '1') do |board|
      task = board.task(estimate: 2)
      sign_in
      visit "/issues/#{task.id}/edit"
      assert_field 'Estimated time', with: '2'
      fill_in 'Estimated time', with: '1.25'
      click_button 'Submit'
      assert_selector '.estimated-hours .value', exact_text: '1.25 d'
      assert_equal 1.25, task.reload.estimated_hours
    end
  end

  def test_a_remaining_estimate_of_whole_numbers_says_what_it_cannot_keep
    with_estimates do |board|
      @remaining.update_column(:field_format, 'int')
      task = board.task(estimate: 8)
      sign_in
      visit "/issues/#{task.id}/edit"
      fill_in 'Remaining', with: '0.33'
      click_button 'Submit'
      assert_selector '#errorExplanation', text: 'Remaining is not a number'
      assert_field 'Remaining', with: '0.33'
      fill_in 'Remaining', with: '0.5'
      click_button 'Submit'
      assert_selector ".cf_#{@remaining.id} .value", exact_text: '0.5 d'
      assert_equal '4', task.reload.custom_field_value(@remaining)
    end
  end

  private

  def new_form
    execute_script("document.querySelector('#all_attributes').dataset.old = '1'; document.querySelector('#issue_tracker_id').dataset.old = '1'")
    yield
    assert_no_selector '#issue_tracker_id[data-old]', visible: :all
  end

  def sign_in
    page.driver.browser.execute_cdp('Network.clearBrowserCookies')
    log_user('admin', 'admin')
  end

  def with_estimates(settings = {})
    with_backlog_board do |board|
      @remaining = IssueCustomField.create!(name: 'Remaining', field_format: 'float', is_for_all: true, trackers: Tracker.all)
      with_settings(plugin_redmine_pi_board: board.settings.merge('remaining_estimate_field_id' => @remaining.id.to_s, **settings)) { yield board }
    end
  end
end
