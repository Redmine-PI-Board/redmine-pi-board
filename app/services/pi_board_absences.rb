# frozen_string_literal: true

# The absences of the people on a board. An absence is an issue of an absence
# tracker, in any project: its assignee is away from the start date to the due
# date, both included. Only the absences the user may see in Redmine are shown
# and counted, so a private absence stays private.
class PiBoardAbsences
  include Redmine::Utils::DateCalculation

  Absence = Data.define(:issue, :start_date, :end_date) do
    def id = issue.id
    def dates = start_date..end_date
  end

  def initialize(context)
    @context = context
    @user = User.current
  end

  # A person's absences that have both dates, earliest first.
  def of(person)
    dated.fetch(person.id, [])
  end

  # The absence issues that lack a start or due date. They are not shown and
  # count nowhere, which is a finding for the plan check.
  def undated
    issues.reject { |issue| dated?(issue) }
  end

  # The absence issue with this id, dated or not, or nil.
  def find(id)
    issues.find { |issue| issue.id.to_s == id.to_s }
  end

  # The days of a date range on which the person works: neither one of
  # Redmine's non-working week days nor a day of an absence.
  def working_days(person, dates)
    absences = of(person)
    return week_days(dates) if absences.empty?

    (@working_days ||= {})[[person.id, dates]] ||=
      week_days(dates).reject { |date| absences.any? { |absence| absence.dates.cover?(date) } }.freeze
  end

  # The days of a date range that are none of Redmine's non-working week days
  # and no public holiday. Worked out once per range: the forecast asks
  # for every person of an iteration. Frozen, as it is shared.
  def week_days(dates)
    holidays = @context.settings.holidays
    (@week_days ||= {})[dates] ||=
      dates.reject { |date| non_working_week_days.include?(date.cwday) || holidays.include?(date) }.freeze
  end

  # The share of a date range's working days on which the person is not
  # absent, from 0 to 1; 1 for a range without working days.
  def presence(person, dates)
    all = week_days(dates)
    all.empty? ? 1.0 : working_days(person, dates).size.fdiv(all.size)
  end

  # Changes whenever an absence is added, changed or removed.
  def stamp
    [issues.size, issues.map(&:updated_on).max]
  end

  private

  def dated
    @dated ||= issues.select { |issue| dated?(issue) }.group_by(&:assigned_to_id).transform_values do |absences|
      absences.map { |issue| Absence.new(issue: issue, start_date: issue.start_date, end_date: issue.due_date) }
    end
  end

  def dated?(issue)
    issue.start_date && issue.due_date
  end

  def issues
    @issues ||=
      if @context.settings.absence_tracker_ids.empty?
        []
      else
        PiBoardVersion.with(Issue.visible(@user))
                      .where(tracker_id: @context.settings.absence_tracker_ids, assigned_to_id: @context.people.map(&:id))
                      .order(:start_date, :id).to_a
      end
  end
end
