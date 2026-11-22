# frozen_string_literal: true

# Puts given people into teams without a "Team of a person" field (PB-107), so
# the lane tests need no user custom field: the board context is stubbed.
module PiBoardLaneStubs
  # members: { team (or nil for "No team") => [users] }, team_of: { user => team }
  def stub_person_lanes(members: {}, team_of: {})
    PiBoardContext.any_instance.stubs(:person_lanes?).returns(true)
    PiBoardContext.any_instance.stubs(:members).returns([])
    members.each { |team, users| PiBoardContext.any_instance.stubs(:members).with(team).returns(users) }
    PiBoardContext.any_instance.stubs(:team_of).returns(nil)
    team_of.each { |user, team| PiBoardContext.any_instance.stubs(:team_of).with(user).returns(team) }
  end
end
