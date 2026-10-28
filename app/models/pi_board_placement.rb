class PiBoardPlacement < ActiveRecord::Base
  belongs_to :issue
  belongs_to :program_increment, class_name: 'PiBoardProgramIncrement'
  belongs_to :team, class_name: 'PiBoardTeam', optional: true
  belongs_to :iteration, class_name: 'PiBoardIteration', optional: true

  validates :issue_id, uniqueness: { scope: :program_increment_id }
  validate :iteration_belongs_to_program_increment
  validate :iteration_requires_team
  validate :team_belongs_to_project

  private

  def iteration_belongs_to_program_increment
    return if iteration.nil? || iteration.program_increment_id == program_increment_id

    errors.add(:iteration_id, :invalid)
  end

  def iteration_requires_team
    errors.add(:team_id, :blank) if iteration_id.present? && team_id.blank?
  end

  def team_belongs_to_project
    return if team.nil? || program_increment.nil?

    errors.add(:team_id, :invalid) if team.project_id != program_increment.project_id
  end
end