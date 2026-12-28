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
    cards, features = %w[card feature].map { |kind| parts.select { |name, _| name.start_with?("#{kind}-") }.to_h { |_, part| [part['id'].to_s, part] } }
    parts['frame'].merge('cards' => cards, 'features' => features, 'rows' => parts['frame']['rows'].map { |key| parts["row-#{key}"] },
                         **parts.slice('backlog', 'dependency_pairs', 'plan_check'))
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

  # The PI-Features of the feature panel and the PI backlog, in their order.
  def shown_features
    data = board_data
    data['backlog']['features'].map { |id| data['features'][id.to_s] }
  end

  # A PI-Feature of the feature panel and the PI backlog, or nil.
  def feature_data(feature)
    board_data['features'][feature.id.to_s]
  end

  # What the plan check lists, as the browser puts it together (pi_board_plan_check.js), by check and in the order of
  # the checks: { check => [[issue or nil, text], ...] }.
  def findings(data = board_data)
    of_cards = data['cards'].values.flat_map { |card| card['findings'].map { |kind, text| [kind, card['id'], text || card['subject']] } }
    of_plan = data['plan_check'].map { |finding| [finding['kind'], finding['id'], finding['text']] }
    by_kind = (of_cards + of_plan).group_by(&:first).transform_values { |all| all.map { |_, id, text| [id, text] } }
    by_kind.slice(*PiBoardPlanCheck::KINDS.map(&:to_s))
  end

  # The cards of the PI backlog: under their PI-Feature, then those without one.
  def backlog_card_ids
    shown_features.flat_map { |feature| feature['cards'] } + board_data['backlog']['others'].to_a
  end

  # Where two pieces of data differ: [[path, expected, actual], ...], a few.
  def differences(expected, actual, path = [], found = [])
    return found if found.size >= 5 || expected == actual

    if expected.is_a?(Hash) && actual.is_a?(Hash)
      (expected.keys | actual.keys).each { |key| differences(expected[key], actual[key], path + [key], found) }
    elsif expected.is_a?(Array) && actual.is_a?(Array) && expected.size == actual.size
      expected.each_index { |index| differences(expected[index], actual[index], path + [index], found) }
    else
      found << [path.join('.'), expected.to_s.first(300), actual.to_s.first(300)]
    end
    found
  end
end
