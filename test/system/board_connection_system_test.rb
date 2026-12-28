# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# A board whose requests fail, because the login has ended or Redmine does not answer.
class BoardConnectionSystemTest < PiBoardSystemCase
  TOKEN = "document.querySelector('meta[name=csrf-token]').content"

  # As in production: Redmine's tests go without tokens.
  def with_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  def test_who_signed_in_again_in_another_tab_goes_on_planning
    with_backlog_board do |board|
      with_forgery_protection do
        task = board.task(iteration: 1, team: 'Alpha')
        user = board.member
        Role.find(1).add_permission!(:view_program_board, :edit_program_board)
        open_board(board, user: user)
        within_window(open_new_window) do
          visit '/my/page'
          sign_out_user
          log_user(user.login, PASSWORD)
        end

        token = evaluate_script(TOKEN)
        refresh
        assert wait_for { evaluate_script(TOKEN) != token }, 'the page has the token of the new login'
        drag(task, cell('Alpha', board.version(2)))

        assert_selector "#{cell('Alpha', board.version(2))} .pi-card[data-issue-id='#{task.id}']:not(.pi-card--saving)"
        assert_equal board.version(2), task.reload.fixed_version
        within_window(open_new_window) do
          visit '/my/page'
          assert_current_path '/my/page'
        end
      end
    end
  end
end
