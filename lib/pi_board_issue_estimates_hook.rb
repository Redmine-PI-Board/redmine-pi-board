# frozen_string_literal: true

# Redmine's hooks for the estimates in days in the issue form (PiBoardIssueEstimates), and for a note in the bulk edit
# form, where they stay in hours.
class PiBoardIssueEstimatesHook < Redmine::Hook::ViewListener
  render_on :view_issues_form_details_bottom, partial: 'pi_board_issue_estimates/form'
  render_on :view_issues_bulk_edit_details_bottom, partial: 'pi_board_issue_estimates/bulk_edit'
end
