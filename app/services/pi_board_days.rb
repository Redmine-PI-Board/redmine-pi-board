# frozen_string_literal: true

# Days as people type them on the board and in a capacity sheet: a
# number with a decimal point or comma, such as "2", "1.5", "0,5" or ".5".
module PiBoardDays
  FORMAT = /\A(?:\d+(?:[.,]\d+)?|[.,]\d+)\z/
  # The board shows days to a hundredth.
  DECIMALS = 2

  # The days of a text as a number, or nil if the text is blank or no number.
  def self.parse(text)
    text = text.to_s.strip
    text.tr(',', '.').to_f if text.match?(FORMAT)
  end

  # Whether a text is something other than blank or days.
  def self.invalid?(text)
    text.to_s.strip.present? && parse(text).nil?
  end

  # Whether a text has more decimals than the board shows, so it would not be shown as typed.
  def self.too_fine?(text)
    days = parse(text)
    days.present? && days != days.round(DECIMALS)
  end

  # The sum of days; nil counts for nothing. Rounded only to drop the noise of floating point
  # numbers: three times 0.1 is a little more than 0.3, which would be over a capacity of 0.3.
  def self.sum(days)
    days.compact.sum.to_f.round(6)
  end
end
