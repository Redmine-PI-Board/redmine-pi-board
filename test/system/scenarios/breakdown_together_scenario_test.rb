# frozen_string_literal: true

require_relative '../../support/pi_board_system_case'
require_relative '../../support/pi_board_people_support'
require_relative '../../support/pi_board_scenario_steps'

# A team breaks one PI-Feature down together in PI Planning: five developers, each in a browser of their own, add
# tasks and give them a person and an iteration as fast as they can, without waiting for anything to be saved and
# while the changes of the others arrive. Every task and every value is in Redmine afterwards.
class BreakdownTogetherScenarioTest < PiBoardSystemCase
  include PiBoardPeopleSupport

  TEAMS = %w[Alpha Alpha Alpha Beta Beta].freeze # of the five people
  TASKS = 3 # of each person

  # What a person does in the page: adds the tasks one right after the other, then gives each a person and an iteration
  # as soon as it is in the list.
  WORK = <<~JS
    const [names, person, iteration] = arguments;
    const rowOf = (name) => [...document.querySelectorAll('.pi-breakdown__row[data-task-id]')]
      .find((row) => row.textContent.includes(name) && row.querySelector('.pi-breakdown__assign'));
    const choose = (list, value) => {
      list.value = value;
      if (list.value !== value) { throw new Error(`${list.id} does not offer ${value}`); }
      list.dispatchEvent(new Event('change', { bubbles: true }));
    };
    const { elements } = document.querySelector('.pi-breakdown__form');
    names.forEach((name) => {
      elements.subject.value = name;
      elements.days.value = '1';
      elements.subject.form.requestSubmit();
    });
    const waiting = new Set(names);
    const timer = setInterval(() => {
      waiting.forEach((name) => {
        const row = rowOf(name);
        if (!row) { return; }
        waiting.delete(name);
        choose(row.querySelector('[name=assignee_id]'), person);
        choose(row.querySelector('[name=iteration_id]'), iteration);
      });
      if (waiting.size === 0) { clearInterval(timer); window.workDone = true; }
    }, 20);
  JS

  def test_five_people_break_one_feature_down_at_the_same_time_and_nothing_is_lost
    with_backlog_board do |board|
      with_people(board, *TEAMS, extra: { 'refresh_interval' => '2' }) do |*people|
        # Given a PI-Feature without tasks, and five developers who have its breakdown open
        Role.find(1).add_permission!(*PiBoardScenarioSteps::PLAN) # the role of these people
        feature = board.feature(subject: 'Bake pizza')
        people.each { |user| as(user) { open_breakdown(board, feature, user) } }

        # When all of them add their tasks and plan them at the same time, every other person for the second iteration
        plan = people.each_with_index.to_h { |user, i| [user, board.version((i % 2) + 1)] }
        plan.each { |user, iteration| as(user) { execute_script(WORK, names(user), user.id.to_s, iteration.id.to_s) } }

        # Then everyone's breakdown says that everything is saved, and shows the tasks of all
        people.each { |user| as(user) { assert_all_saved_and_shown(people.size * TASKS) } }
        # And Redmine has every task with its person, its iteration and its estimate
        expected = plan.flat_map { |user, iteration| names(user).map { |name| [name, user.id, iteration.id, 8.0] } }
        assert_equal expected.sort, Issue.where(parent_id: feature.id)
                                         .pluck(:subject, :assigned_to_id, :fixed_version_id, :estimated_hours).sort
      end
    end
  end

  private

  def as(user, &) = using_session(user.login, &)

  def names(user) = Array.new(TASKS) { |i| "Task #{i + 1} of #{user.name}" }

  def open_breakdown(board, feature, user)
    open_board(board, user: user)
    find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__select").click
    find(".pi-feature[data-feature-id='#{feature.id}'] .pi-feature__breakdown").click
    assert_selector '#pi-board-breakdown[open] .pi-breakdown__form'
  end

  def assert_all_saved_and_shown(count)
    assert wait_for { evaluate_script('window.workDone') }, 'the page could not do all of the work'
    assert_selector '#pi-board-breakdown .pi-save-state', text: I18n.t(:label_pi_board_saved)
    assert_selector '.pi-breakdown__row[data-task-id]', count: count
    assert_no_selector '.pi-breakdown__message', visible: true
  end
end
