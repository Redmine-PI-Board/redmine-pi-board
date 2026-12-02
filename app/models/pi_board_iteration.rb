# frozen_string_literal: true

# An iteration of the plugin's own calendar (PiBoardCalendar): a PI by the name
# its issues carry, the iteration's number in it, and its dates. An iteration
# without a start date starts the day after the iteration before it ends; a
# locked iteration takes no more cards, as a locked version does.
class PiBoardIteration < ApplicationRecord
  include Redmine::I18n

  validates :pi, presence: true, length: { maximum: 255 }
  validates :number, numericality: { only_integer: true, greater_than: 0 }, uniqueness: { scope: :pi }
  validates :end_date, presence: true
  validates :start_date, :end_date, date: true
  validate :start_before_end

  # A board's change stamp reads updated_on, as on a version.
  alias_attribute :updated_on, :updated_at

  # The name the board shows, like a version's name in the default pattern: "2026-PI4-I2".
  def name = "#{pi}-I#{number}"

  def open? = !locked?

  private

  def start_before_end
    errors.add(:end_date, :greater_than_start_date) if start_date && end_date && end_date < start_date
  end
end
