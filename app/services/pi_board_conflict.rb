# frozen_string_literal: true

# Someone else changed the same thing of an issue since the user's board showed it. The write path
# (PiBoardIssueUpdater) raises it instead of overwriting that change.
class PiBoardConflict < ActiveRecord::StaleObjectError
  # What the user has not seen: details of the issue's journals, none if it is not known.
  attr_reader :details

  def initialize(issue, details = [])
    @details = details
    super(issue, 'update')
  end
end
