# frozen_string_literal: true

# Public holidays (PB-507): days nobody works, kept in the plugin settings and
# valid for every project. Whatever counts working days (the forecast, the
# share of a person's presence) skips them like Redmine's non-working week
# days, so a holiday never reduces a capacity, which is net of holidays already.
#
# The setting holds one holiday per line:
#   MM-DD name        every year on that day, e.g. "08-01 Swiss National Day"
#   easter+N name     N days after Easter Sunday, or before with "-", e.g. "easter+39 Ascension Day"
#   YYYY-MM-DD name   on that day only, e.g. "2027-12-24 Christmas Eve"
class PiBoardHolidays
  Holiday = Data.define(:date, :name)

  # The holidays most Swiss cantons share; an administrator adds or removes lines.
  SWISS = <<~TEXT
    01-01 New Year's Day
    01-02 Berchtold's Day
    easter-2 Good Friday
    easter+1 Easter Monday
    easter+39 Ascension Day
    easter+50 Whit Monday
    08-01 Swiss National Day
    12-25 Christmas Day
    12-26 St Stephen's Day
  TEXT

  LINE = /\A(?:(?<month_day>\d{2}-\d{2})|easter(?<offset>[+-]\d{1,3})|(?<date>\d{4}-\d{2}-\d{2}))\s+(?<name>\S.*)\z/

  # Easter Sunday of a year in the Gregorian calendar (the anonymous algorithm,
  # Meeus/Jones/Butcher).
  def self.easter(year)
    a = year % 19
    b, c = year.divmod(100)
    d, e = b.divmod(4)
    g = ((8 * b) + 13) / 25
    h = ((19 * a) + b - d - g + 15) % 30
    i, k = c.divmod(4)
    l = (32 + (2 * e) + (2 * i) - h - k) % 7
    m = (a + (11 * h) + (19 * l)) / 433
    month, day = (h + l - (7 * m) + 114).divmod(31)
    Date.new(year, month, day + 1)
  end

  # text: the lines of the setting; enabled: whether the board uses holidays at all.
  def initialize(text, enabled: true)
    @enabled = enabled
    @rules = []
    @invalid = []
    text.to_s.each_line.map(&:strip).reject(&:empty?).each { |line| parse(line) }
  end

  def enabled? = @enabled

  # The lines that are no holiday, for the settings page.
  attr_reader :invalid

  # The holidays within a date range, earliest first; none when holidays are off.
  def in(dates)
    return [] unless @enabled && dates

    dates.first.year.upto(dates.last.year).flat_map { |year| of_year(year) }
         .select { |holiday| dates.cover?(holiday.date) }.sort_by(&:date)
  end

  def include?(date)
    @enabled && of_year(date.year).any? { |holiday| holiday.date == date }
  end

  private

  def of_year(year)
    (@years ||= {})[year] ||= @rules.filter_map { |rule| rule.call(year) }.freeze
  end

  def parse(line)
    match = LINE.match(line)
    rule = match && rule_of(match)
    rule ? @rules << rule : @invalid << line
  end

  # A lambda from a year to that year's Holiday (or nil), or nil for an impossible date.
  def rule_of(match)
    name = match[:name]
    if match[:month_day]
      month, day = match[:month_day].split('-').map(&:to_i)
      return unless Date.valid_date?(2000, month, day) # a leap year, so 02-29 is accepted

      ->(year) { Holiday.new(date: Date.new(year, month, day), name: name) if Date.valid_date?(year, month, day) }
    elsif match[:offset]
      offset = match[:offset].to_i
      ->(year) { Holiday.new(date: self.class.easter(year) + offset, name: name) }
    else
      date = Date.iso8601(match[:date])
      ->(year) { Holiday.new(date: date, name: name) if date.year == year }
    end
  rescue Date::Error
    nil
  end
end
