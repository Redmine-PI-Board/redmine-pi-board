require File.expand_path('../../test_helper', __FILE__)

class ProgramBoardsCardTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include Redmine::I18n

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :enabled_modules, :issues, :issue_statuses, :trackers, :projects_trackers,
           :enumerations, :workflows

  CARD = ".pi-card[data-issue-id='1']".freeze
  # akzeptiert 8, 8.0, 8.00, 8:00 und "h" bzw. "hours"
  HOURS_8 = /8(?:[.:,]0+)?\s*h/
  REMAINING_6_OF_8 = %r{6(?:[.:,]0+)?\s*/\s*8(?:[.:,]0+)?\s*h}

  def setup
    super
    Project.find(1).enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board)
    @request.session[:user_id] = 2
    @pi = PiBoardProgramIncrement.create!(project_id: 1, name: 'PI Current',
                                          start_date: Date.today - 10, end_date: Date.today + 40)
    Issue.where(id: 1).update_all(subject: 'Implement authentication', estimated_hours: 8,
                                  assigned_to_id: 3, done_ratio: 0)
  end

  def show_board
    get :show, params: { project_id: 1 }
    assert_response :success
  end

  def close_issue
    Issue.where(id: 1).update_all(status_id: IssueStatus.where(is_closed: true).first.id)
    # geschlossene Issues erscheinen nur, wenn sie im PI platziert sind
    PiBoardPlacement.create!(issue_id: 1, program_increment_id: @pi.id)
  end

  # --- AC 1: Nummer als Link, Betreff, Schätzung mit Einheit, Assignee, Status ---

  def test_card_shows_issue_number_as_link_to_the_issue
    show_board

    assert_select "#{CARD} a.pi-card__id[href=?]", '/issues/1', text: '#1'
  end

  def test_card_shows_subject_and_full_subject_as_tooltip
    show_board

    assert_select "#{CARD} .pi-card__subject", text: 'Implement authentication'
    assert_select "#{CARD}[title=?]", 'Implement authentication'
  end

  def test_card_shows_estimate_with_unit
    show_board

    assert_select "#{CARD} .pi-card__estimate", text: HOURS_8
  end

  def test_card_shows_hint_when_issue_has_no_estimate
    Issue.where(id: 1).update_all(estimated_hours: nil)

    show_board

    assert_select "#{CARD} .pi-card__estimate", text: l(:label_pi_board_no_estimate)
  end

  def test_card_shows_assignee
    show_board

    assert_select "#{CARD} .pi-card__assignee", text: User.find(3).name
  end

  def test_card_shows_hint_when_issue_is_unassigned
    Issue.where(id: 1).update_all(assigned_to_id: nil)

    show_board

    assert_select "#{CARD} .pi-card__assignee", text: l(:label_pi_board_unassigned)
  end

  def test_card_shows_redmine_status
    show_board

    assert_select "#{CARD} .pi-card__status", text: IssueStatus.find(1).name
  end

  # --- AC 2: "Rest / Schätzung" für offene Issues mit Fortschritt ---

  def test_card_shows_remaining_and_original_estimate_for_unfinished_issue
    with_settings issue_done_ratio: 'issue_field' do
      Issue.where(id: 1).update_all(done_ratio: 25) # 8 h * 75 % = 6 h

      show_board

      assert_select "#{CARD} .pi-card__estimate", text: REMAINING_6_OF_8
    end
  end

  def test_card_shows_only_original_estimate_without_progress
    with_settings issue_done_ratio: 'issue_field' do
      show_board

      assert_select "#{CARD} .pi-card__estimate", text: HOURS_8
      assert_select "#{CARD} .pi-card__estimate", text: %r{/}, count: 0
    end
  end

  # --- AC 3: geschlossene Issues gedämpft mit "erledigt"-Symbol ---

  def test_closed_issue_is_muted_and_shows_done_symbol
    close_issue

    show_board

    assert_select "#{CARD}.pi-card--closed", 1
    assert_select "#{CARD} .pi-card__icon--done", 1
  end

  def test_closed_issue_shows_no_remaining_estimate
    with_settings issue_done_ratio: 'issue_field' do
      Issue.where(id: 1).update_all(done_ratio: 25)
      close_issue

      show_board

      assert_select "#{CARD} .pi-card__estimate", text: %r{/}, count: 0
    end
  end

  def test_open_issue_is_not_muted_and_has_no_done_symbol
    show_board

    assert_select "#{CARD}.pi-card--closed", 0
    assert_select "#{CARD} .pi-card__icon--done", 0
  end

  # --- AC 4: Warnsymbol bei fehlgeschlagener Planprüfung (PB-801) ---

  def test_failed_plan_check_shows_warning_symbol
    PiBoardPlanCheck.stubs(:warnings_for).returns(['Team ist überlastet'])

    show_board

    assert_select "#{CARD} .pi-card__icon--warning[title=?]", 'Team ist überlastet'
  end

  def test_no_warning_symbol_without_plan_check_findings
    show_board

    assert_select "#{CARD} .pi-card__icon--warning", 0
  end

  # --- fehlende Übersetzungsschlüssel ---

  def test_board_has_no_missing_translations
    show_board

    assert_no_match(/translation missing/i, response.body)
  end
end
