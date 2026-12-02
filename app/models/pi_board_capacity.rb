# frozen_string_literal: true

# A person's capacity in an iteration: the net days they can work in the whole
# iteration, with part-time work, vacation, public holidays and maintenance
# already taken off, but before short-term absences are taken off. No record
# means "not set". The plugin keeps it itself, because Redmine has no place
# for it.
class PiBoardCapacity < ApplicationRecord
  belongs_to :user
  # The iteration: a version, or an iteration of the plugin's own calendar
  # (a database constraint makes it exactly one of them).
  belongs_to :version, optional: true
  belongs_to :pi_board_iteration, optional: true

  validates :days, numericality: { greater_than_or_equal_to: 0, less_than: 10_000 }
  validates :version_id, uniqueness: { scope: :user_id }, allow_nil: true
  validates :pi_board_iteration_id, uniqueness: { scope: :user_id }, allow_nil: true
end
