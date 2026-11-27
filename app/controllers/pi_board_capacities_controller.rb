# frozen_string_literal: true

# The capacity table of a PI: each person's capacity per iteration, grouped by
# team. Everyone who may view the board may read it; "Manage capacity" edits it.
class PiBoardCapacitiesController < ApplicationController
  menu_item :program_board
  helper :program_boards
  before_action :find_project_by_project_id, :authorize
  before_action :load_capacities

  MAX_UPLOAD = 5 * 1024 * 1024 # bytes; the simplified sheet is a few kilobytes

  def show
  end

  # PB-508: the capacity table as a CSV file in the layout of the import, as a template.
  def template
    send_data PiBoardCapacityTemplate.new(@capacities).to_csv, type: 'text/csv; charset=utf-8',
              filename: "capacity-#{@pi.name}.csv"
  end

  # PB-508: reads the uploaded sheet and shows what an import would change; saves nothing.
  # A file that cannot be read gives the preview with a warning about the file.
  def import
    file = params[:file]
    return import_failed(l(:text_pi_board_import_no_file)) unless file.respond_to?(:read)

    @overwrite = params[:mode] == 'overwrite'
    @rows, problem = read_upload(file)
    @import = PiBoardCapacityImport.new(@capacities, @rows, overwrite: @overwrite, file_problem: problem)
    render :import
  end

  # PB-508: saves the importable values of the previewed sheet. The sheet's rows come
  # back with the preview, so what is saved is what was shown, checked again against
  # the current capacities. The capacity table then shows what was imported and every warning.
  def import_confirm
    rows = JSON.parse(params[:rows].to_s)
    raise JSON::ParserError unless rows.is_a?(Array) && rows.all?(Array)

    @import = PiBoardCapacityImport.new(@capacities, rows.map { |row| row.map(&:to_s) }, overwrite: params[:mode] == 'overwrite')
    @import.save
    render :show
  rescue JSON::ParserError
    import_failed(l(:text_pi_board_import_failed))
  end

  def update
    @errors = @capacities.update(params.fetch(:capacities, {}).to_unsafe_h)
    if @errors.empty?
      flash[:notice] = l(:notice_successful_update)
      redirect_to project_pi_board_capacity_path(@project, pi: @pi.name)
    else
      render :show, status: :unprocessable_content
    end
  end

  private

  # [the rows of the uploaded file, nil] or [[], why it cannot be read].
  def read_upload(file)
    return [[], l(:text_pi_board_import_too_large)] if file.size > MAX_UPLOAD

    [PiBoardSpreadsheet.rows(file.read, file.original_filename), nil]
  rescue PiBoardSpreadsheet::Unreadable
    [[], l(:text_pi_board_import_unreadable)]
  end

  def import_failed(message)
    flash[:error] = message
    redirect_to project_pi_board_capacity_path(@project, pi: @pi.name)
  end

  # Without a configured board or a PI there is nothing to show but the
  # board's own notice.
  def load_capacities
    @context = PiBoardContext.new(@project)
    @permissions = PiBoardPermissions.new(@project)
    @pi = (@context.pi(params[:pi]) || @context.current_pi) if @context.configured?
    return redirect_to project_program_board_path(@project) unless @pi

    @capacities = PiBoardCapacities.new(@context, @pi)
    previous_pi = @context.pi_before(@pi)
    @previous_capacities = PiBoardCapacities.new(@context, previous_pi) if previous_pi
  end
end
