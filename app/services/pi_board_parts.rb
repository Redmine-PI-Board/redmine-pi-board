# frozen_string_literal: true

# A board's data (PiBoardData) as named parts for the browser: every card, every
# row, the PI backlog, the dependency lines, the two panels and the frame, which is
# everything else (columns, texts, the order of the rows). Each part is JSON with a
# stamp of its content.
#
# A board sends the stamps of the parts it shows, and gets those that differ
# (.answer). That is right whatever the board shows: one change or an hour behind,
# answered before by another Redmine process, or nothing yet, as the page itself.
# No process needs to know what another one sent.
class PiBoardParts
  Part = Data.define(:json, :stamp)
  # The parts of the data that are not in the frame.
  APART = [:cards, :rows, :backlog, :dependency_pairs, :panels].freeze

  # { name => part } of a board's data; with cards ({ id => card }) and rows, of
  # these only.
  def self.of(data, cards: data[:cards], rows: data[:rows])
    board(data).merge(data[:panels].to_h { |name, panel| [name.to_s, part(panel)] },
                      cards.to_h { |id, card| [card_name(id), part(card)] }, rows.to_h { |row| [row_name(row[:key]), part(row)] })
  end

  # The parts that say what is where on the board.
  def self.board(data)
    { 'frame' => data.except(*APART).merge(rows: data[:rows].pluck(:key)), 'backlog' => data[:backlog],
      'dependency_pairs' => data[:dependency_pairs] }.transform_values { |content| part(content) }
  end

  def self.part(content)
    json = content.to_json
    Part.new(json: json, stamp: Zlib.crc32(json).to_s(36))
  end

  def self.card_name(id) = "card-#{id}"
  def self.row_name(key) = "row-#{key}"

  # The answer to a board that shows parts with these stamps ({ name => stamp }):
  # the parts that differ and their stamps, null for a part that is gone, as
  # JSON; nil if none differs.
  def self.answer(parts, shown)
    changed = parts.reject { |name, part| shown[name] == part.stamp }
    gone = shown.keys - parts.keys
    return if changed.empty? && gone.empty?

    stamps = changed.transform_values(&:stamp).merge(gone.index_with(nil))
    %({"stamps":#{stamps.to_json},"parts":{#{changed.map { |name, part| "#{name.to_json}:#{part.json}" }.join(',')}}})
  end

  # The stamps a board sends, { name => stamp } as JSON. Without them, or if they cannot
  # be read, the board counts as showing nothing and gets everything.
  def self.shown(json)
    shown = JSON.parse(json.presence || '{}')
    shown.is_a?(Hash) ? shown : {}
  rescue JSON::ParserError
    {}
  end
end
