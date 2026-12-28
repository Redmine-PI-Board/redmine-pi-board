# frozen_string_literal: true

# The program board of a project and its resources (one controller per
# resource). The resources of the board's cards and PI-Features have
# resourceful routes, as the Rails routing guide describes them; the pages and
# endpoints after the scope (spillovers, summary, capacity, absences) have
# routes of their own.
scope 'projects/:project_id/program_board', as: 'project_program_board' do
  get '/', to: 'program_boards#show', as: ''
  post 'grid', to: 'program_boards#grid', as: 'grid'

  # The cards (tasks) of the board: the side panel, their place, their dependencies.
  resources :issues, controller: 'pi_board_cards', as: 'cards', only: [:show, :update] do
    resource :place, controller: 'pi_board_card_places', only: :update
    resources :dependencies, controller: 'pi_board_dependencies', only: [:index, :create, :destroy]
    post 'carry_over', to: 'pi_board_spillovers#carry_over', as: 'carry_over'
  end
  # Finding the tasks of the PI, and a new task in a cell.
  resources :tasks, controller: 'pi_board_tasks', only: [:index, :create]
  # The PI-Features: finding and creating them, their place in the PI backlog,
  # their PI, their breakdown and its new tasks.
  resources :features, controller: 'pi_board_features', only: [:index, :create, :update] do
    resource :pi, controller: 'pi_board_feature_pis', only: [:create, :destroy]
    resource :breakdown, controller: 'pi_board_breakdowns', only: :show
    resources :tasks, controller: 'pi_board_feature_tasks', only: :create
  end
  # The proposals of the plan check and the moves the user applies of them.
  resources :proposals, controller: 'pi_board_proposals', only: :show
  resources :moves, controller: 'pi_board_moves', only: :create
end

get 'projects/:project_id/program_board/spillovers', to: 'pi_board_spillovers#show', as: 'project_pi_board_spillovers'
get 'projects/:project_id/program_board/summary', to: 'pi_board_summaries#show', as: 'project_pi_board_summary'
get 'projects/:project_id/program_board/capacity', to: 'pi_board_capacities#show', as: 'project_pi_board_capacity'
patch 'projects/:project_id/program_board/capacity', to: 'pi_board_capacities#update'
get 'projects/:project_id/program_board/capacity/template', to: 'pi_board_capacities#template', as: 'project_pi_board_capacity_template'
post 'projects/:project_id/program_board/capacity/import', to: 'pi_board_capacities#import', as: 'project_pi_board_capacity_import'
post 'projects/:project_id/program_board/capacity/import/confirm', to: 'pi_board_capacities#import_confirm', as: 'project_pi_board_capacity_import_confirm'
post 'projects/:project_id/program_board/absences', to: 'pi_board_absences#create', as: 'project_pi_board_absences'
patch 'projects/:project_id/program_board/absences/:id', to: 'pi_board_absences#update', as: 'project_pi_board_absence'
# Administration › PI Board calendar: the iterations of the plugin's own calendar.
resources :pi_board_iterations, path: 'pi_board/iterations', except: :show
# The plugin's own websocket server for live updates.
mount PiBoardCable.server => '/pi_board/cable', :as => 'pi_board_cable'
