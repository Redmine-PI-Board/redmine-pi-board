# frozen_string_literal: true

# The version of an issue as the board shows it: Redmine's lock version and the number of the issue's last
# journal, "7-1234", the two values Redmine's own issue form sends along as well. The board's data and forms
# carry it as lock_version and every change sends it back as it is, so the write path can tell what of
# the issue the user has not seen (PiBoardIssueUpdater).
class PiBoardVersion
  attr_reader :lock_version, :last_journal_id

  # These issues with the number of their last journal, read by the same statement as the issues: a
  # change made meanwhile is in both or in none of them. The GROUP BY does not change the result. It
  # keeps PostgreSQL from looking for the largest number from the newest journal backwards, which for
  # an issue without a journal means reading all journals of Redmine.
  def self.with(issues)
    issues.select('issues.*', "(SELECT MAX(journals.id) FROM journals WHERE journals.journalized_type = 'Issue' " \
                              'AND journals.journalized_id = issues.id GROUP BY journals.journalized_id) AS last_journal_number')
  end

  # The version of a card, or of an issue loaded .with it, as text.
  def self.of(issue)
    return issue.version if issue.is_a?(PiBoardCard)

    raise ArgumentError, "issue ##{issue.id} was loaded without its version" unless issue.has_attribute?(:last_journal_number)

    new(issue.lock_version, issue[:last_journal_number].to_i).to_s
  end

  # The version of an issue that was created just now: it has no journal yet.
  def self.of_new(issue) = new(issue.lock_version, 0).to_s

  # A version as text, or nil without one. Redmine's plain lock version has no journal number.
  def self.parse(text)
    lock_version, last_journal_id = text.to_s.split('-', 2)
    new(lock_version.to_i, last_journal_id&.to_i) if lock_version.present?
  end

  def initialize(lock_version, last_journal_id)
    @lock_version = lock_version
    @last_journal_id = last_journal_id
  end

  def to_s = "#{lock_version}-#{last_journal_id}"
end
