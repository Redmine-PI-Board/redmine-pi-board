# frozen_string_literal: true

# Redmine's hook at the end of the issue form, for the estimates in days (PiBoardIssueEstimates).
class PiBoardIssueEstimatesHook < Redmine::Hook::ViewListener
  render_on :view_issues_form_details_bottom, partial: 'pi_board_issue_estimates/form'
end
