# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# The summary board of a PI.
class BoardSummarySystemTest < PiBoardSystemCase
  # The summary board's switch for partly done features and its product filter, both kept in the address.
  def test_the_summary_board_shows_partly_done_features_and_chosen_products
    with_backlog_board do |board|
      product = Project.generate_with_parent!(board.project, name: 'Zebra app')
      product.trackers = board.project.trackers
      product.enable_module!(:program_board)
      partly = board.feature(subject: 'Half baked')
      board.task(parent: partly).update_columns(status_id: IssueStatus.where(is_closed: true).first.id,
                                                closed_on: Time.zone.local(2026, 11, 4, 12))
      board.task(parent: partly, iteration: 2)
      board.feature.update_column(:project_id, product.id)
      open_board(board)
      visit "/projects/#{board.project.identifier}/program_board/summary?pi=#{PiBoardBacklogBoard::PI}"

      assert_no_selector '.pi-summary__feature'
      check 'Show partly done features'
      assert_selector '.pi-summary__feature--partly', text: "Half baked\n1 of 2 tasks done"
      assert_includes current_url, 'partly=1'

      find('#pi-summary-products summary').click
      within('#pi-summary-products') do
        check board.project.name
        click_button 'Apply'
      end
      assert_selector '.pi-summary__label', text: board.project.name
      assert_no_selector '.pi-summary__label', text: 'Zebra app'
      assert_selector '.pi-summary__feature--partly', text: 'Half baked'
      assert_includes current_url, "products%5B%5D=#{board.project.identifier}"
      assert_includes current_url, 'partly=1'
    end
  end

  # A long product name wraps in its row label instead of squeezing the time axis.
  def test_a_long_product_name_wraps_on_the_summary_board
    with_backlog_board do |board|
      board.project.update!(name: "Product with a deliberately long name #{'word ' * 30}")
      done = board.feature(subject: 'Done feature')
      board.task(parent: done, iteration: 1).update_columns(status_id: IssueStatus.where(is_closed: true).first.id,
                                                             closed_on: Time.zone.local(2026, 11, 4, 12))
      open_board(board)
      visit "/projects/#{board.project.identifier}/program_board/summary?pi=#{PiBoardBacklogBoard::PI}"

      label = evaluate_script("document.querySelector('.pi-summary__label').getBoundingClientRect().width")
      assert_operator label, :<=, 16 * 16 + 1
    end
  end

  # A partly done feature is set apart from a done one by a dashed grey edge, a grey background and its text, not by
  # colour alone; one whose open task is planned after the PI stands in the last column and says so.
  def test_a_partly_done_feature_is_dashed_grey_and_says_how_far_it_is
    with_backlog_board do |board|
      closed = ->(task) { task.update_columns(status_id: IssueStatus.where(is_closed: true).first.id, closed_on: Time.zone.local(2026, 11, 4, 12)) }
      done = board.feature(subject: 'Done feature')
      closed.call(board.task(parent: done))
      partly = board.feature(subject: 'Half baked')
      closed.call(board.task(parent: partly))
      later = Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::OTHER_PI}-I1", status: 'open',
                              effective_date: Date.new(2027, 1, 15))
      board.task(parent: partly).update_column(:fixed_version_id, later.id)
      open_board(board)
      visit "/projects/#{board.project.identifier}/program_board/summary?pi=#{PiBoardBacklogBoard::PI}&partly=1"

      cells = all('[role=row]').last.all('.pi-summary__cell')
      done_entry = cells.first.find('.pi-summary__feature', text: 'Done feature')
      partly_entry = cells.last.find('.pi-summary__feature--partly', text: 'Half baked')
      assert_equal '1 of 2 tasks done, planned after this PI', partly_entry.find('.pi-summary__progress').text
      look = ->(entry) { entry.evaluate_script('(s => [s.borderLeftStyle, s.borderLeftColor, s.backgroundColor])(getComputedStyle(this))') }
      assert_equal ['dashed', 'rgb(138, 138, 138)', 'rgb(244, 244, 244)'], look.call(partly_entry)
      assert_equal ['solid', 'rgb(241, 248, 238)'], look.call(done_entry).values_at(0, 2)
    end
  end
end
