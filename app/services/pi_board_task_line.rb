# The line a task is typed as in the breakdown (PB-306): its name and, last, its
# estimate in days, e.g. "Login with Apple 2" or "Fix 1,5".
class PiBoardTaskLine
  Result = Data.define(:subject, :days)
  LINE = /\A(?<subject>.*\S)\s+(?<days>\d+(?:[.,]\d+)?)\z/

  # The subject and the days, or nil if the line is no name followed by a number.
  def self.parse(line)
    match = LINE.match(line.to_s.strip)
    Result.new(subject: match[:subject], days: match[:days].tr(',', '.').to_f) if match
  end
end
