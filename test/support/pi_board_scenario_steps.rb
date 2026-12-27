# frozen_string_literal: true

# What the scenarios in test/system/scenarios share: the people of the train with the permissions of
# their role, the cells of the board, and what Redmine itself shows for an issue afterwards.
module PiBoardScenarioSteps
  VIEW = [:view_issues, :view_program_board].freeze
  PLAN = (VIEW + [:add_issues, :edit_issues, :manage_subtasks, :manage_issue_relations, :edit_program_board]).freeze
  # The roles of the backlog ("Roles") and someone who only looks, each with the board's permissions and
  # Redmine's for the changes the role makes.
  ROLES = {
    'Release Train Engineer' => VIEW + [:edit_issues, :manage_issue_relations, :edit_program_board],
    'Product Manager' => VIEW + [:add_issues, :edit_issues, :edit_program_board],
    'Product Owner' => PLAN,
    'Scrum Master' => PLAN + [:manage_capacity],
    'Team member' => PLAN,
    'Stakeholder' => VIEW
  }.freeze

  # A member of the board's project in the role, named "First Last". Every role has the workflow of
  # Redmine's manager, so that the statuses Redmine offers are the same for everyone.
  def person(board, name, role)
    firstname, lastname = name.split
    user = User.generate!(firstname: firstname, lastname: lastname)
    @scenario_roles ||= {}
    @scenario_roles[role] ||= Role.generate!(name: role, permissions: ROLES.fetch(role)).tap { |r| r.copy_workflow_rules(Role.find(1)) }
    User.add_to_project(user, board.project, @scenario_roles[role])
    user
  end

  # The board's settings with a "Remaining estimate" field (hours, like Redmine's estimated time) and
  # these settings more; yields the field.
  def with_remaining_estimate(board, extra = {})
    field = IssueCustomField.create!(name: 'Remaining estimate', field_format: 'float', is_for_all: true,
                                     trackers: board.project.trackers)
    with_board_settings(board, { 'remaining_estimate_field_id' => field.id.to_s }.merge(extra)) { yield field }
  end

  def card_in(team, version, task) = "#{cell(team, version)} .pi-card[data-issue-id='#{task.id}']"

  # Drags a card of the board onto a cell and waits until it is saved there.
  def move(task, to:)
    drag(task, to)
    assert_selector "#{to} .pi-card[data-issue-id='#{task.id}']"
    assert_no_selector '.pi-card--saving'
    wait_for_current_board
  end

  # Waits until the board has refreshed after a change: every card knows the current version of its
  # issue, as a person's next move on the board would start from.
  def wait_for_current_board
    current = wait_for do
      cards = evaluate_script("[...document.querySelectorAll('#pi-board .pi-card')].map((c) => [c.dataset.issueId, c.dataset.lockVersion])")
      cards.all? { |id, version| PiBoardVersion.of(PiBoardVersion.with(Issue).find(id)) == version }
    end
    assert current, 'the board shows the current version of every card'
  end

  def open_in_redmine(issue)
    visit "/issues/#{issue.id}"
    assert_selector '#content h2', text: "##{issue.id}"
  end

  # Opens the issue in Redmine and checks the fields its page shows, by their label: "Status", "Assignee",
  # "Target version", "Estimated time" as Redmine writes it ("16:00 h"), or a custom field by its name.
  def assert_redmine_shows(issue, **fields)
    open_in_redmine(issue)
    fields.each do |label, value|
      assert_selector '#content .issue .attributes .attribute', text: /\A#{Regexp.escape(label)}:\s*#{Regexp.escape(value)}\z/
    end
  end

  # On the issue page that is open: the issue is a subtask of the parent, and the user added it.
  def assert_subtask_of(parent) = assert_selector('#content .issue .subject p a', text: "##{parent.id}")

  def assert_added_by(user) = assert_selector('#content .issue .author', text: "Added by #{user.name}")

  # On the issue page that is open: the history has these changes in entries by the user, each the
  # whole line of the entry or a pattern for it.
  def assert_changed_by(user, *changes)
    assert_selector '#history .journal .journal-info', text: user.name
    entries = all('#history .journal').select { |entry| entry.has_css?('.journal-info', text: user.name, wait: 0) }
    details = entries.flat_map { |entry| entry.all('.journal-details li', wait: 0).map(&:text) }
    changes.each { |change| assert_not_empty details.grep(change), "#{change.inspect} is a change by #{user.name}, who made: #{details}" }
  end

  def assert_no_change_by(user)
    assert_no_selector '#history .journal .journal-info', text: user.name
  end
end
