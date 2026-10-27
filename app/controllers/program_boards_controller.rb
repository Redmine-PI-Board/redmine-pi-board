class ProgramBoardsController < ApplicationController
  before_action :find_project
  before_action :authorize

  def show
    @weeks_count = 5
    @lanes = %w[A B]
  end

  private

  def find_project
    @project = Project.find(params[:project_id])
  end
end
