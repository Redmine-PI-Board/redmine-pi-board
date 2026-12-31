# frozen_string_literal: true

# The findings of the plan check that are not about a card, as data; the others are on their cards (PiBoardCardData).
# Part of the board's data (PiBoardData), for one board view (PiBoardView), the current user and the current language.
class PiBoardFindingData
  include Redmine::I18n

  # view: the PiBoardView. texts: the texts of the board (PiBoardTexts).
  def initialize(view, texts)
    @view = view
    @texts = texts
  end

  # In their order.
  def of_plan
    check = @view.plan_check
    findings = check.of_plan.sort_by { |finding| check.order_of(finding) }
    findings.map { |finding| @view.kept.piece([:finding, finding]) { data(finding) } }
  end

  private

  # target: where the board shows what a finding is about, if it does. group: the person and the iteration under which
  # the finding about a task is listed, with its place among the groups.
  def data(finding)
    target = target_of(finding)
    { kind: finding.kind, id: finding.issue&.id, text: @texts.finding_text(finding), target: target,
      group: (group_of(finding.issue) if target&.key?(:issue_id)) }.compact
  end

  # A task, a team's cell or header, or a person's lane, which only the people view has.
  def target_of(finding)
    case finding.kind
    when :undated_absence, :no_tasks then nil
    when :team_over then { team_id: finding.team&.id.to_s, iteration_id: finding.iteration.id }
    when :person_over, :no_capacity then ({ assignee_id: finding.person.id, iteration_id: finding.iteration.id } if @view.people?)
    else { issue_id: finding.issue.id }
    end
  end

  def group_of(task)
    iteration = @view.context.iteration_of(task)
    person = task.assigned_to&.name
    [iteration ? @view.grid.columns.index(iteration) || 0 : -1, person.to_s,
     "#{person || l(:label_pi_board_unassigned)}, #{iteration ? iteration.name : l(:label_pi_board_unplanned)}"]
  end
end
