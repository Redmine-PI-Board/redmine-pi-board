# frozen_string_literal: true

# Searches the tasks a board shows for its PI, over all teams, by number or
# subject: the candidates of a new dependency. The database finds the
# matching candidates, and only those are placed on the board to name their
# team and iteration, so a search costs the same on every size of board.
class PiBoardTaskSearch
  include Redmine::I18n

  LIMIT = 20
  # Matches looked at: candidates that are not on the board (a task planned for
  # another PI) take no place among the LIMIT shown.
  CANDIDATES = 200

  def initialize(grid)
    @grid = grid
  end

  # What a query searches for: without "#" and in lower case; empty for a blank query.
  # PiBoardFeatureSearch searches the same way.
  def self.term(query) = query.to_s.strip.delete_prefix('#').downcase

  # The issues among issues whose subject contains the term or whose whole number it is.
  def self.matching(issues, term)
    by_subject = issues.where("LOWER(#{Issue.table_name}.subject) LIKE ?", "%#{Issue.sanitize_sql_like(term)}%")
    number = Integer(term, 10, exception: false)
    number ? by_subject.or(issues.where(id: number)) : by_subject
  end

  # Matching tasks as hashes ready for JSON: by the whole issue number, with or
  # without "#", or by any part of the subject. Nothing for a blank query.
  def search(query, exclude: nil)
    term = self.class.term(query)
    return [] if term.empty?

    ids = self.class.matching(@grid.candidate_tasks.where.not(id: exclude), term).order(:id).limit(CANDIDATES).pluck(:id)
    return [] if ids.empty?

    PiBoardGrid.new(@grid.context, @grid.pi, @grid.scope, ids: ids).placed_cards
               .sort_by { |task, _, _| task.id }.first(LIMIT)
               .map { |task, team, iteration| result(task, team, iteration) }
  end

  private

  def result(task, team, iteration)
    { id: task.id, subject: task.subject,
      team: team ? team.name : l(:label_pi_board_no_team),
      iteration: iteration ? iteration.name : l(:label_pi_board_unplanned) }
  end
end
