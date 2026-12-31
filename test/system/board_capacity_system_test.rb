# frozen_string_literal: true

require_relative '../support/pi_board_system_case'
require_relative '../support/pi_board_people_support'

# Capacity in the browser: the capacity table's quick fill, and on the board the loads against
# capacity, the absences on a person's lane and the public holidays of the iterations.
class BoardCapacitySystemTest < PiBoardSystemCase
  include PiBoardPeopleSupport

  # The backlog board in the people view, with absences (tracker 3) created in the board's project.
  # Yields the board and a member per team given (Anna, then Ben and Carl).
  def with_people_board(teams = %w[Alpha], extra = {})
    with_backlog_board do |board|
      board.project.trackers << Tracker.find(3)
      extra = { 'absence_project_id' => board.project.id.to_s,
                'tracker_roles' => board.settings['tracker_roles'].merge('3' => 'absence') }.merge(extra)
      with_people(board, *teams, extra: extra) { |*people| yield board, *people }
    end
  end

  def team_header(board, number)
    ".pi-board__team-load[data-team-id='Alpha'][data-iteration-id='#{board.version(number).id}']"
  end

  def assert_load(place, text)
    assert_selector "#{place} .pi-cell__load", text: /\A#{Regexp.escape(text)}/
  end

  def test_the_loads_of_a_lane_and_its_team_follow_every_change_and_turn_red_over_capacity
    with_people_board do |board, anna|
      feature = board.feature(subject: 'Gipfeli app')
      task = board.task(parent: feature, iteration: 1, team: 'Alpha', assignee: anna, estimate: 8)
      PiBoardCapacity.create!(user: anna, version: board.version(1), days: 2)
      open_board(board)

      assert_load lane_cell(anna, board.version(1)), '1 / 2 d'
      assert_load lane_cell(anna, board.version(2)), '0 d' # without a capacity and work only the load
      assert_load team_header(board, 1), '1 / 2 d'
      assert_no_selector '.pi-cell__load--over'

      drag(task, "#{lane_cell(anna, board.version(2))} .pi-cell__cards")
      assert_load lane_cell(anna, board.version(1)), '0 / 2 d'
      assert_load lane_cell(anna, board.version(2)), '1 / ? d'

      card(task).find('.pi-card__subject').click
      fill_in 'pi-panel-estimate', with: '3'
      click_button 'Save'
      assert_load lane_cell(anna, board.version(2)), '3 / ? d'

      find("#{lane_cell(anna, board.version(1))} .pi-cell__add-task").click
      within('#pi-board-cell-task') do
        select "##{feature.id} Gipfeli app", from: 'pi-cell-task-feature'
        fill_in 'pi-cell-task-subject', with: 'Fill the shelves'
        fill_in 'pi-cell-task-days', with: '2.5'
        click_button 'Create task'
      end
      assert_selector "#{lane_cell(anna, board.version(1))} .pi-cell__load.pi-cell__load--over", text: %r{\A2\.5 / 2 d}
      assert_selector "#{team_header(board, 1)} .pi-cell__load.pi-cell__load--over", text: %r{\A2\.5 / 2 d}
      assert_no_selector "#{lane_cell(anna, board.version(2))} .pi-cell__load--over"
      assert_equal 'rgb(253, 232, 230)',
                   evaluate_script("getComputedStyle(document.querySelector(\"#{lane_cell(anna, board.version(1))} .pi-cell__load\")).backgroundColor")
    end
  end

  # The board is open all the time. The first capacity of the PI, Ben's, marks Anna's work, and with the last one the
  # marks are gone. No change log tells of a capacity, so without the stub the board would show it some seconds later.
  def test_work_without_a_capacity_is_marked_until_it_is_moved_or_a_capacity_is_entered
    stub_const(PiBoardState, :CHECK_AFTER, 0.seconds) do
      with_people_board(%w[Alpha Alpha]) do |board, anna, ben|
        task = board.task(iteration: 1, team: 'Alpha', assignee: anna, estimate: 8)
        board.task(iteration: 2, team: 'Alpha', assignee: anna)
        open_board(board)
        first, second = [1, 2].map { |number| lane_cell(anna, board.version(number)) }
        find_by_id('pi-board-findings').click
        assert_marked({})
        assert_load first, '1 d'

        capacity(board, ben, 1, 5)
        assert_marked first => '1 / ? d', second => '0 / ? d 1 unestimated'
        assert_load team_header(board, 1), '1 / 5 d'

        drag(task, "#{second} .pi-cell__cards")
        assert_marked second => '1 / ? d 1 unestimated'
        capacity(board, anna, 2, 2)
        assert_marked({})
        assert_load second, '1 / 2 d'

        drag(task, "#{first} .pi-cell__cards")
        assert_marked first => '1 / ? d'
        PiBoardCapacity.where(user: [anna, ben]).destroy_all
        find('.pi-board-refresh').click
        assert_marked({})
        assert_load first, '1 d'
      end
    end
  end

  def capacity(board, person, number, days)
    PiBoardCapacity.create!(user: person, version: board.version(number), days: days)
    find('.pi-board-refresh').click
  end

  # These cells and no others, { cell => load }, and as many findings of the plan check.
  def assert_marked(loads)
    loads.each { |cell, text| assert_selector "#{cell} .pi-cell__load--unset[title='#{I18n.t(:text_pi_board_capacity_unset)}']", exact_text: text }
    assert_selector '.pi-cell__load--unset', count: loads.size
    assert_selector '#pi-board-plan-check li', text: '/ ? d', count: loads.size, visible: :all
  end

  # An absence is added from the person's lane, drawn as a bar at its dates and takes its working days
  # off the capacity; its bar changes its dates. It is never a card and is deleted in Redmine.
  def test_an_absence_is_added_from_a_lane_drawn_at_its_dates_and_moved_from_its_bar
    with_people_board do |board, anna|
      PiBoardCapacity.create!(user: anna, version: board.version(1), days: 5)
      open_board(board)
      assert_load lane_cell(anna, board.version(1)), '0 / 5 d'

      find(".pi-lane__absence[data-user-id='#{anna.id}']").click
      within('#pi-board-absence') do
        assert_selector '.pi-absence-form__title', text: "Absence of #{anna.name}"
        find('input[name=start_date]').set(Date.new(2026, 11, 9))
        find('input[name=due_date]').set(Date.new(2026, 11, 10))
        click_button 'Save'
      end

      # The iteration runs 12 days from 2 November: the absence is on days 8 and 9, 2 of 10 working days.
      assert_selector "#{lane_cell(anna, board.version(1))} .pi-absence[style*='left: 58.33%'][style*='width: 16.67%']"
      assert_load lane_cell(anna, board.version(1)), '0 / 4 d'
      absence = Issue.find_by!(tracker_id: 3, assigned_to_id: anna.id)
      assert_equal [Date.new(2026, 11, 9), Date.new(2026, 11, 10), User.find(1)], [absence.start_date, absence.due_date, absence.author]
      assert_no_selector ".pi-card[data-issue-id='#{absence.id}']"

      find("#{lane_cell(anna, board.version(1))} .pi-absence").click
      within('#pi-board-absence') do
        assert_selector ".pi-absence-form__issue[href$='/issues/#{absence.id}']", text: 'Open in Redmine'
        assert_no_button 'Delete'
        find('input[name=start_date]').set(Date.new(2026, 11, 2))
        find('input[name=due_date]').set(Date.new(2026, 11, 6))
        click_button 'Save'
      end

      assert_selector "#{lane_cell(anna, board.version(1))} .pi-absence[style*='left: 0%'][style*='width: 41.67%']"
      assert_load lane_cell(anna, board.version(1)), '0 / 2.5 d'
      assert_equal [Date.new(2026, 11, 2), Date.new(2026, 11, 6)], absence.reload.then { |a| [a.start_date, a.due_date] }
      assert_equal User.find(1), absence.journals.last.user
    end
  end

  # In the teams view a team's cell shows its load against the sum of its people's capacities, and
  # every iteration lists its public holidays.
  def test_a_team_row_shows_load_and_capacity_and_an_iteration_its_holidays
    with_people_board(%w[Alpha Alpha], 'holidays_enabled' => '1', 'holidays' => '11-11 Founding Day') do |board, anna, ben|
      PiBoardCapacity.create!(user: anna, version: board.version(1), days: 1)
      PiBoardCapacity.create!(user: ben, version: board.version(1), days: 0.5)
      board.task(iteration: 1, team: 'Alpha', estimate: 16)
      open_board(board, lanes: 'teams')

      assert_selector "#{cell('Alpha', board.version(1))} .pi-cell__load.pi-cell__load--over", text: %r{\A2 / 1\.5 d}
      assert_selector ".pi-board__header[data-iteration-id='#{board.version(1).id}'] .pi-board__holiday",
                      text: '11/11/2026 Founding Day'
      assert_no_selector ".pi-board__header[data-iteration-id='#{board.version(2).id}'] .pi-board__holiday"
    end
  end

  # "Copy from" the previous PI and "Fill row" only fill empty fields; nothing is saved before "Save".
  def test_copy_from_the_previous_pi_and_fill_row_fill_only_empty_fields_until_save
    with_people_board(%w[Alpha Alpha Alpha]) do |board, anna, ben, carl|
      pi3 = { 1 => Version.create!(project: board.project, name: '2026-PI3-I1', effective_date: Date.new(2026, 10, 16)),
              2 => Version.create!(project: board.project, name: '2026-PI3-I2', effective_date: Date.new(2026, 10, 30)) }
      { [anna, 1] => 6, [anna, 2] => 7, [ben, 1] => 4, [ben, 2] => 5 }.each do |(user, number), days|
        PiBoardCapacity.create!(user: user, version: pi3[number], days: days)
      end
      PiBoardCapacity.create!(user: ben, version: board.version(2), days: 2)
      open_board(board)
      visit "/projects/#{board.project.identifier}/program_board/capacity?pi=#{PiBoardBacklogBoard::PI}"
      field = ->(user, number) { find_field("pi_board_capacity_#{user.id}_#{board.version(number).id}") }
      values = -> { [anna, ben, carl].map { |user| [field.call(user, 1).value, field.call(user, 2).value] } }

      click_button 'Copy from 2026-PI3'
      assert_equal [%w[6 7], %w[4 2], ['', '']], values.call
      field.call(carl, 1).fill_in with: '3'
      [ben, carl].each { |user| find("tr.pi-capacity__person[data-user-id='#{user.id}'] .pi-capacity__fill-row").click }
      assert_equal [%w[6 7], %w[4 2], %w[3 3]], values.call
      assert_equal [[ben.id, 2.0]], PiBoardCapacity.where(version: [board.version(1), board.version(2)]).map { |c| [c.user_id, c.days.to_f] }

      click_button 'Save'
      assert_selector '#flash_notice'
      saved = PiBoardCapacity.where(version: [board.version(1), board.version(2)])
                             .to_h { |c| [[c.user_id, c.version_id == board.version(1).id ? 1 : 2], c.days.to_f] }
      assert_equal({ [anna.id, 1] => 6.0, [anna.id, 2] => 7.0, [ben.id, 1] => 4.0, [ben.id, 2] => 2.0,
                     [carl.id, 1] => 3.0, [carl.id, 2] => 3.0 }, saved)
    end
  end

  # An estimate is typed with or without the zero and with either decimal mark, and shows as typed on
  # the card, in the panel, in the load and in the breakdown, also after a reload.
  def test_an_estimate_shows_as_it_was_typed_everywhere_also_after_a_reload
    with_people_board do |board, anna|
      feature = board.feature(subject: 'Gipfeli app')
      tasks = Array.new(4) { board.task(parent: feature, iteration: 1, team: 'Alpha', assignee: anna, estimate: 8) }
      open_board(board)

      tasks.zip(['.5', ',5', '0.9', '0.33']).each do |task, typed|
        card(task).find('.pi-card__subject').click
        assert_selector ".pi-card-panel[data-issue-id='#{task.id}']"
        fill_in 'pi-panel-estimate', with: typed
        click_button 'Save'
        assert_selector '.pi-card-panel__message.notice'
      end

      2.times do
        tasks.zip(%w[0.5 0.5 0.9 0.33]).each do |task, shown|
          assert_equal "#{shown} d", card(task).find('.pi-card__estimate').text
          card(task).find('.pi-card__subject').click
          assert_selector ".pi-card-panel[data-issue-id='#{task.id}']"
          assert_equal shown, find('#pi-panel-estimate').value
        end
        assert_load lane_cell(anna, board.version(1)), '2.23 d'
        open_board(board)
      end

      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click
      find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
      within('#pi-board-breakdown') { assert_text '2.23 d' }
    end
  end

  # A number field of the browser would drop the comma and save 5 days.
  def test_a_capacity_is_typed_without_the_zero_and_with_a_comma
    with_people_board do |board, anna|
      open_board(board)
      find('summary', text: 'More').click
      click_link 'Capacity'
      fill_in "pi_board_capacity_#{anna.id}_#{board.version(1).id}", with: ',5'
      fill_in "pi_board_capacity_#{anna.id}_#{board.version(2).id}", with: '.5'
      click_button 'Save'

      assert_selector '#flash_notice'
      assert_equal [0.5, 0.5], PiBoardCapacity.where(user: anna).pluck(:days)
    end
  end
end
