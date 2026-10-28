class PiBoardTeam < ActiveRecord::Base
  belongs_to :project
  belongs_to :group
  has_many :capacities, class_name: 'PiBoardCapacity', foreign_key: :team_id, dependent: :destroy
  has_many :placements, class_name: 'PiBoardPlacement', foreign_key: :team_id, dependent: :destroy

  validates :group_id, presence: true, uniqueness: { scope: :project_id }

  scope :ordered, -> { order(:position, :id) }

  def name
    group&.name.to_s
  end
end