# Searches the tasks a board shows for its PI, over all teams, by number or
# subject (PB-601): the candidates of a new dependency.
class PiBoardTaskSearch
  include Redmine::I18n

  LIMIT = 20

  def initialize(grid)
    @grid = grid
  end

  # Matching tasks by issue number, as hashes ready for JSON. Nothing for a
  # blank query.
  def search(query, exclude: nil)
    term = query.to_s.strip.delete_prefix('#').downcase
    return [] if term.empty?

    entries.select { |task, _, _| task.id != exclude && matches?(task, term) }
           .sort_by { |task, _, _| task.id }.first(LIMIT)
           .map { |task, team, iteration| result(task, team, iteration) }
  end

  private

  def matches?(task, term)
    task.id.to_s.include?(term) || task.subject.downcase.include?(term)
  end

  def entries
    @grid.teams.flat_map do |team|
      @grid.iterations.flat_map { |iteration| @grid.cards(team, iteration).map { |task| [task, team, iteration] } }
    end
  end

  def result(task, team, iteration)
    { id: task.id, subject: task.subject,
      team: team ? team.name : l(:label_pi_board_no_team),
      iteration: iteration ? iteration.name : l(:label_pi_board_unplanned) }
  end
end