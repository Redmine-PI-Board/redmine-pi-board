# frozen_string_literal: true

# The feature panel and the plan check of a board as items (PB-909): each
# PI-Feature and each finding is one piece of HTML with a place in the order, so
# an update by changes replaces only the items a change affects and puts the
# panel together again (PiBoardStateHelper). A full build uses the same items.
module PiBoardPanelsHelper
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
    plan_check.findings.to_h do |finding|
      [PiBoardPlanCheck.key(finding), { kind: finding.kind, order: plan_check.order_of(finding),
                                        issue: finding.issue&.id, team: finding.team&.id, person: finding.person&.id,
                                        iteration: finding.iteration&.id, html: pi_board_plan_check_item(finding) }]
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
      safe_join([tag.h4("#{l(:"label_pi_board_check_#{kind}")} (#{kind_items.size})", class: 'pi-plan-check__check'),
                 tag.ul(safe_join(kind_items.sort_by { |item| item[:order] }.pluck(:html)),
                        class: 'pi-plan-check__findings')])
    end
    safe_join([summary, *checks])
  end

  private

  def pi_board_feature_item(entry)
    feature = entry.issue
    tag.li(class: ['pi-feature', { 'pi-feature--spillover' => entry.spillover }],
           data: { feature_id: feature.id, task_ids: entry.task_ids.join(',') }, style: "--pi-feature-color: #{entry.color}") do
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
