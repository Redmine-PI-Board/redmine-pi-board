# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_dependency_board'
require_relative '../support/pi_board_data_support'

class BoardDependenciesTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardDataSupport
  include PiBoardDependencySupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, extra = {})
    { project_id: board.project.id, pi: PiBoardDependencyBoard::PI }.merge(extra)
  end

  def test_cards_show_how_many_predecessors_and_successors_they_have
    with_dependency_board do |board|
      first = board.task
      middle = board.task
      last = board.task
      board.relate(first, middle)
      board.relate(middle, last)

      get :show, params: params(board)

      assert_response :success
      assert_equal [1, 1], card_data(middle)['dependencies'].values_at('predecessors', 'successors')
      assert_equal [0, 1], card_data(first)['dependencies'].values_at('predecessors', 'successors')
    end
  end

  def test_relations_created_directly_in_redmine_are_listed_in_the_dialog
    with_dependency_board do |board|
      card = board.task
      other = board.task(subject: 'Created in Redmine')
      board.relate(other, card)

      request_to PiBoardDependenciesController, :get, :index, params: params(board, card_id: card.id)

      assert_response :success
      assert_select '.pi-deps__list', 2
      assert_select ".pi-deps__list a.pi-deps__issue[href='/issues/#{other.id}']", 1
      assert_select '.pi-deps__list', text: /Created in Redmine/
    end
  end

  def test_dialog_offers_remove_and_search_to_editors
    with_dependency_board do |board|
      card = board.task
      board.relate(card, board.task)

      request_to PiBoardDependenciesController, :get, :index, params: params(board, card_id: card.id)

      assert_select '.pi-deps__remove', 1
      assert_select '.pi-deps__query', 1
      assert_select ".pi-deps[data-add-url]", 1
    end
  end

  def test_read_only_users_see_the_dependencies_but_cannot_change_them
    with_dependency_board do |board|
      card = board.task
      board.relate(card, board.task)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      request_to PiBoardDependenciesController, :get, :index, params: params(board, card_id: card.id)

      assert_response :success
      assert_select '.pi-deps__list li', 1
      assert_select '.pi-deps__remove', 0
      assert_select '.pi-deps__query', 0
    end
  end

  def test_dialog_of_an_unknown_card_is_not_found
    with_dependency_board do |board|
      request_to PiBoardDependenciesController, :get, :index, params: params(board, card_id: 0)

      assert_response :not_found
    end
  end

  def test_create_dependency_stores_a_redmine_relation
    with_dependency_board do |board|
      card = board.task
      other = board.task

      assert_difference 'IssueRelation.count', 1 do
        request_to PiBoardDependenciesController, :post, :create, params: params(board, card_id: card.id, other_id: other.id, direction: 'predecessor')
      end

      assert_response :success
      relation = IssueRelation.find_by!(issue_from_id: other.id, issue_to_id: card.id)
      assert_equal 'precedes', relation.relation_type
    end
  end

  def test_create_dependency_uses_the_blocks_type_when_configured
    with_dependency_board(relation_type: 'blocks') do |board|
      card = board.task
      other = board.task

      request_to PiBoardDependenciesController, :post, :create, params: params(board, card_id: card.id, other_id: other.id, direction: 'successor')

      assert_response :success
      assert_equal 'blocks', IssueRelation.find_by!(issue_from_id: card.id, issue_to_id: other.id).relation_type
    end
  end

  def test_a_relation_redmine_rejects_is_not_created_and_the_reason_is_shown
    with_dependency_board do |board|
      first = board.task
      second = board.task
      board.relate(first, second)

      assert_no_difference 'IssueRelation.count' do
        request_to PiBoardDependenciesController, :post, :create, params: params(board, card_id: second.id, other_id: first.id, direction: 'successor')
      end

      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_dependency_circular)], JSON.parse(response.body)['errors']
    end
  end

  # The task was found by the search, and is gone before it is chosen.
  def test_a_dependency_on_a_task_that_is_gone_says_so
    with_dependency_board do |board|
      card = board.task
      other = board.task.tap(&:destroy)

      request_to PiBoardDependenciesController, :post, :create, params: params(board, card_id: card.id, other_id: other.id, direction: 'successor')

      assert_response :not_found
      assert_equal [I18n.t(:text_pi_board_dependency_task_gone)], JSON.parse(response.body)['errors']
    end
  end

  # A bad request, like the other refusals; only a task that is not on the board is not found.
  def test_create_dependency_with_an_unknown_direction_is_refused
    with_dependency_board do |board|
      request_to PiBoardDependenciesController, :post, :create, params: params(board, card_id: board.task.id, other_id: board.task.id, direction: 'sideways')

      assert_response :unprocessable_content

      request_to PiBoardDependenciesController, :post, :create, params: params(board, card_id: board.task.id, other_id: 0, direction: 'successor')

      assert_response :not_found
    end
  end

  def test_create_dependency_needs_edit_program_board
    with_dependency_board do |board|
      card = board.task
      other = board.task
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board, :manage_issue_relations).id

      assert_no_difference 'IssueRelation.count' do
        request_to PiBoardDependenciesController, :post, :create, params: params(board, card_id: card.id, other_id: other.id, direction: 'successor')
      end

      assert_response :forbidden
    end
  end

  def test_destroy_dependency_removes_the_relation
    with_dependency_board do |board|
      card = board.task
      relation = board.relate(card, board.task)

      assert_difference 'IssueRelation.count', -1 do
        request_to PiBoardDependenciesController, :delete, :destroy, params: params(board, card_id: card.id, id: relation.id)
      end

      assert_response :success
    end
  end

  def test_removing_a_dependency_that_is_gone_is_done
    with_dependency_board do |board|
      card = board.task
      relation = board.relate(card, board.task).tap(&:destroy)

      request_to PiBoardDependenciesController, :delete, :destroy, params: params(board, card_id: card.id, id: relation.id)

      assert_response :success
    end
  end

  def test_destroy_dependency_leaves_relations_of_other_types_alone
    with_dependency_board do |board|
      card = board.task
      relation = board.relate(card, board.task, 'relates')

      assert_no_difference 'IssueRelation.count' do
        request_to PiBoardDependenciesController, :delete, :destroy, params: params(board, card_id: card.id, id: relation.id)
      end

      assert_response :unprocessable_content
    end
  end

  def test_search_returns_the_tasks_of_the_pi_as_json
    with_dependency_board do |board|
      card = board.task(subject: 'Login A')
      other = board.task(subject: 'Login B', team: 'Beta')

      request_to PiBoardTasksController, :get, :index, params: params(board, q: 'login', exclude: card.id)

      assert_response :success
      results = JSON.parse(response.body)
      assert_equal [other.id], results.pluck('id')
      assert_equal 'Beta', results.first['team']
    end
  end

  def test_search_for_an_unknown_pi_is_not_found
    with_dependency_board do |board|
      request_to PiBoardTasksController, :get, :index, params: { project_id: board.project.id, pi: '1999-PI1', q: 'x' }

      assert_response :not_found
    end
  end

  def test_the_refresh_notices_a_relation_created_in_redmine
    with_dependency_board do |board|
      first = board.task
      second = board.task
      post :grid, params: params(board)
      seen, stamps = JSON.parse(response.body).values_at('seen', 'stamps')
      again = { params: params(board).merge(seen: seen), body: stamps.to_json }

      post(:grid, **again)
      assert_response :no_content

      board.relate(first, second)
      post(:grid, **again)
      assert_response :success
      assert_empty %W[card-#{first.id} card-#{second.id} dependency_pairs] - JSON.parse(response.body)['parts'].keys
    end
  end
end
