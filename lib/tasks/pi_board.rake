namespace :redmine do
  namespace :plugins do
    namespace :pi_board do
      desc 'Demo-Daten anlegen: rake redmine:plugins:pi_board:seed_demo PROJECT=<identifier>'
      task seed_demo: :environment do
        project = Project.find_by!(identifier: ENV.fetch('PROJECT'))
        abort 'PI Demo existiert bereits' if PiBoardProgramIncrement.exists?(project_id: project.id, name: 'PI Demo')

        author = User.active.where(admin: true).first or abort 'Kein Admin gefunden'
        tracker = project.trackers.first or abort 'Projekt hat keine Tracker'

        ActiveRecord::Base.transaction do
          start = Date.current.beginning_of_week
          pi = PiBoardProgramIncrement.create!(project_id: project.id, name: 'PI Demo',
                                               start_date: start, end_date: start + 10.weeks - 1)
          iterations = (0..4).map do |i|
            PiBoardIteration.create!(program_increment_id: pi.id, name: "Iteration #{i + 1}",
                                     start_date: start + (2 * i).weeks,
                                     end_date: start + (2 * i + 2).weeks - 1, position: i + 1)
          end
          teams = ['PI Demo Team A', 'PI Demo Team B'].each_with_index.map do |name, idx|
            group = Group.find_by(lastname: name) || Group.create!(name: name)
            PiBoardTeam.create!(project_id: project.id, group_id: group.id, position: idx + 1)
          end
          PiBoardCapacity.create!(team_id: teams[0].id, iteration_id: iterations[0].id, hours: 40)
          PiBoardCapacity.create!(team_id: teams[1].id, iteration_id: iterations[1].id, hours: 20)

          make_issue = lambda do |subject, hours|
            Issue.create!(project: project, tracker: tracker, author: author, subject: "[PI-Demo] #{subject}",
                          status: tracker.default_status, priority: IssuePriority.default || IssuePriority.active.first,
                          estimated_hours: hours)
          end
          place = lambda do |issue, team, iteration|
            PiBoardPlacement.create!(issue_id: issue.id, program_increment_id: pi.id,
                                     team_id: team&.id, iteration_id: iteration&.id)
          end

          place.call(make_issue.call('A1', 16), teams[0], iterations[0])
          place.call(make_issue.call('A2', 30), teams[0], iterations[0]) # 46 h > 40 h Kapazität
          place.call(make_issue.call('B1', 8), teams[1], iterations[1])
          place.call(make_issue.call('B2', nil), teams[1], iterations[1])
          place.call(make_issue.call('A3 Unplanned', 5), teams[0], nil)
          make_issue.call('Backlog ohne Team', 3)
        end
        puts 'Demo-Daten angelegt'
      end
    end
  end
end