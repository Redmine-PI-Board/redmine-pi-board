# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_audience_support'
require_relative '../support/pi_board_state_support'

# What decides the rights of the people at the open boards: whenever it changes, their rows do.
class PiBoardRightsTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport
  include PiBoardAudienceSupport
  include PiBoardStateSupport

  def setup
    setup_state_cache
  end

  def teardown
    forget_boards
    teardown_state_cache
  end

  # Two members of the project with the same role in a group, and a private task, which the board has shown.
  def with_people
    with_backlog_board do |board|
      @role = Role.generate!(permissions: [:view_issues, :view_program_board])
      @role.copy_workflow_rules(Role.find(1)) # Additionals lets nobody be an assignee whose role has no workflow
      @group = Group.generate!
      boards = Array.new(2) do
        user = User.generate!(language: 'en').tap { |person| User.add_to_project(person, board.project, @role) }
        @group.users << user
        listening_board(user, board.project)
      end
      @task = board.task
      @task.update!(is_private: true)
      PiBoardStateStore.add_beyond_roles(board.project.id, Set[[:issue, @task.id]])
      @start_field = VersionCustomField.create!(name: 'Start', field_format: 'date')
      @type_field = VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: %w[Release])
      @person_field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Alpha])
      with_board_settings(board, 'iteration_start_field_id' => @start_field.id.to_s, 'release_type_field_id' => @type_field.id.to_s,
                                 'person_team_field_id' => @person_field.id.to_s) do
        yield board.project, *boards
      end
    end
  end

  # The PI field is hidden from the start, the team field is not.
  def hide_team_field(*roles)
    IssueCustomField.find_by!(name: 'Team').update!(visible: false, roles: [Role.find(1), *roles])
  end

  def rows(*boards) = PiBoardRights.of(boards).values_at(*boards)

  # For one of the two people or for both.
  {
    'the account is locked' => [:one, ->(user, _) { user.update!(status: User::STATUS_LOCKED) }],
    'the user becomes an administrator' => [:one, ->(user, _) { user.update!(admin: true) }],
    'the language of the account changes' => [:one, ->(user, _) { user.update!(language: 'de') }],
    'the time zone has another day' => [:one, ->(user, _) { user.pref.update!(time_zone: 'Auckland') }],
    'the user leaves the project' => [:one, ->(user, project) { Member.find_by(user_id: user.id, project_id: project.id).destroy }],
    'the user gets another role' => [:one, ->(user, project) { Member.find_by(user_id: user.id, project_id: project.id).update!(role_ids: [1]) }],
    'the user leaves a group' => [:one, ->(user, _) { @group.users.delete(user) }],
    'the role allows something else' => [:both, ->(*) { @role.add_permission!(:edit_issues) }],
    'the role sees other issues' => [:both, ->(*) { @role.update!(issues_visibility: 'all') }],
    'everybody gets a role in the project' => [:both, ->(_, project) { Member.create!(principal: Group.non_member, project: project, roles: [@role]) }],
    'the project is no longer public' => [:both, ->(_, project) { project.update!(is_public: false) }],
    'the project is closed' => [:both, ->(_, project) { project.close }],
    'the private task is no longer private' => [:both, ->(*) { @task.update!(is_private: false) }],
    'the private task gets another author' => [:both, ->(user, _) { @task.update!(author: user) }],
    'the private task gets another assignee' => [:both, ->(user, _) { @task.update!(assigned_to: user) }],
    'a field of the board is hidden' => [:both, ->(*) { hide_team_field }],
    'a field of versions is hidden' => [:both, ->(*) { @start_field.update!(visible: false, roles: [Role.find(1)]) }],
    'the type of the releases is hidden' => [:both, ->(*) { @type_field.update!(visible: false, roles: [Role.find(1)]) }],
    'a field of people is hidden' => [:both, ->(*) { @person_field.update!(visible: false) }],
    'another role sees a hidden field' => [:both, ->(*) { hide_team_field(@role) }],
    'another task becomes private' => [:both, lambda do |_, project|
      PiBoardStateStore.add_beyond_roles(project.id, Set[[:issue, Issue.generate!(project: project).id]])
    end]
  }.each do |what, (whose, change)|
    define_method(:"test_the_rights_are_others_when_#{what.tr(' ', '_')}") do
      travel_to Time.utc(2026, 11, 13, 12) # in Auckland the next day has begun
      with_people do |project, one, other|
        before = rows(one, other)
        instance_exec(User.find(one.current_user.id), Project.find(project.id), &change)

        assert_equal [false, whose == :one], rows(one, other).zip(before).map { |now, then_| now == then_ }
      end
    end
  end

  # Under a role for own issues only, a group decides about all issues that are assigned to it.
  def test_the_groups_count_without_a_private_issue_too
    with_people do |_, one, other|
      PiBoardStateStore.clear
      @role.update!(issues_visibility: 'own')
      before = rows(one, other)
      @group.users.delete(one.current_user)

      assert_equal [false, true], rows(one, other).zip(before).map { |now, then_| now == then_ }
    end
  end

  def test_without_a_valid_session_there_are_no_rights
    with_people do |_, one, other|
      Rails.application.config.stubs(:redmine_verify_sessions).returns(true)
      [one, other].each { |board| board.session_token = board.current_user.generate_session_token }
      assert_not_includes rows(one, other), nil

      Token.find_by(value: one.session_token).destroy
      assert_nil rows(one, other).first
      with_settings(session_timeout: '30') { travel(31.minutes) { assert_equal [nil, nil], rows(one, other) } }
    end
  end
end
