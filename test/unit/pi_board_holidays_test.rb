# frozen_string_literal: true

require_relative '../test_helper'

# PB-507: public holidays from the plugin setting, one per line.
class PiBoardHolidaysTest < ActiveSupport::TestCase
  def dates_of(text, year)
    PiBoardHolidays.new(text).in(Date.new(year, 1, 1)..Date.new(year, 12, 31)).map { |holiday| [holiday.date.iso8601, holiday.name] }
  end

  def test_easter_sunday_of_known_years
    { 2000 => '2000-04-23', 2024 => '2024-03-31', 2025 => '2025-04-20', 2026 => '2026-04-05',
      2027 => '2027-03-28', 2038 => '2038-04-25', 2285 => '2285-03-22' }.each do |year, date|
      assert_equal Date.iso8601(date), PiBoardHolidays.easter(year), year
    end
  end

  def test_the_three_kinds_of_line
    text = "08-01 Swiss National Day\neaster+39 Ascension Day\neaster-2 Good Friday\n2027-12-24 Christmas Eve\n"

    assert_equal [['2027-03-26', 'Good Friday'], ['2027-05-06', 'Ascension Day'], ['2027-08-01', 'Swiss National Day'],
                  ['2027-12-24', 'Christmas Eve']], dates_of(text, 2027)
    assert_equal [['2028-04-14', 'Good Friday'], ['2028-05-25', 'Ascension Day'], ['2028-08-01', 'Swiss National Day']],
                 dates_of(text, 2028), 'a single date is a holiday in its year only'
  end

  def test_the_swiss_holidays_of_2027
    assert_equal %w[2027-01-01 2027-01-02 2027-03-26 2027-03-29 2027-05-06 2027-05-17 2027-08-01 2027-12-25 2027-12-26],
                 dates_of(PiBoardHolidays::SWISS, 2027).map(&:first)
  end

  def test_lines_that_are_no_holiday_are_left_out_and_named
    holidays = PiBoardHolidays.new("13-01 No month\n02-30 No day\nchristmas\n2027-02-30 No date\n\n 12-25 Christmas Day ")

    assert_equal ['13-01 No month', '02-30 No day', 'christmas', '2027-02-30 No date'], holidays.invalid
    assert holidays.include?(Date.new(2027, 12, 25)), 'surrounding blanks do not matter'
  end

  def test_the_29th_of_february_only_in_leap_years
    assert_equal [['2028-02-29', 'Leap day']], dates_of('02-29 Leap day', 2028)
    assert_empty dates_of('02-29 Leap day', 2027)
  end

  def test_switched_off_there_are_no_holidays
    holidays = PiBoardHolidays.new(PiBoardHolidays::SWISS, enabled: false)

    assert_not holidays.include?(Date.new(2027, 8, 1))
    assert_empty holidays.in(Date.new(2027, 1, 1)..Date.new(2027, 12, 31))
  end

  def test_a_range_across_new_year
    assert_equal [['2026-12-25', 'Christmas Day'], ['2027-01-01', "New Year's Day"]],
                 PiBoardHolidays.new("12-25 Christmas Day\n01-01 New Year's Day")
                                .in(Date.new(2026, 12, 20)..Date.new(2027, 1, 5)).map { |h| [h.date.iso8601, h.name] }
  end

  def test_the_settings_use_the_swiss_holidays_while_the_list_is_blank_and_start_switched_off
    settings = PiBoardSettings.new('holidays' => '')

    assert_equal PiBoardHolidays::SWISS, settings.holidays_text
    assert_not settings.holidays_enabled?
    assert_not settings.holidays.include?(Date.new(2027, 8, 1))
  end
end
