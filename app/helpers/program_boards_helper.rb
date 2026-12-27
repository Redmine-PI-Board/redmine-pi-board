# frozen_string_literal: true

# What the pages and dialogs of the board need in their templates: labels,
# and the choices of their forms. The data the grid is drawn from is built by
# PiBoardData, the panels by PiBoardPanels; neither needs a view.
module ProgramBoardsHelper
  # A PI or an iteration with its dates, e.g. "2026-PI4 (11/02/2026 – 12/18/2026)".
  def pi_board_dated_label(period)
    "#{period.name} (#{format_date(period.start_date)} – #{format_date(period.end_date)})"
  end

  # Parameters of Redmine's time report with one filter, by user
  # and issue.
  def pi_board_time_report_params(field, operator, values)
    { set_filter: 1, f: [field], op: { field => operator }, v: { field => values.map(&:to_s) },
      criteria: %w[user issue], columns: 'week' }
  end

  # The person of a proposed move; a person the proposal picks is marked.
  def pi_board_proposal_person(proposal)
    name = proposal.assignee&.name || l(:label_pi_board_unassigned)
    proposal.assign && proposal.assignee ? l(:label_pi_board_proposal_new_person, name: name) : name
  end

  # Where a proposed move goes: "from → to", or only where the task is when nothing fits.
  def pi_board_proposal_move(proposal)
    from = proposal.from&.name || l(:label_pi_board_unplanned)
    proposal.to ? "#{from} → #{proposal.to.name}" : from
  end

  # Why a task goes where it is proposed for, or why it cannot be placed.
  def pi_board_proposal_reason(proposal)
    case proposal.problem
    when :no_room then l(:text_pi_board_proposal_no_room)
    when :predecessor_unplaced then l(:text_pi_board_proposal_unplaced, ids: proposal.waits_for.map { |issue, *| "##{issue.id}" }.join(', '))
    else
      return l(:text_pi_board_proposal_first_room) if proposal.waits_for.empty?

      items = proposal.waits_for.map do |issue, iteration, done|
        key = done ? :text_pi_board_proposal_after_done : :text_pi_board_proposal_after_item
        l(key, id: issue.id, iteration: iteration.name, date: (format_date(done) if done))
      end
      l(:text_pi_board_proposal_after, list: items.join('; '))
    end
  end

  # Efforts in days with the unit, e.g. "0.5 d"; several are compared as in
  # "6 / 8 d" (PiBoardTexts).
  def pi_board_days(*days)
    (@pi_board_texts ||= PiBoardTexts.new(@context)).days(*days)
  end

  # The people with a lane on the board, by name; everyone: also those without work yet.
  def pi_board_lane_people(everyone:)
    @grid.lane_groups(everyone: everyone).flat_map(&:lanes).filter_map(&:principal).uniq.sort_by { |person| person.name.to_s.downcase }
  end

  # The people a task created in a cell can be given to: everyone with a lane, also those without
  # work yet, as [name, id].
  def pi_board_cell_assignees
    return [] unless @grid

    pi_board_lane_people(everyone: true).map { |person| [person.name, person.id] }
  end

  # The teams a task can be in, with "No team" first, as [name, id].
  def pi_board_team_options
    [[l(:label_pi_board_no_team), '']] + @context.teams.map { |team| [team.name, team.id] }
  end

  # The PI-Features of the PI a task can belong to, as ["#id subject", id]; not those listed only
  # for their spillovers.
  def pi_board_feature_options
    (@features&.entries || []).reject(&:spillover).map { |entry| ["##{entry.issue.id} #{entry.issue.subject}", entry.issue.id] }
  end

  # The statuses the user may set on the card in the side panel: the current one and the
  # transitions Redmine's workflow allows.
  def pi_board_panel_statuses(card)
    allowed = card.new_statuses_allowed_to(User.current)
    ([card.status] + allowed).uniq.map { |status| [status.name, status.id] }
  end

  # The people a card can be given to in the panel: those of the cell form, and its current person,
  # also if that one has no lane (a group, someone who left, a person with only unplanned tasks).
  def pi_board_panel_assignees(card)
    list = pi_board_cell_assignees
    current = card.assigned_to
    list += [[current.name, current.id]] if current && list.none? { |_, id| id == current.id }
    [['–', '']] + list
  end

  # The features a card can belong to in the panel: those of the PI, and its current one.
  def pi_board_panel_features(card)
    list = pi_board_feature_options
    current = card.parent
    list.unshift(["##{current.id} #{current.subject}", current.id]) if current && list.none? { |_, id| id == current.id }
    [[l(:label_pi_board_card_no_feature), '']] + list
  end

  # The card filters of the board as hidden fields, for the forms that reload the board.
  def pi_board_card_filter_hidden_fields
    filter = @card_filter
    return ''.html_safe unless filter

    fields = filter.status_ids.map { |id| hidden_field_tag('statuses[]', id, id: nil) }
    fields << hidden_field_tag(:hide_closed, '1', id: nil) if filter.hide_closed?
    fields << hidden_field_tag(:q, filter.query, id: nil) if filter.searching?
    safe_join(fields)
  end

  # Whether the breakdown offers the lists for a task: an open task without an iteration or
  # in an iteration of this PI. A task of another PI keeps its plain text, because the request of a
  # drop always sets the iteration and would take the task out of the other PI.
  def pi_board_breakdown_assignable?(task)
    return false if task.closed? || @pi.nil?

    iteration = @context.iteration_of(task)
    iteration.nil? || @pi.iterations.any? { |candidate| candidate.id == iteration.id }
  end

  # The list for a task's person or iteration in the breakdown. It carries what the script
  # needs to send the same request as a drop on a lane: the move address, the lock version and the
  # PI. The choice "none" is the empty entry. The task's current person and iteration are always in
  # the list, also without a lane or in a locked iteration, so changing the other list keeps them,
  # and current_team keeps the task's team when the person has none.
  def pi_board_assign_select(task, kind)
    people = kind == :assignee
    current = people ? task.assigned_to : @context.iteration_of(task)
    options = pi_board_assign_options(people, current)
    choices = options.map { |name, id, _team| [name, id] }
    select_tag("assign_#{kind}_#{task.id}", options_for_select([['–', '']] + choices, current&.id),
               class: 'pi-breakdown__assign', 'aria-label': l(people ? :field_assigned_to : :label_pi_board_iteration),
               data: pi_board_assign_data(task, kind, options))
  end

  # The projects a new feature can be created in, as [name, id].
  def pi_board_feature_projects
    creator = PiBoardFeatureCreator.new(@context)
    PiBoardScope.new(@project).projects.select { |project| creator.tracker_for(project) }
                .sort_by { |project| project.name.downcase }.map { |project| [project.name, project.id] }
  end

  private

  # The people a task of the breakdown can be given to: those with a lane of their own,
  # as in the lane filter, so the person's team is known. Each as [name, id, team id].
  def pi_board_assignee_options
    return [] unless @grid

    lanes = @grid.lane_groups(everyone: false).flat_map(&:lanes).select(&:principal)
    lanes.uniq(&:principal).sort_by { |lane| lane.principal.name.to_s.downcase }.map do |lane|
      [lane.principal.name, lane.principal.id, (@context.team_of(lane.principal) || lane.team)&.id.to_s]
    end
  end

  # The iterations of the PI a task can be planned into: not the locked or closed ones.
  def pi_board_iteration_options
    return [] unless @pi

    @pi.iterations.reject(&:locked?).map { |iteration| [iteration.name, iteration.id] }
  end

  # The choices of a breakdown list (#pi_board_assign_select), with the current person or
  # iteration added when it is not among them: a person as [name, id, team id], an iteration as
  # [name, id].
  def pi_board_assign_options(people, current)
    options = people ? pi_board_assignee_options : pi_board_iteration_options
    return options unless current && options.none? { |_name, id, _team| id == current.id }

    options + [people ? [current.name, current.id, @context.team_of(current)&.id.to_s] : [current.name, current.id]]
  end

  # The data attributes of a breakdown list: what the script sends with a choice, and for a
  # person the team of each choice.
  def pi_board_assign_data(task, kind, options)
    people = kind == :assignee
    { kind: kind, issue_id: task.id, lock_version: PiBoardVersion.of(task), pi: @pi&.name,
      move_url: project_program_board_card_place_path(@project, task),
      teams: (options.to_h { |_name, id, team| [id, team] }.to_json if people),
      current_team: (@context.team_for(task)&.id.to_s if people) }
  end
end
