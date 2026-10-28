class PiBoardIteration < ActiveRecord::Base
  belongs_to :program_increment, class_name: 'PiBoardProgramIncrement'
  has_many :capacities, class_name: 'PiBoardCapacity', foreign_key: :iteration_id, dependent: :destroy
  # Beim Löschen einer Iteration fallen Issues zurück nach Unplanned
  has_many :placements, class_name: 'PiBoardPlacement', foreign_key: :iteration_id, dependent: :nullify

  validates :name, presence: true, length: { maximum: 255 }
  validates :start_date, :end_date, presence: true
  validate :end_not_before_start

  private

  def end_not_before_start
    return if start_date.blank? || end_date.blank?

    errors.add(:end_date, :greater_than_start_date) if end_date < start_date
  end
end