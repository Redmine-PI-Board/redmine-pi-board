class PiBoardProgramIncrement < ActiveRecord::Base
  belongs_to :project
  has_many :iterations, -> { order(:position, :start_date, :id) },
           class_name: 'PiBoardIteration', foreign_key: :program_increment_id, dependent: :destroy
  has_many :placements, class_name: 'PiBoardPlacement',
           foreign_key: :program_increment_id, dependent: :destroy

  validates :name, presence: true, length: { maximum: 255 }
  validates :start_date, :end_date, presence: true
  validate :end_not_before_start

  scope :ordered, -> { order(:start_date, :id) }

  # PB-104: aktuelles PI, sonst nächstes zukünftiges, sonst nil
  def self.default_among(program_increments, today)
    current = program_increments.select { |pi| pi.start_date <= today && today <= pi.end_date }
    return current.min_by(&:start_date) if current.any?

    program_increments.select { |pi| pi.start_date > today }.min_by(&:start_date)
  end

  def label
    "#{name} (#{start_date} – #{end_date})"
  end

  private

  def end_not_before_start
    return if start_date.blank? || end_date.blank?

    errors.add(:end_date, :greater_than_start_date) if end_date < start_date
  end
end