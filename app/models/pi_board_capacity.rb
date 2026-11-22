# frozen_string_literal: true

# A person's capacity in an iteration: the net days they can work in the whole
# iteration, with part-time work, vacation, public holidays and maintenance
# already taken off, but before short-term absences are taken off. No record
# means "not set". This is the only data the plugin keeps itself, because
# Redmine has no place for it.
class PiBoardCapacity < ApplicationRecord
  belongs_to :user
  belongs_to :version

  validates :days, numericality: { greater_than_or_equal_to: 0, less_than: 10_000 }
  validates :version_id, uniqueness: { scope: :user_id }
end
