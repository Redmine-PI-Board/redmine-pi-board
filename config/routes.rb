get 'projects/:project_id/program_board',
    to: 'program_boards#show',
    as: 'program_board'

patch 'projects/:project_id/program_board/placements/:issue_id',
      to: 'program_boards#update_placement',
      as: 'program_board_placement'