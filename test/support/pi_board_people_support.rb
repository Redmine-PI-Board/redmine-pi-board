# frozen_string_literal: true

# The people view of a board of PiBoardBacklogBoard in the browser tests: a "Team" field for people,
# and members of the board's project in the teams given.
module PiBoardPeopleSupport
  # Yields a member per team given, in that order, with the board's settings plus the field.
  # extra: more settings of the plugin.
  def with_people(board, *teams, extra: {})
    field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Alpha Beta])
    people = teams.map do |team|
      board.member.tap { |user| user.update!(custom_field_values: { field.id.to_s => team }) }
    end
    with_board_settings(board, { 'person_team_field_id' => field.id.to_s }.merge(extra)) { yield(*people) }
  end
end
