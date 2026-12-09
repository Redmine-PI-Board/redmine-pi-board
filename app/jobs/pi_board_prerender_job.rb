# frozen_string_literal: true

# Brings the state of a board's recently open views up to date after a change
# (see PiBoardPrerender), each as its user, so the board's own
# refresh finds it ready. Runs in Redmine's job queue (by default in the
# Redmine process itself) and never changes anything.
class PiBoardPrerenderJob < ApplicationJob
  include Redmine::I18n

  def perform(project_id)
    project = Project.find_by(id: project_id)
    return unless project&.module_enabled?(:program_board)

    PiBoardPrerender.views(project).each { |user_id, params, language| render_view(project, user_id, params, language) }
  end

  private

  # language: the one the board was shown in, which for a user without a
  # language of their own is the browser's.
  def render_view(project, user_id, params, language)
    # Like a request, each view starts without cached answers of the database (a job has Rails'
    # query cache for all of its run). With the answers of the view before it, a view would read
    # the change log anew but an issue that changed meanwhile from the cache, and keep the old
    # plan under the number of the new change.
    ActiveRecord::Base.clear_query_caches_for_current_thread
    user = User.active.find_by(id: user_id)
    return unless user&.allowed_to?(:view_program_board, project)

    User.current = user
    set_language_if_valid(language)
    view = PiBoardView.new(project, params, current_pi: false)
    return unless view.context.configured? && view.pi

    # Brings the board's state up to date, as the board's refresh would.
    PiBoardState.background(view).current
  rescue StandardError => e
    Rails.logger.warn("PI board pre-render of project #{project.id} failed: #{e.class}: #{e.message}")
  ensure
    User.current = nil
  end
end
