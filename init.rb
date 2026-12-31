# frozen_string_literal: true

Redmine::Plugin.register :redmine_pi_board do
  name 'PI Board'
  author 'Diego Varela, Michael Laue'
  description 'Program board for PI Planning and Iteration Planning'
  url 'https://redmine-pi-board-a63f2c.pages.fhnw.ch/'
  version '2.1.0'
  requires_redmine version_or_higher: '7.0.0'

  settings default: {
             'tracker_roles' => {},
             'iteration_pattern' => '',            # blank: PiBoardSettings::DEFAULT_ITERATION_PATTERN
             'iteration_start_field_id' => '',
             'pi_start_dates' => {},
             'iteration_source' => 'versions',
             'iteration_calendar' => 'versions',
             'iteration_field_id' => '',
             'team_source' => 'custom_field',
             'team_field_id' => '',
             'person_team_field_id' => '',
             'absence_project_id' => '',
             'pi_field_id' => '',
             'pi_year_field_id' => '',
             'remaining_estimate_field_id' => '',
             'feature_estimate_field_id' => '',
             'hours_per_day' => '8',
             'overlap_field_id' => '',
             'rank_field_id' => '',
             'feature_priority_field_id' => '',
             'refresh_interval' => '2',            # while no websocket brings the changes
             'dependency_relation_type' => 'precedes',
             'release_type_field_id' => '',
             'release_types' => [],
             'feature_states' => {},               # none: what is not closed is planned (PiBoardSummary)
             'live_updates' => PiBoardCable.on_passenger? ? '0' : '1',
             'carry_over_mode' => 'move',
             'carry_over_close_status_id' => '',
             'holidays_enabled' => '0',
             'holidays' => ''                     # blank: PiBoardHolidays::SWISS
           },
           partial: 'settings/pi_board_settings'

  project_module :program_board do
    permission :view_program_board,
               { program_boards: [:show, :grid], pi_board_cards: [:show], pi_board_dependencies: [:index],
                 pi_board_tasks: [:index], pi_board_features: [:index],
                 pi_board_capacities: [:show, :template], pi_board_spillovers: [:show], pi_board_summaries: [:show] }, read: true
    permission :edit_program_board,
               { pi_board_cards: [:update], pi_board_card_places: [:update], pi_board_dependencies: [:create, :destroy],
                 pi_board_tasks: [:create], pi_board_features: [:create, :update], pi_board_feature_pis: [:create, :destroy],
                 pi_board_feature_tasks: [:create], pi_board_absences: [:create, :update], pi_board_spillovers: [:carry_over],
                 pi_board_proposals: [:show], pi_board_moves: [:create] },
               require: :member
    permission :manage_capacity, { pi_board_capacities: [:update, :import, :import_confirm] }, require: :member
  end

  menu :admin_menu, :pi_board_iterations, { controller: 'pi_board_iterations', action: 'index' },
       caption: :label_pi_board_calendar, icon: 'time', html: { class: 'icon icon-time' }

  menu :project_menu, :program_board,
       { controller: 'program_boards', action: 'show' },
       caption: :label_program_board, param: :project_id
  menu :project_menu, :pi_board_spillovers,
       { controller: 'pi_board_spillovers', action: 'show' },
       caption: :label_pi_board_spillovers, param: :project_id, after: :program_board
  menu :project_menu, :pi_board_summary,
       { controller: 'pi_board_summaries', action: 'show' },
       caption: :label_pi_board_summary, param: :project_id, after: :pi_board_spillovers
end

# After a change to an issue or a relation, the change is logged for the boards,
# the open boards are told to refresh (while live updates are
# on) and their state is brought up to date ahead. Runs on every code reload.
Issue.include(PiBoardChangeHooks::Issue) unless Issue.include?(PiBoardChangeHooks::Issue)
IssueRelation.include(PiBoardChangeHooks::Relation) unless IssueRelation.include?(PiBoardChangeHooks::Relation)

# Redmine's page and form of an issue in days: the helpers of the two controllers that draw it, and the listener of its
# form, which registers itself with Redmine when it is loaded.
[IssuesController, IssueRelationsController].each { |controller| controller.helper(PiBoardIssueEstimatesHelper) }
PiBoardIssueEstimatesHook.instance
