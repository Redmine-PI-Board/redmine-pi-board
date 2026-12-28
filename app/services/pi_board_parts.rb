# frozen_string_literal: true

# A board's data (PiBoardData) as named parts for the browser: every card, every
# PI-Feature, every row, the order of the PI backlog, the dependency lines, the plan
# check and the frame, which is everything else (columns, texts, the order of the
# rows). Each part is JSON with a stamp of its content.
#
# A board sends the stamps of the parts it shows, and gets those that differ
# (.answer). That is right whatever the board shows: one change or an hour behind,
# answered before by another Redmine process, or nothing yet, as the page itself.
# No process needs to know what another one sent. The version of an answer names all
# parts together: with it a board can tell whether changes that it did not ask for
# (PiBoardAudience) are all it lacks.
class PiBoardParts
  Part = Data.define(:json, :stamp)
  # The parts of the data that are not in the frame.
  APART = [:rows, :backlog, :dependency_pairs, :plan_check].freeze

  # The release of the plugin. A page names the one it was opened with, as the parts may be others after an update.
  def self.release = Redmine::Plugin.find(:redmine_pi_board).version

  # The parts of a board's data without its cards and PI-Features, { name => part }.
  def self.of(data)
    { 'frame' => frame(data), **%w[backlog dependency_pairs plan_check].index_with { |name| part(name, data[name.to_sym]) } }
      .merge(data[:rows].to_h { |row| [row_name(row[:key]), part(row_name(row[:key]), row)] })
  end

  # filters: what the filters of the address add (PiBoardFilteredParts).
  def self.frame(data, filters = {})
    part('frame', data.except(*APART).merge(rows: data[:rows].pluck(:key), **filters))
  end

  # The stamp is one of the name too, so that parts which swap their contents have another version together.
  def self.part(name, content)
    json = content.to_json
    Part.new(json: json, stamp: Zlib.crc32(json, Zlib.crc32(name)).to_s(36))
  end

  def self.card_name(id) = "card-#{id}"
  def self.feature_name(id) = "feature-#{id}"
  def self.row_name(key) = "row-#{key}"

  # The answer to a board that shows parts with these stamps ({ name => stamp }):
  # the parts that differ and their stamps, null for a part that is gone, as JSON.
  # seen: what the board sends with its next check (PiBoardState::State#seen).
  def self.answer(parts, shown, seen)
    changed = parts.reject { |name, part| shown[name] == part.stamp }
    stamps = changed.transform_values(&:stamp).merge((shown.keys - parts.keys).index_with(nil))
    %({"seen":#{seen.to_json},"version":#{version(parts.each_value.map(&:stamp))},"stamps":#{stamps.to_json},) +
      %("parts":{#{changed.map { |name, part| "#{name.to_json}:#{part.json}" }.join(',')}}})
  end

  # The sum of all stamps: the same for the same parts, in every process and in whatever order. The browser works it
  # out from the stamps it has (pi_board_grid.js).
  def self.version(stamps) = stamps.sum { |stamp| stamp.to_i(36) }

  # The stamps a board sends, { name => stamp } as JSON. Without them, or if they cannot
  # be read, the board counts as showing nothing and gets everything.
  def self.shown(json)
    shown = JSON.parse(json.presence || '{}')
    shown.is_a?(Hash) ? shown : {}
  rescue JSON::ParserError
    {}
  end
end
