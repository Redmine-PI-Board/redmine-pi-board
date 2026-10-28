class PiBoardCapacity < ActiveRecord::Base
  belongs_to :team, class_name: 'PiBoardTeam'
  belongs_to :iteration, class_name: 'PiBoardIteration'

  validates :hours, numericality: { greater_than_or_equal_to: 0 }
  validates :iteration_id, uniqueness: { scope: :team_id }
end