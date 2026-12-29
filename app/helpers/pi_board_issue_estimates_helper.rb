# frozen_string_literal: true

# Redmine's page of an issue with its estimates in days (PiBoardIssueEstimates). Each public method is one of Redmine's
# own helpers and leaves everything that is no estimate to it (super). init.rb adds this module to the controllers of
# that page only, so lists, mails and reports keep their hours.
module PiBoardIssueEstimatesHelper
  # The estimated time, with the total of the subtasks.
  def issue_estimated_hours_details(...) = pi_board_hours_as_days { super }

  # A change in the history.
  def show_detail(...) = pi_board_hours_as_days { super }

  # Redmine writes the spent time with it too, which stays in hours: days only within the two methods above.
  def l_hours_short(hours) = (pi_board_issue_estimates.days(hours) if @pi_board_hours_as_days) || super

  # A cell in the lists of subtasks and related issues. Redmine writes no unit there, so next to days the spent time
  # gets its "h".
  def column_value(column, item, value)
    return super unless pi_board_issue_estimates

    case column.name
    when :estimated_hours, :total_estimated_hours, :estimated_remaining_hours then pi_board_issue_estimates.days(value) || super
    when :spent_hours, :total_spent_hours then l(:label_f_hour_short, value: super).html_safe
    else super
    end
  end

  # A custom field on the page or in a list; blank where Redmine does not show it.
  def format_object(object, ...)
    shown = super
    case object
    when CustomFieldValue, CustomValue then (pi_board_field_in_days(object.custom_field, object.value) if shown.present?) || shown
    else shown
    end
  end

  # A custom field in the history.
  def format_value(value, custom_field) = pi_board_field_in_days(custom_field, value) || super

  private

  # Nil where Redmine's hours stay: on a page that is not about one issue, in a project without a board, and in the PDF
  # and Atom exports of the issue.
  def pi_board_issue_estimates
    return @pi_board_issue_estimates if defined?(@pi_board_issue_estimates)

    @pi_board_issue_estimates = (PiBoardIssueEstimates.for(@issue.project) if @issue && formats.first.in?([:html, :js]))
  end

  def pi_board_hours_as_days
    @pi_board_hours_as_days = pi_board_issue_estimates.present?
    yield
  ensure
    @pi_board_hours_as_days = false
  end

  def pi_board_field_in_days(custom_field, value)
    pi_board_issue_estimates.days(value) if pi_board_issue_estimates&.field?(custom_field)
  end
end
