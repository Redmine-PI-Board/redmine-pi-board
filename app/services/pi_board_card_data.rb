# frozen_string_literal: true

# The cards of the board as data (the card payload, docs/developers.md, "The
# four interfaces"): what each card says, its warnings and the actions the user
# may take on it. Part of the board's data (PiBoardData), for one board view
# (PiBoardView), the current user and the current language.
class PiBoardCardData
  include Redmine::I18n

  # view: the PiBoardView. texts: the texts of the board (PiBoardTexts).
  def initialize(view, texts)
    @view = view
    @texts = texts
    @context = view.context
    @permissions = view.permissions
    @grid = view.grid
    @kept = view.kept
  end

  # Every card the grid and the PI backlog show, as parts by their names (PiBoardParts).
  def parts
    (@grid.all_cards.map { |task| [PiBoardParts.card_name(task.id), part(task, false)] } +
      @grid.expected_spillovers.map { |task| [PiBoardParts.card_name(task.id), part(task, true)] }).to_h
  end

  # What the breakdown of a PI-Feature lists of a task; every card has it too.
  def row(task)
    iteration = @context.iteration_of(task)
    estimate = @context.estimate_of(task)
    { id: task.id, lock_version: PiBoardVersion.of(task), subject: task.subject, closed: task.closed?,
      days: (@texts.days(estimate) if estimate),
      assignee_id: task.assigned_to_id, assignee: task.assigned_to ? task.assigned_to.name : @texts.text(:label_pi_board_unassigned),
      iteration_id: iteration&.id, iteration: iteration ? iteration.name : task.version_name }
  end

  private

  # A card is made again when something it shows differs; what is the same for all cards is not named here.
  def part(task, spillover)
    @kept.piece(task.id, task, spillover, card_color(task), @view.plan_check.feature?(task.parent_id),
                @grid.forecast.of(task), @grid.forecast.findings_of(task), flagged(task),
                @grid.dependencies.predecessors(task), @grid.dependencies.successors(task)) do
      PiBoardParts.part(PiBoardParts.card_name(task.id), card(task, expected_spillover: spillover))
    end
  end

  # The red and orange dependencies of a card, each with its level and the forecast finding behind it.
  def flagged(task)
    levels = @grid.dependency_levels
    flagged = levels.flagged_of(task)
    flagged.empty? ? flagged : flagged.map { |dependency, level| [dependency, level, levels.early_start(dependency)] }
  end

  # expected_spillover: an open task of the previous PI, listed in the PI backlog
  # before the PI starts.
  def card(task, expected_spillover:)
    target = carry_over_target(task) if @permissions.edit?
    warnings = @texts.warnings(@grid, task)
    {
      **row(task),
      status: task.status.name, priority: priority(task), overlap: @context.may_overlap?(task),
      warnings: warnings,
      # Dependencies within one iteration (orange); a card with warnings shows the red level only.
      cautions: warnings.empty? ? @texts.cautions(@grid, task) : [],
      color: card_color(task),
      tags: task.tags,
      spillover: (@texts.text(:label_pi_board_expected_spillover, iteration: @context.iteration_of(task)&.name) if expected_spillover),
      estimate: @texts.estimate(task) || @texts.text(:label_pi_board_no_estimate),
      forecast: @texts.forecast(@grid, task),
      assignee_initials: assignee_initials(task),
      carry_over: carry_over(task, target),
      dependencies: dependency_counts(task),
      findings: expected_spillover ? [] : findings(task)
    }
  end

  # What the plan check finds about a task, each as [check, text]; without a text where the name of the check says it.
  def findings(task)
    check = @view.plan_check
    check.of_task(task, @context.iteration_of(task)).sort_by { |finding| check.order_of(finding) }
         .map { |finding| finding.detail ? [finding.kind, @texts.finding_text(finding)] : [finding.kind] }
  end

  # How many predecessors and successors a card has, with the label that names both.
  def dependency_counts(task)
    deps = @grid.dependencies.counts(task)
    { predecessors: deps[:predecessors], successors: deps[:successors],
      label: @texts.text(:label_pi_board_dependency_counts, predecessors: deps[:predecessors], successors: deps[:successors]) }
  end

  # The "Carry over" action of a card, or nil without a target.
  def carry_over(task, target)
    return unless target

    # iteration_id: the one the task is carried over from, as this card shows it.
    { iteration_id: @context.iteration_of(task).id, text: "↷ #{target.name}",
      title: @texts.text(:label_pi_board_carry_over_to, iteration: target.name),
      # A follow-up task is asked for first.
      confirm: (l(:text_pi_board_follow_up_confirm, id: task.id, iteration: target.name) if @context.settings.carry_over_mode == 'follow_up') }
  end

  # The iteration a card can be carried over to, or nil: for an open
  # task of an iteration that has ended, the iteration after it.
  def carry_over_target(task)
    return if task.closed?

    iteration = @context.iteration_of(task)
    return unless iteration&.end_date && iteration.end_date < (@today ||= User.current.today)

    @context.iteration_after(iteration)
  end

  # The name of a card's priority, only when it differs from the default one.
  def priority(task)
    return unless task.priority

    task.priority.name unless task.priority == @kept.piece(:default_priority) { IssuePriority.default }
  end

  # The color of a card's PI-Feature, or nil if its parent is no PI-Feature of the board:
  # the same entries and colors as the feature panel, so the panel is the legend of the cards.
  def card_color(task)
    @feature_entries ||= @view.features.entries.index_by { |entry| entry.issue.id }
    @feature_entries[task.parent_id]&.color
  end

  # "U" for "Unassigned": the card shows a letter in every case, the tooltip names it.
  def assignee_initials(task)
    task.assigned_to ? initials(task.assigned_to.name) : @texts.text(:label_pi_board_unassigned)[0]
  end

  # The initials of a name for the card: the first letters of the first and the last word, or the first two
  # letters of a single word. The full name is the card's tooltip.
  def initials(name)
    words = name.to_s.split
    return '' if words.empty?

    (words.size == 1 ? words.first[0, 2] : words.first[0] + words.last[0]).upcase
  end
end
