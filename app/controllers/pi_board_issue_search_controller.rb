# The suggestions of the relation form on an issue's page: issues whose number
# contains the typed digits, or whose subject contains the typed text. It answers
# like Redmine's own issue autocompletion (same visibility, same JSON), which
# only finds an issue by its complete number.
class PiBoardIssueSearchController < ApplicationController
  LIMIT = 10

  before_action :find_project

  def index
    query = params[:term].to_s.strip.delete_prefix('#')
    scope = Issue.cross_project_scope(@project, params[:scope] == 'all' ? 'all' : nil).includes(:tracker).visible
    scope = scope.where.not(id: params[:issue_id].to_i) if params[:issue_id].present?
    render json: format_issues(query.empty? ? recent(scope) : matches(scope, query))
  end

  private

  def recent(scope)
    scope.order(id: :desc).limit(LIMIT).to_a
  end

  # The issue with exactly that number first, then the others, newest first.
  def matches(scope, query)
    issues = matching(scope, query).order(id: :desc).limit(LIMIT).to_a
    exact = query.match?(/\A\d+\z/) ? scope.find_by(id: query.to_i) : nil
    issues = [exact] + (issues - [exact]) if exact
    issues.first(LIMIT)
  end

  def matching(scope, query)
    pattern = "%#{Issue.sanitize_sql_like(query)}%"
    conditions = ["LOWER(#{Issue.table_name}.subject) LIKE LOWER(:pattern)"]
    conditions << "CAST(#{Issue.table_name}.id AS #{id_cast_type}) LIKE :pattern" if query.match?(/\A\d+\z/)
    scope.where(conditions.join(' OR '), pattern: pattern)
  end

  # PostgreSQL's CAST(... AS CHAR) cuts to one character.
  def id_cast_type
    Redmine::Database.postgresql? ? 'TEXT' : 'CHAR'
  end

  def find_project
    @project = Project.find(params[:project_id]) if params[:project_id].present?
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  def format_issues(issues)
    issues.map do |issue|
      { 'id' => issue.id, 'label' => "#{issue.tracker} ##{issue.id}: #{issue.subject.to_s.truncate(255)}",
        'value' => issue.id }
    end
  end
end