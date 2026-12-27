# frozen_string_literal: true

# Loaded by the rake tasks in lib/tasks/pi_board_load_test.rake and by its test,
# not by Redmine: it lives here and not in lib/, which Redmine loads at every start.
#
# A repeatable board of realistic size for the load test, in a project
# of its own so that no other data is touched. It works with the configured
# settings (team field, PI and iteration fields or versions, rank, estimates)
# through PiBoardContext, so it fits any installation that uses a team field.
#
# Each size is a project with the numbers the board was designed for:
# 25 people, 22 of them in 4 teams of 10, 5, 3 and 4 and 3 without a team.
# - "760":  5 iterations; 14 people with 8 cards and 8 with 5 cards per iteration,
#           the 3 without a team have none (stakeholders): 760 cards.
# - "2250": 6 iterations; all 25 people with 15 cards per iteration: 2,250 cards.
# Every 20th task depends on another one, so the board has dependency lines and
# warnings of all levels.
#
# The people are about to plan the PI, on whatever day it is seeded: it starts in
# about four weeks, the PI before it runs with an open task per person and
# iteration, and there are PI-Features to break down. One private issue makes sure
# that not everybody may see the same, as in most projects.
#
# Seeding a size again replaces it; #remove takes everything away again. Issues
# are created through Redmine (Issue#save), with email notifications switched off.
class PiBoardLoadTestSeed
  # cards: how many a person has per iteration of the PI that is planned. to_break_down: PI-Features without tasks.
  Size = Data.define(:key, :iterations, :cards, :to_break_down)

  # The PI that is planned, and the one that runs until it starts.
  PI = '2027-PI2'
  RUNNING_PI = '2027-PI1'
  RUNNING_ITERATIONS = 5
  TEAMS = { 'Load A' => 10, 'Load B' => 5, 'Load C' => 3, 'Load D' => 4 }.freeze
  PEOPLE = 25 # the people after the teams' members have no team
  SIZES = {
    '760' => Size.new(key: '760', iterations: 5, cards: ->(person) { cards_760(person) }, to_break_down: 40),
    '2250' => Size.new(key: '2250', iterations: 6, cards: ->(_person) { 15 }, to_break_down: 40)
  }.freeze
  # The estimates of the seeded cards in days, drawn evenly.
  CARD_DAYS = [0.5, 1, 1, 2, 2, 3].freeze
  ITERATION_DAYS = 14
  LOGIN_PREFIX = 'pi-load-'
  ROLE_NAME = 'PI board load test'
  PERMISSIONS = [:view_issues, :add_issues, :edit_issues, :manage_issue_relations, :manage_subtasks,
                 :view_program_board, :edit_program_board].freeze

  # At 760 cards the first 14 people have 8 cards per iteration, the next 8 have 5.
  def self.cards_760(person)
    return 8 if person < 14

    person < 22 ? 5 : 0
  end

  # The first day of each PI: the planned one starts three weeks after the next Monday.
  def self.starts
    start = Date.current.next_occurring(:monday) + 21
    { RUNNING_PI => start - (RUNNING_ITERATIONS * ITERATION_DAYS), PI => start }
  end

  def self.identifier(size) = "pi-board-load-#{size.key}"
  def self.logins = Array.new(PEOPLE) { |i| format("#{LOGIN_PREFIX}%02d", i + 1) }

  def initialize(password:, log: $stdout)
    @password = password
    @log = log
    @random = Random.new(1003)
  end

  def seed(size)
    settings = PiBoardSettings.current
    raise 'The load test needs teams in a custom field (setting "Team source").' unless settings.team_source == 'custom_field'

    remove_project(size)
    Mailer.with_deliveries(false) do
      add_team_values(settings)
      add_pi_start_dates
      people = users(settings)
      project = create_project(size, settings, people)
      context = PiBoardContext.new(project)
      tasks = create_cards(context, PI, people, size.cards)
      link_dependencies(tasks)
      create_cards(context, RUNNING_PI, people, ->(person) { size.cards.call(person).clamp(0, 1) })
      create_features(context, PI, 'To break down', size.to_break_down)
      create_issue(project, Tracker.find(settings.feature_tracker_ids.first), 'Private', 'is_private' => '1')
      @log.puts "#{project.identifier}: #{tasks.size} cards in #{context.pi(PI).iterations.size} iterations of #{PI}, #{people.size} people"
      project
    end
  end

  # Takes the load test projects, users and role away again, and the team values
  # and PI start dates the seed added.
  def remove
    SIZES.each_value { |size| remove_project(size) }
    User.where(login: self.class.logins).find_each(&:destroy)
    Role.where(name: ROLE_NAME).find_each(&:destroy)
    settings = PiBoardSettings.current
    [settings.team_field, settings.person_team_field].compact.each do |field|
      field.update!(possible_values: field.possible_values - TEAMS.keys)
    end
    values = Setting.plugin_redmine_pi_board.dup
    values['pi_start_dates'] = (values['pi_start_dates'] || {}).to_h.except(PI, RUNNING_PI)
    Setting.plugin_redmine_pi_board = values
  end

  private

  def remove_project(size)
    Project.find_by(identifier: self.class.identifier(size))&.destroy
  end

  def add_team_values(settings)
    [settings.team_field, settings.person_team_field].compact.each do |field|
      missing = TEAMS.keys - field.possible_values
      field.update!(possible_values: field.possible_values + missing) if missing.any?
    end
  end

  def add_pi_start_dates
    values = Setting.plugin_redmine_pi_board.dup
    values['pi_start_dates'] = (values['pi_start_dates'] || {}).to_h.merge(self.class.starts.transform_values(&:iso8601))
    Setting.plugin_redmine_pi_board = values
  end

  # The 25 people with their team (nil: none); no email, so the test sends none.
  def users(settings)
    teams = TEAMS.flat_map { |team, count| [team] * count }.fill(nil, TEAMS.values.sum...PEOPLE)
    self.class.logins.each_with_index.map do |login, i|
      user = User.find_or_initialize_by(login: login)
      user.assign_attributes(firstname: 'Load', lastname: format('Person %02d', i + 1), mail: "#{login}@example.invalid",
                             status: User::STATUS_ACTIVE, mail_notification: 'none', must_change_passwd: false)
      user.password = user.password_confirmation = @password
      user.custom_field_values = { settings.person_team_field.id.to_s => teams[i].to_s } if settings.person_team_field
      user.save!
      [user, teams[i]]
    end
  end

  def create_project(size, settings, people)
    project = Project.create!(name: "PI board load test #{size.key}", identifier: self.class.identifier(size),
                              is_public: false, enabled_module_names: %w[issue_tracking program_board])
    project.trackers = Tracker.where(id: settings.task_tracker_ids.first(1) + settings.feature_tracker_ids.first(1)).to_a
    issue_fields(settings).each { |field| field.projects << project unless field.is_for_all? || field.projects.include?(project) }
    role = Role.find_or_initialize_by(name: ROLE_NAME)
    role.update!(permissions: PERMISSIONS)
    copy_workflows(role, project.trackers)
    people.map(&:first).each { |user| Member.create!(project: project, principal: user, roles: [role]) }
    create_versions(project, RUNNING_PI, RUNNING_ITERATIONS)
    create_versions(project, PI, size.iterations)
    project
  end

  def create_versions(project, pi, iterations)
    iterations.times do |i|
      Version.create!(project: project, name: "#{pi}-I#{i + 1}", status: 'open',
                      effective_date: self.class.starts[pi] + (ITERATION_DAYS * (i + 1)) - 1)
    end
  end

  # The role works the project's trackers like the people it stands for: it gets the workflow of the role
  # with the most transitions for each tracker. Redmine assigns issues to any assignable role, but plugins
  # such as Additionals assign them only to roles with a workflow for the tracker, if it has one.
  def copy_workflows(role, trackers)
    trackers.each do |tracker|
      next if WorkflowTransition.exists?(role_id: role.id, tracker_id: tracker.id)

      source_id = WorkflowTransition.where(tracker_id: tracker.id).group(:role_id).count.max_by(&:last)&.first
      WorkflowRule.copy(tracker, Role.find(source_id), tracker, role) if source_id
    end
  end

  def issue_fields(settings)
    [settings.team_field, settings.pi_field, settings.pi_year_field, settings.iteration_field, settings.rank_field,
     settings.remaining_estimate_field].compact
  end

  # The tasks of a PI, under PI-Features of the person's team: cards says how many a person has per iteration.
  def create_cards(context, pi_name, people, cards)
    pi = context.pi(pi_name) or raise "PI #{pi_name} not found: does the iteration pattern match #{pi_name}-I1, or the plugin's own calendar have it?"
    features = (TEAMS.keys + [nil]).index_with do |team|
      create_features(context, pi_name, "#{team || 'Shared'} feature", (people.count { |_, t| t == team } * pi.iterations.size / 3) + 1)
    end
    rank = 0
    people.each_with_index.flat_map do |(user, team), person|
      pi.iterations.flat_map do |iteration|
        Array.new(cards.call(person)) do |card|
          create_task(context, features[team].sample(random: @random), "#{user.lastname} #{iteration.name} task #{card + 1}",
                      user, team, iteration, rank += 1000)
        end
      end
    end
  end

  def create_features(context, pi_name, subject, count)
    tracker = Tracker.find(context.settings.feature_tracker_ids.first)
    Array.new(count) { |i| create_issue(context.project, tracker, "#{subject} #{i + 1}", context.pi_attributes(pi_name) || {}) }
  end

  def create_task(context, feature, subject, user, team, iteration, rank)
    attributes = { 'parent_issue_id' => feature.id.to_s, 'assigned_to_id' => user.id.to_s }
                 .merge(context.estimate_attributes(CARD_DAYS.sample(random: @random)))
                 .deep_merge('custom_field_values' => { context.settings.team_field.id.to_s => team.to_s })
                 .deep_merge(context.iteration_attributes(iteration))
                 .deep_merge(context.rank_attributes(rank))
    create_issue(context.project, Tracker.find(context.settings.task_tracker_ids.first), subject, attributes)
  end

  def create_issue(project, tracker, subject, attributes)
    author = User.admin.active.first
    issue = Issue.new(project: project, tracker: tracker, author: author, subject: subject,
                      status: tracker.default_status, priority: IssuePriority.default || IssuePriority.active.first)
    issue.send(:safe_attributes=, attributes.merge('subject' => subject), author)
    issue.save!
    issue
  end

  # Every 20th task precedes a random other task of the PI, unless Redmine refuses
  # the relation (e.g. a cycle).
  def link_dependencies(tasks)
    type = PiBoardSettings.current.dependency_relation_type
    tasks.each_slice(20) do |slice|
      from = slice.first
      to = tasks[@random.rand(tasks.size)]
      next if from == to

      IssueRelation.new(issue_from: from, issue_to: to, relation_type: type).save
    end
  end
end
