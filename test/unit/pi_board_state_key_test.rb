# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# Two people share a board only with the same key. Each test changes one thing that decides what somebody sees or may
# do; what comes of it on the board is tested in board_state_test.rb and board_state_sharing_test.rb.
class PiBoardStateKeyTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  BOARD = [:view_issues, :view_program_board, :edit_program_board].freeze

  def test_people_with_the_same_roles_share_a_key
    with_backlog_board do |board|
      role = Role.generate!(permissions: BOARD)

      assert_equal(*Array.new(2) { key(board, member(role, board.project)) })
    end
  end

  def test_an_administrator_has_another_key_than_whoever_is_no_member_either
    with_backlog_board do |board|
      Role.non_member.update!(permissions: BOARD)

      assert_not_equal key(board, User.generate!), key(board, User.generate!(admin: true))
    end
  end

  # Redmine lets both groups have the same role in a public project; to change something one must be logged in.
  def test_visitors_have_another_key_than_whoever_is_logged_in
    with_backlog_board do |board|
      role = Role.generate!(permissions: BOARD)
      [Group.anonymous, Group.non_member].each { |group| User.add_to_project(group, board.project, role) }

      assert_not_equal key(board, User.anonymous), key(board, User.generate!)
    end
  end

  def test_the_same_roles_in_other_projects_are_another_key
    with_backlog_board do |board|
      elsewhere = Project.generate!
      roles = Array.new(2) { Role.generate!(permissions: BOARD) }
      beyond_roles = Set[[:project, elsewhere.id]]
      keys = [roles, roles.reverse].map do |here, there|
        user = member(here, board.project)
        User.add_to_project(user, elsewhere, there)
        key(board, user, beyond_roles)
      end

      assert_not_equal(*keys)
    end
  end

  def test_what_redmine_allows_everybody_in_a_public_project_is_part_of_the_key
    with_backlog_board do |board|
      Role.non_member.update!(permissions: BOARD)
      user = User.generate!
      before = key(board, user)
      Role.non_member.remove_permission!(:edit_program_board)

      assert_not_equal before, key(board, user)
    end
  end

  # Nothing of a private subproject is visible without a role there, but its members are people of the board: whoever
  # sees them has them on it.
  def test_whoever_sees_other_people_of_the_board_has_another_key
    with_backlog_board do |board|
      secret = Project.generate!(parent: board.project, is_public: false)
      role = Role.generate!(permissions: BOARD, users_visibility: 'members_of_visible_projects')
      person = member(role, secret)
      colleague, other = Array.new(2) { member(role, board.project) }
      Project.generate!(is_public: false).then { |project| [person, colleague].each { |user| User.add_to_project(user, project, role) } }

      assert_not_equal key(board, other), key(board, colleague)
    end
  end

  # Redmine can limit "Edit issues" to some trackers; then "Edit own issues" decides about the others.
  def test_whoever_edits_only_their_own_absences_has_a_key_of_their_own
    with_backlog_board do |board|
      role = Role.generate!(permissions: BOARD + [:edit_issues, :edit_own_issues])
      absences = { 'tracker_roles' => board.settings['tracker_roles'].merge('3' => 'absence') }
      with_board_settings(board, absences) do
        people = Array.new(2) { member(role, board.project) }
        assert_equal(*people.map { |user| key(board, user) })

        role.set_permission_trackers(:edit_issues, [1])
        role.save!
        assert_not_equal(*people.map { |user| key(board, user) })
      end
    end
  end

  # Whether somebody may add an absence depends on their project also before there is one.
  def test_the_project_of_the_absences_is_part_of_the_key
    with_backlog_board do |board|
      absences = Project.generate!
      user = member(Role.generate!(permissions: BOARD), board.project)
      with_board_settings(board, 'absence_project_id' => absences.id.to_s) do
        before = key(board, user)
        absences.close

        assert_not_equal before, key(board, user)
      end
    end
  end

  def test_the_language_and_the_day_of_the_user_are_part_of_the_key
    with_backlog_board do |board|
      user = member(Role.generate!(permissions: BOARD), board.project)
      english = key(board, user)
      assert_not_equal english, with_locale('de') { key(board, user) }
      travel(1.day) { assert_not_equal english, key(board, user) }
    end
  end

  # What the filters hide is no part of it.
  def test_the_pi_and_the_lanes_of_everyone_are_part_of_the_key
    with_backlog_board do |board|
      keys = [{}, { hide_closed: '1', teams: ['Alpha'], q: 'zopf' }, { everyone: '1' }, { pi: PiBoardBacklogBoard::OTHER_PI }].map do |params|
        key(board, User.find(1), params: params)
      end

      assert_equal keys[0], keys[1]
      assert_equal 3, keys.uniq.size
    end
  end

  private

  def member(role, project)
    User.generate!.tap { |user| User.add_to_project(user, project, role) }
  end

  # The key of a user's board, looked up as in a request of its own.
  def key(board, user, beyond_roles = Set.new, params: {})
    User.current = User.find(user.id)
    view = PiBoardView.new(Project.find(board.project.id), { pi: PiBoardBacklogBoard::PI }.merge(params))
    PiBoardStateKey.new(view, PiBoardUrls.new(''), beyond_roles).to_s
  end
end
