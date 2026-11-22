# frozen_string_literal: true

# Brings the state of a board's recently open views up to date after a change
# (PB-908, PB-909, see PiBoardPrerender), each as its user, so the board's own
# refresh finds it ready. Runs in Redmine's job queue (by default in the
# Redmine process itself) and never changes anything.
class PiBoardPrerenderJob < ApplicationJob
  include Redmine::I18n

  def perform(project_id)
    project = Project.find_by(id: project_id)
    return unless project&.module_enabled?(:program_board)

    PiBoardPrerender.views(project).each { |user_id, params| render_view(project, user_id, params) }
  end

  private

  def render_view(project, user_id, params)
    user = User.active.find_by(id: user_id)
    return unless user&.allowed_to?(:view_program_board, project)

    User.current = user
    set_language_if_valid(user.language.presence || Setting.default_language)
    view = PiBoardView.new(project, params, current_pi: false)
    return unless view.context.configured? && view.pi

    # Brings the board's state up to date, as the board's refresh would (PB-909).
    ProgramBoardsController.renderer.new(script_name: Redmine::Utils.relative_url_root)
                           .render(inline: '<% PiBoardState.for(controller, @board_view).current %>', assigns: { board_view: view })
  rescue StandardError => e
    Rails.logger.warn("PI board pre-render of project #{project.id} failed: #{e.class}: #{e.message}")
  ensure
    User.current = nil
  end
end
