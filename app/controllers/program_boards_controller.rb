class ProgramBoardsController < ApplicationController
  menu_item :program_board
  before_action :find_project_by_project_id, :authorize

  def show
    @context = PiBoardContext.new(@project)
    @permissions = PiBoardPermissions.new(@project)
  end
end
