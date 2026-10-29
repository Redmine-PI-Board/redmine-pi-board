require File.expand_path('../../test_helper', __dir__)

class ProgramBoardsIssueCardTest < ActionView::TestCase
  include ProgramBoardsHelper

  fixtures :projects, :users, :issues, :issue_statuses, :trackers,
           :enumerations, :issue_categories, :versions, :enabled_modules

  def setup
    User.current = User.find(2)
    @issue = Issue.find(1)
    @issue.init_journal(User.current)
    @issue.subject = 'Implement authentication'
    @issue.estimated_hours = 8
    @issue.assigned_to = User.find(2)
    @issue.status = IssueStatus.find_by!(name: 'In Progress')
  end

  def test_card_displays_issue_number_as_link
    html = render_card(@issue)

    assert_select 'a[href=?]', issue_path(@issue), text: /#{@issue.id}/
  end

  def test_card_displays_subject
    html = render_card(@issue)

    assert_includes html, 'Implement authentication'
  end

  def test_card_displays_estimate_with_unit
    html = render_card(@issue)

    assert_match(/8\s*h/, html)
  end

  def test_card_displays_assignee
    html = render_card(@issue)

    assert_includes html, @issue.assigned_to.name
  end

  def test_card_displays_redmine_status
    html = render_card(@issue)

    assert_includes html, @issue.status.name
  end

  def test_card_displays_remaining_and_original_estimate
    html = render_card(@issue, remaining_estimate: 6)

    assert_match(/6\s*\/\s*8\s*h/, html)
  end

  def test_closed_issue_is_muted
    @issue.status = IssueStatus.where(is_closed: true).first!
    html = render_card(@issue)

    assert_select '.issue-card--closed'
  end

  def test_closed_issue_displays_done_symbol
    @issue.status = IssueStatus.where(is_closed: true).first!
    html = render_card(@issue)

    assert_select '.issue-card--closed .icon-done, ' \
                  '.issue-card--closed .icon-checked, ' \
                  '.issue-card--closed [data-icon="done"]'
  end

  def test_failed_plan_check_displays_warning
    html = render_card(@issue, plan_check_failed: true)

    assert_select '.issue-card .icon-warning, ' \
                  '.issue-card .icon-alert, ' \
                  '.issue-card [data-icon="warning"]'
  end

  def test_successful_plan_check_does_not_display_warning
    html = render_card(@issue, plan_check_failed: false)

    assert_select '.issue-card .icon-warning', count: 0
  end

  private

  # Adapt this method to the actual partial and locals in your implementation.
  def render_card(issue, remaining_estimate: nil, plan_check_failed: false)
    render(
      partial: 'program_boards/issue_card',
      locals: {
        issue: issue,
        remaining_estimate: remaining_estimate,
        plan_check_failed: plan_check_failed
      }
    )
    rendered
  end
end