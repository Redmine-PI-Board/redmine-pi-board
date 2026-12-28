# frozen_string_literal: true

require_relative '../support/pi_board_audience_support'
require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_state_support'

# People with the same rights share the state of a board (PiBoardStateKey) and are sent its changes together
# (PiBoardAudience). Whoever they are, everyone gets exactly the board a build of their own would show: people with
# random roles in the board's project, in one with absences and in one with predecessors of the cards, and private
# issues among all of them.
class BoardStateSharingTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardAudienceSupport
  include PiBoardBacklogSupport
  include PiBoardDataSupport
  include PiBoardStateSupport

  STEPS = Integer(ENV.fetch('PI_BOARD_SHARING_STEPS', 10))
  VIEWS = [{ lanes: 'teams' }, { lanes: 'teams' }, { lanes: 'people' }, { lanes: 'teams', hide_closed: '1' }].freeze

  # A listening board and what it shows.
  Open = Struct.new(:listener, :params, :shown)

  # A subject that tells whose it is.
  NAME = /\[issue (\d+)\]/

  # More seeds for a longer search: PI_BOARD_SHARING_SEEDS=1..50.
  SEEDS = ENV['PI_BOARD_SHARING_SEEDS'].then { |range| range ? Range.new(*range.split('..').map(&:to_i)).to_a : [1, 2] }
  PERMISSIONS = [:edit_program_board, :edit_issues, :edit_own_issues, :add_issues, :manage_issue_relations].freeze

  def setup
    setup_state_cache
  end

  def teardown
    forget_boards
    teardown_state_cache
  end

  SEEDS.each do |seed|
    define_method(:"test_everyone_gets_their_own_board_seed_#{seed}") do
      with_random_board(Random.new(seed)) do |board, people|
        [{}, { lanes: 'people' }].each do |params|
          shared = people.index_with { |user| board_of(user, board, params) }
          people.each { |user| assert_equal own_build(user, board, params), shared[user], "#{user.login} with #{params}" }
        end
      end
    end

    # While they plan, their rights change too. An open board shows what it was sent, or what it got from one of two
    # Redmine processes when it was told to ask: after each change everybody's is their own again. Nobody is sent a
    # task that Redmine does not show them.
    define_method(:"test_everyone_is_sent_only_what_they_may_see_seed_#{seed}") do
      random = @random = Random.new(seed)
      @other_process = {}
      @sent = 0
      travel_to Time.utc(2026, 11, 13, 9, 0) # the last day of the first iteration
      with_random_board(random) do |board, people|
        open_boards = people.map { |user| open_board(user, board, VIEWS.sample(random: random)) }
        STEPS.times do |step|
          travel 1.second
          before = PiBoardChange.position([board.project.id])
          changes = [(change_rights(people, random) if random.rand(4).zero?), change_plan(people, random)].compact
          next if PiBoardChange.at?(before.number, before.size, [board.project.id]) # nobody hears of it

          tell(board.project)
          open_boards.each { |open| follow(open, board, "seed #{seed}, step #{step}: #{changes.join(', ')}") }
        end
        skip 'nobody was sent anything' if @sent.zero?
      end
    end
  end

  private

  def open_board(user, board, params)
    @request.session[:user_id] = user.id
    Open.new(listening_board(user, board.project, params), params, ask(board, nil, params))
  end

  # One of the two processes answers.
  def ask(board, shown, params)
    @random.rand(2).zero? ? refresh(board, shown, params) : in_another_process(@other_process) { refresh(board, shown, params) }
  end

  # Takes over the messages as pi_board_refresh.js does, and compares the board with one built for its user alone.
  def follow(open, board, step)
    user = User.find(open.listener.current_user.id)
    @request.session[:user_id] = user.id
    open.listener.messages.each do |message|
      assert_empty hidden_from(user, message), "#{user.login} may not see what they are sent (#{step})"
      taken = take_over(open.shown, message)
      open.shown = taken || ask_again(open, board)
      @sent += 1 if taken
    end
    open.listener.messages.clear
    may = user.active? && user.allowed_to?(:view_program_board, Project.find(board.project.id))
    return assert_nil open.shown, "#{user.login} may not see the board (#{step})" unless may

    open.shown ||= ask(board, nil, open.params) # may see it again
    assert_empty differences(own_build(user, board, open.params), assemble_board(open.shown['parts'])), "#{user.login} with #{open.params} (#{step})"
  end

  # What a board shows with a message, nil if it lacks more than the message brings.
  def take_over(shown, message)
    return unless shown && message[:answer]

    answer = JSON.parse(message[:answer])
    merge_answer(shown, answer).then { |taken| taken if PiBoardParts.version(taken['stamps'].values) == answer['version'] }
  end

  # The issues that a message names anywhere, on a card, in a finding or as a feature, and Redmine does not show the user.
  def hidden_from(user, message)
    ids = message[:answer].to_s.scan(NAME).flatten.map(&:to_i).uniq
    ids - (user.active? ? Issue.visible(user).where(id: ids).ids : [])
  end

  def marked(issue, random) = "[issue #{issue.id}] #{random.rand(1000)}"

  # nil without the right to see the board.
  def ask_again(open, board)
    answer = ask(board, open.shown, open.params)
    merge_answer(open.shown, answer) if response.successful?
  end

  # What takes away or gives the right to see something, mostly without any message.
  def change_rights(people, random)
    user = User.find(people.sample(random: random).id)
    project = @projects.sample(random: random).reload
    role = @roles.sample(random: random).reload
    case random.rand(13)
    when 0 then role.update!(issues_visibility: %w[all default own].sample(random: random)) && "role #{role.id} sees #{role.issues_visibility}"
    when 1 then toggle_permission([role, Role.non_member].sample(random: random),
                                  [:view_issues, :edit_program_board, :view_program_board].sample(random: random))
    when 2 then found_later { Member.find_by(user_id: user.id, project_id: project.id)&.destroy } && "#{user.login} leaves #{project.id}"
    when 3 then found_later { user.member_of?(project) || User.add_to_project(user, project, role) } && "#{user.login} joins #{project.id}"
    when 4 then found_later { user.update!(status: user.active? ? User::STATUS_LOCKED : User::STATUS_ACTIVE) } && "#{user.login} locked or not"
    when 5 then user.update!(admin: !user.admin?) && "#{user.login} admin or not"
    when 6 then (@group.users.include?(user) ? @group.users.delete(user) : @group.users << user) && "#{user.login} in the group or not"
    when 7 then found_later { project.update!(is_public: !project.is_public?) } && "#{project.id} public or not"
    when 8 then found_later { toggle_everybody(project, role) } && "everybody in #{project.id} or not"
    when 9 then found_later { project.active? ? project.close : project.reopen } && "#{project.id} closed or not"
    when 10 then travel(6.hours) || 'six hours later'
    when 11 then found_later { show_field(random) }
    else change_secret(user, random)
    end
  end

  def toggle_permission(role, permission)
    role.has_permission?(permission) ? role.remove_permission!(permission) : role.add_permission!(permission)
    "#{permission} for role #{role.id} or not"
  end

  # Shows a field of the board to everybody or to some of the roles only.
  def show_field(random)
    field = CustomField.where(name: %w[Team PI Rank Start Type]).order(:id).to_a.sample(random: random)
    field.update!(visible: random.rand(3).zero?, roles: @roles.sample(1 + random.rand(2), random: random))
    "#{field.type} #{field.name} is seen by #{field.visible? ? 'everybody' : field.role_ids}"
  end

  # The role Redmine gives everybody who is no member of a public project.
  def toggle_everybody(project, role)
    everybody = Member.find_by(user_id: Group.non_member.id, project_id: project.id)
    everybody ? everybody.destroy : Member.create!(principal: Group.non_member, project: project, roles: [role])
  end

  # What is not in the board's change log, it finds when it compares itself with Redmine: who there is to plan with, and
  # changes in other projects.
  def found_later
    yield.tap { travel(PiBoardState::CHECK_AFTER + 1.second) }
  end

  def change(issue, values)
    issue.project_id == @projects.first.id ? issue.update(values) : found_later { issue.update(values) }
  end

  # Under Redmine's default visibility only the author and the assignee see a private issue, and the members of an assigned group.
  def change_secret(user, random)
    secret = Issue.where(is_private: true).order(:id).to_a.sample(random: random)
    return unless secret

    change(secret, author: user, assigned_to: [@group, user, nil].sample(random: random)) && "##{secret.id} is of #{user.login}"
  end

  # A change of the plan, if Redmine allows it.
  def change_plan(people, random)
    task = Issue.where(id: @issues.map(&:id)).order(:id).to_a.sample(random: random)
    case random.rand(7)
    when 0 then change(task, is_private: !task.is_private?, subject: marked(task, random)) && "##{task.id} private or not"
    when 1
      assignees = people.select { |user| task.assignable_users.include?(user) }
      change(task, assigned_to: [*assignees, nil].sample(random: random)) && "assignee of ##{task.id}"
    when 2 then change(task, status: IssueStatus.order(:id).to_a.sample(random: random)) && "status of ##{task.id}"
    when 3
      relation = IssueRelation.new(issue_from: task, issue_to: @issues.sample(random: random), relation_type: 'precedes')
      found_later { relation.save } && "dependency of ##{task.id}"
    when 4
      version = Version.find(@versions.sample(random: random).id)
      found_later { version.update!(custom_field_values: version_values(version.effective_date, random)) } && "version #{version.name}"
    else change(task, subject: marked(task, random)) && "subject of ##{task.id}"
    end
  end

  # A start in the two weeks before the end, and whether it is a release.
  def version_values(date, random)
    { @start.id.to_s => (date - random.rand(14)).iso8601, @type.id.to_s => ['Release', ''].sample(random: random) }
  end

  # The iterations of the board, and an iteration and a release that another project shares with it.
  def random_versions(board, elsewhere, random)
    @start = VersionCustomField.create!(name: 'Start', field_format: 'date')
    @type = VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: %w[Release])
    shared = { '2026-PI4-I3' => Date.new(2026, 12, 11), '1.0' => Date.new(2026, 11, 20) }.map do |name, date|
      Version.create!(project: elsewhere, name: name, effective_date: date, sharing: 'system')
    end
    @versions = [board.version(1), board.version(2), *shared].map { |version| Version.find(version.id) }
    @versions.each { |version| version.update!(custom_field_values: version_values(version.effective_date, random)) }
  end

  def board_of(user, board, params)
    @request.session[:user_id] = user.id
    assemble_board(refresh(board, nil, params)['parts'])
  end

  def own_build(user, board, params)
    PiBoardCache.stubs(:enabled?).returns(false)
    board_of(user, board, params)
  ensure
    PiBoardCache.stubs(:enabled?).returns(true)
  end

  def with_random_board(random)
    with_backlog_board do |board|
      team_field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Alpha Beta])
      absences = Project.generate!(trackers: [Tracker.find(3)])
      elsewhere = Project.generate!(trackers: [Tracker.find(1)])
      @projects = [board.project, absences, elsewhere]
      people = random_people(@projects, team_field, random)
      random_versions(board, elsewhere, random)
      settings = board.settings.merge('tracker_roles' => board.settings['tracker_roles'].merge('3' => 'absence'),
                                      'absence_project_id' => absences.id.to_s, 'person_team_field_id' => team_field.id.to_s,
                                      'iteration_start_field_id' => @start.id.to_s, 'release_type_field_id' => @type.id.to_s,
                                      'release_types' => %w[Release])
      with_settings(plugin_redmine_pi_board: settings, cross_project_issue_relations: '1', issue_group_assignment: '1') do
        random_plan(board, people, absences, elsewhere, random)
        show_field(random)
        yield board, people
      end
    end
  end

  # Twelve people with a few random roles, so that some of them have the same rights: all in the first
  # project, about half of them in each of the others.
  def random_people(projects, team_field, random)
    @roles = Array.new(3) { |n| random_role(random, own_only: n.zero?) }
    @group = Group.generate!
    Array.new(12) do |n|
      User.generate!(firstname: "Person #{n}", custom_field_values: { team_field.id.to_s => %w[Alpha Beta].sample(random: random) }).tap do |user|
        user.pref.update!(time_zone: ['', 'Auckland', 'Hawaii'].sample(random: random))
        projects.each_with_index { |project, i| User.add_to_project(user, project, @roles.sample(random: random)) if i.zero? || random.rand(2).zero? }
      end
    end
  end

  # own_only: whether it may be about the user's own issues only; nobody shares anything then.
  def random_role(random, own_only:)
    permissions = PERMISSIONS.select { random.rand(2).zero? } + (own_only ? [] : [:edit_issues])
    role = Role.generate!(permissions: [:view_issues, :view_program_board, *permissions].uniq,
                          issues_visibility: (own_only ? %w[all default own] : %w[all default]).sample(random: random))
    role.copy_workflow_rules(Role.find(1))
    (own_only ? [:view_issues, :edit_issues] : [:view_issues]).each do |permission|
      role.set_permission_trackers(permission, [1, 2]) if random.rand(4).zero?
    end
    role.tap(&:save!)
  end

  def random_plan(board, people, absence_project, elsewhere, random)
    feature = board.feature
    tasks = Array.new(12) do
      board.task(iteration: [1, 2, nil].sample(random: random), team: ['Alpha', 'Beta', nil].sample(random: random),
                 assignee: (people + [nil]).sample(random: random),
                 parent: [feature, nil].sample(random: random))
    end
    absences = (people & absence_project.assignable_users(Tracker.find(3))).sample(4, random: random).map { |user| absence(absence_project, user) }
    partners = Array.new(3) { Issue.generate!(project: elsewhere, tracker: Tracker.find(1)) }
    partners.each { |partner| IssueRelation.create!(issue_from: partner, issue_to: tasks.sample(random: random), relation_type: 'precedes') }
    @issues = [feature, *tasks, *absences, *partners]
    @issues.each { |issue| issue.update_columns(subject: marked(issue, random)) }
    { tasks => 10, absences + partners => 3 }.each do |issues, one_in|
      issues.each { |issue| issue.update_columns(author_id: people.sample(random: random).id, is_private: random.rand(one_in).zero?) }
    end
  end

  def absence(project, user)
    Issue.generate!(project: project, tracker: Tracker.find(3), assigned_to: user,
                    start_date: Date.new(2026, 11, 4), due_date: Date.new(2026, 11, 6))
  end
end
