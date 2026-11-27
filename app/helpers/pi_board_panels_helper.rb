# frozen_string_literal: true

# The feature panel and the plan check of a board as items (PB-909): each
# PI-Feature and each finding is one piece of HTML with a place in the order, so
# an update by changes replaces only the items a change affects and puts the
# panel together again (PiBoardState). A full build uses the same items.
module PiBoardPanelsHelper
  # The checks whose findings are about one task each: the panel groups them by person and iteration (PB-220).
  GROUPED_KINDS = [:no_estimate, :no_assignee, :no_feature, :no_iteration, :dependency_red, :dependency_orange, :forecast].freeze

  # { feature id => { order:, html: } } for the entries of a feature panel.
  def pi_board_feature_items(features)
    features.entries.to_h do |entry|
      [entry.issue.id, { order: @context.work_order_key(entry.issue), html: pi_board_feature_item(entry) }]
    end
  end

  # The feature panel (PB-401) from its items.
  def pi_board_features_panel(items)
    list = items.values.sort_by { |item| item[:order] }.pluck(:html)
    safe_join([tag.h3(l(:label_pi_board_features)),
               list.empty? ? tag.p(l(:text_pi_board_no_features), class: 'nodata') : tag.ul(safe_join(list), class: 'pi-features')])
  end

  # { finding key => { kind:, order:, issue:, team:, person:, iteration:, html: } }
  # for the findings of a plan check.
  def pi_board_plan_check_items(plan_check)
    ids = plan_check.findings.filter_map { |finding| finding.issue.try(:assigned_to_id) }.uniq
    names = Principal.where(id: ids).to_h { |person| [person.id, person.name] }
    plan_check.findings.to_h do |finding|
      [PiBoardPlanCheck.key(finding), { kind: finding.kind, order: plan_check.order_of(finding),
                                        issue: finding.issue&.id, team: finding.team&.id, person: finding.person&.id,
                                        iteration: finding.iteration&.id, html: pi_board_plan_check_item(finding) }
                                       .merge(pi_board_finding_group(finding, plan_check, names))]
    end
  end

  # The plan check panel (PB-801) from its items: the number of findings, then
  # each check with its findings.
  def pi_board_plan_check_panel(items)
    count = items.size
    summary = tag.summary(class: 'pi-plan-check__summary') do
      safe_join(["#{l(:label_pi_board_plan_check)}: ",
                 tag.span(count.zero? ? l(:text_pi_board_plan_check_none) : l(:label_pi_board_plan_check_count, count: count),
                          class: ['pi-plan-check__count', { 'pi-plan-check__count--findings' => count.positive? }])])
    end
    checks = items.values.group_by { |item| item[:kind] }.sort_by { |kind, _| PiBoardPlanCheck::KINDS.index(kind) }
                  .map do |kind, kind_items|
      label = l(:"label_pi_board_check_#{kind}")
      # The script folds a check and counts what its filter leaves (PB-220): it needs the kind and the bare name.
      safe_join([tag.h4("#{label} (#{kind_items.size})", class: 'pi-plan-check__check', data: { kind: kind, label: label }),
                 pi_board_plan_check_findings(kind_items)])
    end
    safe_join([summary, *checks])
  end

  private

  # The group a task finding is listed under, "person, iteration", and its place among the groups.
  def pi_board_finding_group(finding, plan_check, names)
    return {} unless GROUPED_KINDS.include?(finding.kind) && finding.issue

    iteration = plan_check.iteration_of(finding.issue)
    person = names[finding.issue.assigned_to_id]
    { group: "#{person || l(:label_pi_board_unassigned)}, #{iteration ? iteration.name : l(:label_pi_board_unplanned)}",
      group_order: [iteration ? plan_check.grid.columns.index(iteration) || 0 : -1, person.to_s] }
  end

  # The findings of a check: the tasks of one person in one iteration are folded into a group, the rest is listed as before.
  def pi_board_plan_check_findings(kind_items)
    grouped, loose = kind_items.sort_by { |item| item[:order] }.partition { |item| item[:group] }
    folded, single = grouped.group_by { |item| item[:group] }.partition { |_, members| members.size > 1 }
    parts = folded.sort_by { |_, members| members.first[:group_order] }.map do |group, members|
      tag.details(class: 'pi-plan-check__group') do
        safe_join([tag.summary("#{group} (#{members.size})"),
                   tag.ul(safe_join(members.pluck(:html)), class: 'pi-plan-check__findings')])
      end
    end
    rest = (loose + single.flat_map(&:last)).sort_by { |item| item[:order] }
    parts << tag.ul(safe_join(rest.pluck(:html)), class: 'pi-plan-check__findings') unless rest.empty?
    safe_join(parts)
  end

  def pi_board_feature_item(entry)
    feature = entry.issue
    priority, priority_key = @context.feature_priority_of(feature)
    # The project, priority and planned state let the panel sort, group and filter the features (PB-407).
    tag.li(class: ['pi-feature', { 'pi-feature--spillover' => entry.spillover }],
           data: { feature_id: feature.id, task_ids: entry.task_ids.join(','), project_id: feature.project_id,
                   project: feature.project.name, priority: priority, priority_key: priority_key.to_s,
                   planned: entry.planned_state }, style: "--pi-feature-color: #{entry.color}") do
      breakdown_url = project_program_board_feature_breakdown_path(@project, feature, pi: @pi&.name)
      safe_join([pi_board_feature_head(entry),
                 tag.button(feature.subject, type: 'button', class: 'pi-feature__select', 'aria-pressed': 'false'),
                 tag.button(pi_board_text(:label_pi_board_breakdown), type: 'button', class: 'pi-feature__breakdown',
                                                                       data: { breakdown_url: breakdown_url }),
                 tag.span("#{l(:label_pi_board_feature_tasks, count: entry.task_count)} · #{pi_board_days(entry.estimate)}",
                          class: 'pi-feature__stats')])
    end
  end

  # The swatch, the number and, for a feature of another PI, its PI.
  def pi_board_feature_head(entry)
    pi = if entry.spillover
           tag.span(entry.pi_name || l(:label_pi_board_feature_no_pi), class: 'pi-feature__pi',
                                                                        title: pi_board_text(:text_pi_board_feature_other_pi))
         end
    tag.span(class: 'pi-feature__head') do
      safe_join([tag.span('', class: 'pi-feature__swatch', 'aria-hidden': 'true'),
                 link_to("##{entry.issue.id}", pi_board_issue_path(entry.issue), class: 'pi-feature__id'), pi].compact)
    end
  end

  def pi_board_plan_check_item(finding)
    target = pi_board_finding_target(finding)
    tag.li(class: 'pi-plan-check__finding', data: target || {}) do
      action = if target
                 tag.button(pi_board_text(:label_pi_board_plan_check_show), type: 'button', class: 'pi-plan-check__show')
               elsif finding.kind == :no_tasks
                 tag.button(pi_board_text(:label_pi_board_breakdown), type: 'button', class: 'pi-plan-check__breakdown',
                            data: { breakdown_url: project_program_board_feature_breakdown_path(@project, finding.issue, pi: @pi&.name) })
               end
      safe_join([(link_to("##{finding.issue.id}", pi_board_issue_path(finding.issue)) if finding.issue),
                 pi_board_finding_text(finding), action].compact, ' ')
    end
  end
end
