# frozen_string_literal: true

# The feature panel of a board: each PI-Feature is one piece of HTML with a place in the order.
#
# The HTML is written with Rails' tag helpers on a view of its own, which needs
# no request and no controller. Everything a user typed is escaped by them.
class PiBoardPanels
  include Redmine::I18n

  # A view class without templates, for the tag helpers.
  HTML = ActionView::Base.with_empty_template_cache

  delegate :tag, :safe_join, :link_to, to: :@html

  # view: the PiBoardView the panels belong to. urls: the paths (PiBoardUrls).
  def initialize(view, urls, texts, kept:)
    @project = view.project
    @context = view.context
    @pi = view.pi
    @urls = urls
    @texts = texts
    @kept = kept
    @html = HTML.new(ActionView::LookupContext.new([]), {}, nil)
  end

  # { feature id => { order:, html: } } for these entries of a feature panel.
  def feature_items(entries)
    entries.to_h do |entry|
      [entry.issue.id, { order: @context.work_order_key(entry.issue), html: @kept.piece([:feature, entry.issue.id], entry) { feature_item(entry) } }]
    end
  end

  # The feature panel from its items.
  def features_panel(items)
    list = items.values.sort_by { |item| item[:order] }.pluck(:html)
    list.empty? ? tag.p(l(:text_pi_board_no_features), class: 'nodata') : tag.ul(safe_join(list), class: 'pi-features')
  end

  private

  def feature_item(entry)
    feature = entry.issue
    priority, priority_key = @context.feature_priority_of(feature)
    # The project, priority and planned state let the panel sort, group and filter the features.
    tag.li(class: ['pi-feature', { 'pi-feature--spillover' => entry.spillover }],
           data: { feature_id: feature.id, task_ids: entry.task_ids.join(','), project_id: feature.project_id,
                   project: feature.project.name, priority: priority, priority_key: priority_key.to_s,
                   planned: entry.planned_state }, style: "--pi-feature-color: #{entry.color}") do
      safe_join([feature_head(entry),
                 tag.button(feature.subject, type: 'button', class: 'pi-feature__select', 'aria-pressed': 'false'),
                 tag.button(@texts.text(:label_pi_board_breakdown), type: 'button', class: 'pi-feature__breakdown',
                                                                    data: { breakdown_url: breakdown_path(feature) }),
                 tag.span("#{l(:label_pi_board_feature_tasks, count: entry.task_count)} · #{@texts.days(entry.estimate)}",
                          class: 'pi-feature__stats')])
    end
  end

  # The swatch, the number and, for a feature of another PI, its PI.
  def feature_head(entry)
    pi = if entry.spillover
           tag.span(entry.pi_name || l(:label_pi_board_feature_no_pi), class: 'pi-feature__pi',
                                                                        title: @texts.text(:text_pi_board_feature_other_pi))
         end
    tag.span(class: 'pi-feature__head') do
      safe_join([tag.span('', class: 'pi-feature__swatch', 'aria-hidden': 'true'),
                 link_to("##{entry.issue.id}", issue_path(entry.issue), class: 'pi-feature__id'), pi].compact)
    end
  end

  def breakdown_path(feature)
    @urls.project_program_board_feature_breakdown_path(@project, feature, pi: @pi&.name)
  end

  # The path of an issue with one route lookup per panel: the plan check of a
  # large board lists over a thousand issues.
  def issue_path(issue)
    "#{@issues_path ||= @urls.issue_path(0).delete_suffix('0')}#{issue.id}"
  end
end
