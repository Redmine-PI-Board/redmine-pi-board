# frozen_string_literal: true

# Answers looked up once per issue while a board's data is built (PB-908,
# IAEDP-166): the iteration, PI, team and load of each card are asked for many
# times. Only for reading: nothing may change an issue meanwhile, or the answers
# would be stale. Outside #memoizing every lookup runs.
class PiBoardMemo
  def memoizing
    return yield if @answers

    begin
      @answers = Hash.new { |answers, name| answers[name] = {} }
      yield
    ensure
      @answers = nil
    end
  end

  # The answer for a name and a key (nil key: an issue not saved yet, never kept).
  def answer(name, key)
    return yield unless @answers && key

    answers = @answers[name]
    answers.key?(key) ? answers[key] : (answers[key] = yield)
  end
end
