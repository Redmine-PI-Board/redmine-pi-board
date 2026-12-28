# frozen_string_literal: true

# The PI-Features of the board as data, for the feature panel, the PI backlog and the breakdown. Part of the board's
# data (PiBoardData), for one board view (PiBoardView), the current user and the current language.
class PiBoardFeatureData
  include Redmine::I18n

  # view: the PiBoardView. texts: the texts of the board (PiBoardTexts). cards: its cards (PiBoardCardData).
  def initialize(view, texts, cards)
    @view = view
    @texts = texts
    @cards = cards
    @context = view.context
    @kept = view.kept
  end

  # Every PI-Feature, as parts by their names (PiBoardParts).
  def parts
    @view.backlog.groups.select(&:entry).to_h { |group| [PiBoardParts.feature_name(group.entry.issue.id), part(group)] }
  end

  # The PI-Features in their order, and the open tasks without an iteration that belong to none of them. The others
  # are listed with their feature (#part).
  def backlog
    groups = @view.backlog.groups
    others = groups.find { |group| group.entry.nil? }
    { add_features: @view.permissions.edit? && @view.pi.present?, features: groups.filter_map { |group| group.entry&.issue&.id },
      others: (cards_of(others) if others) }
  end

  private

  def cards_of(group) = (group.tasks + group.spillovers).map(&:id)

  def part(group)
    entry = group.entry
    cards = cards_of(group)
    @kept.piece([:feature, entry.issue.id], entry, cards) do
      PiBoardParts.part(PiBoardParts.feature_name(entry.issue.id), feature(entry).merge(cards: cards))
    end
  end

  # planned, project and priority_key let the panel sort, group and filter the features.
  def feature(entry)
    feature = entry.issue
    priority, priority_key = @context.feature_priority_of(feature)
    {
      id: feature.id, lock_version: PiBoardVersion.of(feature), subject: feature.subject, color: entry.color,
      spillover: entry.spillover, pi: (entry.pi_name || l(:label_pi_board_feature_no_pi) if entry.spillover),
      project_id: feature.project_id, project: feature.project.name,
      priority: priority, priority_key: priority_key.to_s, issue_priority: feature.priority&.name,
      planned: entry.planned_state, task_ids: entry.task_ids,
      stats: "#{l(:label_pi_board_feature_tasks, count: entry.task_count)} · #{@texts.days(entry.estimate)}",
      elsewhere: entry.tasks.reject { |task| entry.task_ids.include?(task.id) }.map { |task| @cards.row(task) },
      sums: sums(entry)
    }
  end

  # The sums of its breakdown: what its tasks add up to against its own estimate, and what is left (open, over or ok).
  def sums(entry)
    breakdown = PiBoardBreakdown.new(@context, entry.issue, entry.tasks)
    gap = breakdown.gap_days && @texts.days(breakdown.gap_days.abs)
    state = breakdown.gap_state
    { tasks: @texts.days(breakdown.sum_days), estimate: (@texts.days(breakdown.feature_days) if gap), state: state,
      gap: (gap_text(state, gap) if gap) }
  end

  def gap_text(state, gap)
    { open: l(:text_pi_board_breakdown_open, value: gap), over: l(:text_pi_board_breakdown_over, value: gap),
      ok: l(:text_pi_board_breakdown_complete) }[state]
  end
end
