# frozen_string_literal: true

# Demo data for the program board: the fictional company "Teigware AG" plans its
# bakery app "Gipfeli Go" with two teams. One PI has just ended with three
# spillovers, and the next one starts this week and is ready for PI Planning:
# seven PI-Features with their stories, a few planned and most in the PI
# backlog, with dependencies (one of them in the wrong order), capacities,
# absences and releases. All names are made up.
#
# It needs an empty Redmine (migrated, without default data) with the plugin
# installed, such as the one "docker compose up -d" starts (compose.yaml):
#
#   docker compose exec -u redmine redmine bin/rails runner plugins/redmine_pi_board/demo/gipfeli_go.rb
#
# Every user it creates has the password "demodemo" (or DEMO_PASSWORD), so it
# is for a Redmine on your own computer only. Log in as rthalmann to plan, as
# ngerber to see a developer's board, or as viewer to see it read-only.
class PiBoardDemo
  PASSWORD = ENV.fetch('DEMO_PASSWORD', 'demodemo')
  TEAMS = ['Team Zopf', 'Team Brezel'].freeze
  # name => closed
  STATUSES = { 'New' => false, 'In progress' => false, 'In review' => false, 'Done' => true, 'Rejected' => true }.freeze
  TASK_TRACKERS = %w[Story Bug Spike].freeze
  ISSUES = [:view_issues, :add_issues, :edit_issues, :add_issue_notes, :manage_issue_relations, :manage_subtasks,
            :view_time_entries, :log_time].freeze
  ROLES = { 'Planner' => ISSUES + [:view_program_board, :edit_program_board, :manage_capacity, :manage_versions],
            'Developer' => ISSUES + [:view_program_board, :edit_program_board],
            'Viewer' => [:view_issues, :view_program_board] }.freeze
  # login => [first name, last name, team, role]
  PEOPLE = {
    'rthalmann' => ['Rolf', 'Thalmann', nil, 'Planner'], 'lbrunner' => ['Lea', 'Brunner', 'Team Zopf', 'Planner'],
    'shuber' => ['Sara', 'Huber', 'Team Brezel', 'Planner'], 'ngerber' => ['Noah', 'Gerber', 'Team Zopf', 'Developer'],
    'mschneider' => ['Mia', 'Schneider', 'Team Zopf', 'Developer'], 'lbaumann' => ['Luca', 'Baumann', 'Team Zopf', 'Developer'],
    'jwidmer' => ['Jonas', 'Widmer', 'Team Brezel', 'Developer'], 'esteiner' => ['Elena', 'Steiner', 'Team Brezel', 'Developer'],
    'nfischer' => ['Nico', 'Fischer', 'Team Brezel', 'Developer'], 'viewer' => ['Vera', 'Viewer', nil, 'Viewer']
  }.freeze
  DEVELOPERS = %w[ngerber mschneider lbaumann jwidmer esteiner nfischer].freeze
  # The PI-Features of the new PI in the order of its backlog: [subject, days, priority, description].
  FEATURES = [
    ['Pre-order for pickup with time slot', 15, 'High', 'Order in the app, pick up at a chosen time.'],
    ['Daily assortment and opening hours', 8, 'High', 'Show what each bakery has today and when it is open.'],
    ['Bakery admin: products and daily stock', 9, 'High', 'Bakeries maintain their products and stock.'],
    ['Push notification "your Gipfeli is ready"', 6, 'Normal', 'Tell customers when their order is ready.'],
    ['Allergen and dietary filters', 5, 'Normal', 'Filter for vegan and gluten-free products, show allergens.'],
    ['Digital stamp card', 8, 'Normal', 'Every 10th Gipfeli is free.'],
    ['Bike courier delivery', 20, 'Low', 'Candidate feature: deliver orders by bike courier.']
  ].freeze
  # The stories of the new PI: [feature, subject, team, login, hours, iteration (nil: PI backlog), tracker].
  STORIES = [
    [0, 'API: pickup time slots per bakery', 1, 'nfischer', 20, 2, 'Story'],
    [0, 'API: create and cancel pre-orders', 1, 'jwidmer', 24, 2, 'Story'],
    [0, 'App: choose a pickup slot at checkout', 0, 'ngerber', 20, nil, 'Story'],
    [0, 'App: my orders with cancel button', 0, 'mschneider', 12, nil, 'Story'],
    [0, 'Rate-limit the order endpoint', 1, 'esteiner', 6, 2, 'Story'],
    [1, 'API: daily assortment per bakery', 1, 'jwidmer', 16, 2, 'Story'],
    [1, "App: show today's assortment", 0, 'ngerber', 24, 1, 'Story'],
    [1, 'API: opening hours including holidays', 1, 'esteiner', 12, nil, 'Story'],
    [1, 'App: opening hours on the bakery page', 0, 'mschneider', 8, nil, 'Story'],
    [1, 'Assortment list flickers on pull-to-refresh', 0, 'lbaumann', 4, 1, 'Bug'],
    [2, 'Admin: maintain products and prices', 1, 'esteiner', 20, 1, 'Story'],
    [2, 'Admin: daily stock per product', 1, 'nfischer', 16, 1, 'Story'],
    [2, 'App: "sold out" badge', 0, 'mschneider', 6, nil, 'Story'],
    [2, 'Admin login times out after 5 minutes', 1, 'jwidmer', 4, 2, 'Bug'],
    [3, 'Notification service for push messages', 1, 'nfischer', 16, nil, 'Story'],
    [3, 'App: register the device for push', 0, 'lbaumann', 8, nil, 'Story'],
    [3, 'App: "ready for pickup" push and banner', 0, 'mschneider', 12, nil, 'Story'],
    [3, 'Spike: push providers that run on premises', 1, 'nfischer', 8, nil, 'Spike'],
    [4, 'API: allergens and labels on products', 1, 'jwidmer', 12, 2, 'Story'],
    [4, 'App: vegan and gluten-free filter', 0, 'lbaumann', 12, nil, 'Story'],
    [4, 'App: allergen details on the product page', 0, nil, 8, nil, 'Story'],
    [5, 'API: stamp card and redemption', 1, 'nfischer', 16, nil, 'Story'],
    [5, 'App: stamp card with 10 stamps', 0, 'ngerber', 16, nil, 'Story'],
    [5, 'App: redeem a free Gipfeli at the counter (QR code)', 0, 'lbaumann', nil, nil, 'Story'],
    [6, 'API: delivery zones by postcode', 1, 'nfischer', 16, nil, 'Story'],
    [6, 'App: choose delivery instead of pickup', 0, 'ngerber', 20, nil, 'Story']
  ].freeze
  # A story waits for another one: [predecessor, successor]. The second pair is planned in the wrong order.
  DEPENDENCIES = [['API: pickup time slots per bakery', 'App: choose a pickup slot at checkout'],
                  ['API: daily assortment per bakery', "App: show today's assortment"],
                  ['API: create and cancel pre-orders', 'App: my orders with cancel button'],
                  ['Notification service for push messages', 'App: "ready for pickup" push and banner']].freeze
  # The PI that has ended: [subject, team, login, hours, remaining hours, iteration, status].
  ENDED = [
    ['App: product list with pictures', 0, 'ngerber', 16, 0, 1, 'Done'],
    ['API: products and categories', 1, 'jwidmer', 20, 0, 1, 'Done'],
    ['App: product detail page', 0, 'mschneider', 12, 0, 2, 'Done'],
    ['API: customer sign-up', 1, 'esteiner', 16, 0, 3, 'Done'],
    ['App: sign-up and login screens', 0, 'lbaumann', 20, 0, 4, 'Done'],
    ['API: login with e-mail magic link', 1, 'jwidmer', 16, 6, 5, 'In progress'],
    ['App: offline cache for the catalogue', 0, 'ngerber', 12, 5, 5, 'In review'],
    ['Password reset mail lands in spam', 1, 'esteiner', 4, 2, 5, 'In progress']
  ].freeze
  # Absences in the new PI: [login, first day, last day] as days after its start.
  ABSENCES = [['ngerber', 7, 11], ['jwidmer', 24, 29], ['lbaumann', 42, 51]].freeze

  def load
    # The official image logs to the terminal: without this, the result below scrolls away under
    # a line for every job that Redmine queues while the issues are created.
    Rails.logger.level = :warn
    abort 'Install the redmine_pi_board plugin first.' unless defined?(PiBoardCapacity)
    abort 'This Redmine already has trackers, statuses or projects. The demo data needs an empty one.' if Tracker.exists? || IssueStatus.exists? || Project.exists?

    ActiveRecord::Base.transaction do
      Mailer.with_deliveries(false) do
        User.current = User.find_by!(admin: true)
        configure
        create_people
        create_calendar
        create_work
        create_capacities_and_absences
        close_the_ended_pi
        save_settings
      end
    end
    puts "Loaded: #{Issue.count} issues for #{User.where(type: 'User').count - 1} people in #{pi}. " \
         "Log in as rthalmann, password #{PASSWORD}, and open the project Gipfeli Go, Program board."
  end

  private

  # The Monday of this week starts the new PI; the PI before it has just ended.
  def start = @start ||= Date.current.beginning_of_week
  def pi = pi_name(start)
  def ended_pi = pi_name(start - 70)

  # Five iterations of two weeks make a PI of ten weeks: "2026-PI5".
  def pi_name(date)
    "#{date.year}-PI#{((date.yday - 1) / 70) + 1}"
  end

  # --- Redmine's configuration, as plain as it can be ---------------------------

  def configure
    %w[Low Normal High].each_with_index { |name, i| IssuePriority.create!(name: name, position: i + 1, is_default: name == 'Normal') }
    TimeEntryActivity.create!(name: 'Development')
    @statuses = STATUSES.to_h { |name, closed| [name, IssueStatus.create!(name: name, is_closed: closed)] }
    @trackers = (['PI Feature'] + TASK_TRACKERS + ['Absence']).index_with do |name|
      Tracker.create!(name: name, default_status: @statuses['New'])
    end
    @roles = ROLES.to_h { |name, permissions| [name, Role.create!(name: name, permissions: permissions, issues_visibility: 'all')] }
    allow_every_status_change
    create_fields
  end

  def allow_every_status_change
    statuses = @statuses.values.map(&:id)
    rows = @trackers.values.product(@roles.values, [0] + statuses, statuses).filter_map do |tracker, role, from, to|
      next if from == to

      { type: 'WorkflowTransition', tracker_id: tracker.id, role_id: role.id, old_status_id: from, new_status_id: to,
        author: false, assignee: false }
    end
    WorkflowRule.insert_all!(rows)
  end

  # The fields the board is configured with (see #save_settings).
  def create_fields
    tasks = @trackers.values_at(*TASK_TRACKERS)
    feature = @trackers['PI Feature']
    field = ->(name, format, trackers, **more) { IssueCustomField.create!(name: name, field_format: format, is_for_all: true, trackers: trackers, **more) }
    @fields = {
      team: field.call('Team', 'list', tasks, possible_values: TEAMS, is_filter: true),
      pi: field.call('PI', 'string', [feature], is_filter: true),
      remaining: field.call('Remaining estimate', 'float', tasks, description: 'Remaining work in hours'),
      rank: field.call('Rank', 'float', tasks + [feature], description: 'Order on the program board, set by drag and drop'),
      overlap: field.call('May overlap', 'bool', tasks, description: 'The task may run on into the next iteration'),
      person_team: UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: TEAMS, multiple: false),
      version_type: VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: %w[Iteration Release])
    }
  end

  # --- The company ---------------------------------------------------------------

  def create_people
    @project = Project.create!(name: 'Gipfeli Go', identifier: 'gipfeli-go', is_public: false,
                               trackers: @trackers.values_at('PI Feature', *TASK_TRACKERS),
                               enabled_module_names: %w[issue_tracking time_tracking program_board])
    @absences = Project.create!(name: 'Absences', identifier: 'absences', is_public: false,
                                trackers: [@trackers['Absence']], enabled_module_names: %w[issue_tracking])
    @users = PEOPLE.to_h do |login, (first, last, team, role)|
      user = User.new(firstname: first, lastname: last, mail: "#{login}@teigware.example", language: 'en', mail_notification: 'none')
      user.login = login
      user.password = user.password_confirmation = PASSWORD
      user.custom_field_values = { @fields[:person_team].id.to_s => team } if team
      user.save!
      Member.create!(project: @project, user: user, roles: [@roles.fetch(role)])
      Member.create!(project: @absences, user: user, roles: [@roles['Developer']]) unless role == 'Viewer'
      [login, user]
    end
  end

  # Iterations are versions named "<PI>-I<number>", due on the Friday of their second week.
  def create_calendar
    @iterations = [ended_pi, pi].each_with_index.to_h do |name, index|
      first_day = start - (index.zero? ? 70 : 0)
      [name, (1..5).map { |number| version("#{name}-I#{number}", first_day + (14 * number) - 3, 'Iteration') }]
    end
    { '1.5.0' => 18, '1.5.1' => 39, '2.0.0' => 66 }.each { |number, day| version("Gipfeli Go #{number}", start + day, 'Release') }
  end

  def version(name, due, type)
    Version.create!(project: @project, name: name, effective_date: due,
                    custom_field_values: { @fields[:version_type].id.to_s => type })
  end

  # --- The work ------------------------------------------------------------------

  def create_work
    catalogue = feature('Online product catalogue and customer accounts', 22, 'Normal', 'Browse the products and log in.', ended_pi, nil)
    ENDED.each do |subject, team, login, hours, remaining, iteration, status|
      story(catalogue, subject, 'Story', team: team, login: login, hours: hours, remaining: remaining,
                                         version: @iterations[ended_pi][iteration - 1], status: status)
    end
    features = FEATURES.each_with_index.map { |(subject, days, priority, text), i| feature(subject, days, priority, text, pi, (i + 1) * 1000) }
    stories = STORIES.to_h do |index, subject, team, login, hours, iteration, tracker|
      [subject, story(features[index], subject, tracker, team: team, login: login, hours: hours, remaining: hours,
                                                         version: iteration && @iterations[pi][iteration - 1])]
    end
    DEPENDENCIES.each { |first, second| IssueRelation.create!(issue_from: stories.fetch(first), issue_to: stories.fetch(second), relation_type: 'precedes') }
  end

  def feature(subject, days, priority, description, pi_name, rank)
    Issue.create!(project: @project, tracker: @trackers['PI Feature'], subject: subject, description: description,
                  author: @users['rthalmann'], priority: IssuePriority.find_by!(name: priority), estimated_hours: days * 8,
                  custom_field_values: { @fields[:pi].id.to_s => pi_name, @fields[:rank].id.to_s => rank.to_s })
  end

  def story(feature, subject, tracker, team:, login:, hours:, remaining:, version:, status: 'New')
    Issue.create!(project: @project, tracker: @trackers.fetch(tracker), subject: subject, author: @users['lbrunner'],
                  parent_issue_id: feature.id, assigned_to: @users[login], estimated_hours: hours, fixed_version: version,
                  status: @statuses.fetch(status),
                  custom_field_values: { @fields[:team].id.to_s => TEAMS[team], @fields[:remaining].id.to_s => remaining.to_s })
  end

  # Eight of the ten working days of an iteration, half of that in the fourth one; a few absences.
  def create_capacities_and_absences
    @iterations[pi].each_with_index do |iteration, index|
      DEVELOPERS.each { |login| PiBoardCapacity.create!(user: @users[login], version: iteration, days: index == 3 ? 4 : 8) }
    end
    ABSENCES.each do |login, first, last|
      person = @users[login]
      Issue.create!(project: @absences, tracker: @trackers['Absence'], subject: "Absence: #{person.name}", author: person,
                    assigned_to: person, start_date: start + first, due_date: start + last)
    end
  end

  # Past iterations are closed, the last one locked: its spillovers stay in it until they are carried over.
  def close_the_ended_pi
    *past, last = @iterations[ended_pi]
    past.each { |iteration| iteration.update!(status: 'closed') }
    last.update!(status: 'locked')
  end

  def save_settings
    tracker_roles = TASK_TRACKERS.to_h { |name| [@trackers[name].id.to_s, 'task'] }
                                 .merge(@trackers['PI Feature'].id.to_s => 'feature', @trackers['Absence'].id.to_s => 'absence')
    Setting.plugin_redmine_pi_board = Setting.plugin_redmine_pi_board.to_h.merge(
      'tracker_roles' => tracker_roles, 'team_field_id' => @fields[:team].id.to_s,
      'person_team_field_id' => @fields[:person_team].id.to_s, 'pi_field_id' => @fields[:pi].id.to_s,
      'remaining_estimate_field_id' => @fields[:remaining].id.to_s, 'rank_field_id' => @fields[:rank].id.to_s,
      'overlap_field_id' => @fields[:overlap].id.to_s, 'absence_project_id' => @absences.id.to_s,
      'release_type_field_id' => @fields[:version_type].id.to_s, 'release_types' => ['Release'],
      'pi_start_dates' => { ended_pi => (start - 70).iso8601, pi => start.iso8601 }, 'refresh_interval' => '5'
    )
  end
end

PiBoardDemo.new.load
