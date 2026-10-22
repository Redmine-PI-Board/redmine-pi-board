class ProgramBoardsController < ApplicationController
  menu_item :program_board
  before_action :find_project_by_project_id, :authorize

  def show
  end
end
