# frozen_string_literal: true

# The board's data in controller tests: what the server sends the
# browser to draw, from the board's page (#pi-board-data) or from its refresh.
# How the browser draws it is tested in test/system.
module PiBoardDataSupport
  def board_data
    body = if response.media_type == 'application/json'
             response.body
           else
             css_select('script#pi-board-data').first&.text
           end
    assert body, 'the response has no board data'
    assemble_board(JSON.parse(body)['parts'])
  end

  # The data as the browser puts it together from the parts (pi_board_grid.js).
  def assemble_board(parts)
    cards = parts.select { |name, _| name.start_with?('card-') }.to_h { |_, card| [card['id'].to_s, card] }
    parts['frame'].merge('cards' => cards, 'rows' => parts['frame']['rows'].map { |key| parts["row-#{key}"] },
                         'panels' => parts.slice('features'), **parts.slice('backlog', 'dependency_pairs', 'plan_check'))
  end

  # The data of a task's card, or nil if the board does not have it or its filters hide it.
  def card_data(task)
    data = board_data
    data['cards'][task.id.to_s] unless data['hidden'].to_a.include?(task.id)
  end

  # A card's URL of a kind ('issue', 'move', 'panel', 'dependencies',
  # 'carry_over') from the board's patterns, as the browser makes it; nil
  # without a pattern.
  def card_url(kind, task)
    urls = board_data['urls']
    urls[kind]&.sub(urls['id'], task.id.to_s)
  end

  # The rows of the grid with cells (teams, or people's lanes).
  def lane_rows
    board_data['rows'].select { |row| row['cells'] }
  end

  # The names of the rows of a type: 'team' (teams view), 'lane' or 'group' (a
  # team's header in the people view).
  def row_names(type)
    board_data['rows'].select { |row| row['type'] == type }.pluck('name')
  end

  def cells_data
    lane_rows.flat_map { |row| row['cells'] }
  end

  # The cell that shows a task, or nil.
  def cell_of(task)
    cells_data.find { |cell| cell['cards'].include?(task.id) }
  end

  # The issue numbers of the cards the grid's cells show, in order.
  def grid_card_ids
    cells_data.flat_map { |cell| cell['cards'] }
  end

  # A panel the data brings along as HTML, for assert_select(panel('features'), selector).
  def panel(name)
    Nokogiri::HTML5.fragment(board_data['panels'][name].to_s)
  end

  # What the plan check lists, as the browser puts it together (pi_board_plan_check.js), by check and in the order of
  # the checks: { check => [[issue or nil, text], ...] }.
  def findings(data = board_data)
    of_cards = data['cards'].values.flat_map { |card| card['findings'].map { |kind, text| [kind, card['id'], text || card['subject']] } }
    of_plan = data['plan_check'].map { |finding| [finding['kind'], finding['id'], finding['text']] }
    by_kind = (of_cards + of_plan).group_by(&:first).transform_values { |all| all.map { |_, id, text| [id, text] } }
    by_kind.slice(*PiBoardPlanCheck::KINDS.map(&:to_s))
  end

  def backlog_card_ids
    board_data['backlog']['groups'].flat_map { |group| group['cards'] }
  end
end
