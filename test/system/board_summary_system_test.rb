# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# The summary board of a PI.
class BoardSummarySystemTest < PiBoardSystemCase
  # The planned features are there without a switch; the product filter is kept in the address.
  def test_the_summary_shows_planned_features_and_chosen_products
    with_backlog_board do |board|
      product = Project.generate_with_parent!(board.project, name: 'Zebra app')
      product.trackers = board.project.trackers
      product.enable_module!(:program_board)
      planned = board.feature(subject: 'Half baked')
      board.task(parent: planned).update_columns(status_id: IssueStatus.where(is_closed: true).first.id,
                                                 closed_on: Time.zone.local(2026, 11, 4, 12))
      board.task(parent: planned, iteration: 2)
      Issue.where(id: board.feature.id).update_all(project_id: product.id)
      open_board(board)
      visit "/projects/#{board.project.identifier}/program_board/summary?pi=#{PiBoardBacklogBoard::PI}"

      assert_selector '.pi-summary__feature--planned', text: "Half baked\nPlanned, 1 of 2 tasks done"
      find('#pi-summary-products summary').click
      within('#pi-summary-products') do
        check board.project.name
        click_button 'Apply'
      end
      assert_selector '.pi-summary__label', text: board.project.name
      assert_no_selector '.pi-summary__label', text: 'Zebra app'
      assert_selector '.pi-summary__feature--planned', text: 'Half baked'
      assert_includes current_url, "products%5B%5D=#{board.project.identifier}"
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

  # Planned and completed are told apart by the edge, the background and the word, not by colour alone.
  def test_a_planned_feature_is_dashed_grey_and_says_so
    with_backlog_board do |board|
      close = ->(task) { task.update_columns(status_id: IssueStatus.where(is_closed: true).first.id, closed_on: Time.zone.local(2026, 11, 4, 12)) }
      close.call(board.task(parent: board.feature(subject: 'Done feature')))
      planned = board.feature(subject: 'Half baked')
      close.call(board.task(parent: planned))
      board.task(parent: planned, iteration: 2)
      open_board(board)
      visit "/projects/#{board.project.identifier}/program_board/summary?pi=#{PiBoardBacklogBoard::PI}"

      cells = all('[role=row]').last.all('.pi-summary__cell')
      completed_entry = cells.first.find('.pi-summary__feature--completed', text: 'Done feature')
      planned_entry = cells.last.find('.pi-summary__feature--planned', text: 'Half baked')
      assert_equal 'Completed', completed_entry.find('.pi-summary__state').text
      assert_equal 'Planned, 1 of 2 tasks done', planned_entry.find('.pi-summary__state').text
      look = ->(entry) { entry.evaluate_script('(s => [s.borderLeftStyle, s.borderLeftColor, s.backgroundColor])(getComputedStyle(this))') }
      assert_equal ['dashed', 'rgb(138, 138, 138)', 'rgb(244, 244, 244)'], look.call(planned_entry)
      assert_equal ['solid', 'rgb(47, 107, 31)', 'rgb(241, 248, 238)'], look.call(completed_entry)
    end
  end

  # Several products release on the same day, mostly the last one of a PI: each release can be read and clicked.
  def test_releases_of_the_same_day_do_not_cover_each_other
    with_backlog_board do |board|
      field = VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: ['Release'])
      5.times do |n|
        Version.create!(project: board.project, name: "Product #{n} 2.0", status: 'open', effective_date: board.pi.end_date,
                        custom_field_values: { field.id.to_s => 'Release' })
      end
      with_board_settings(board, { 'release_type_field_id' => field.id.to_s, 'release_types' => ['Release'] }) do
        open_board(board)
        visit "/projects/#{board.project.identifier}/program_board/summary?pi=#{PiBoardBacklogBoard::PI}"

        assert_selector '.pi-summary__release', count: 5
        boxes = evaluate_script("[...document.querySelectorAll('.pi-summary__release')].map((r) => [r.getBoundingClientRect().top, r.getBoundingClientRect().bottom])")
        assert boxes.each_cons(2).all? { |(_, bottom), (top, _)| top >= bottom }, boxes.inspect
        axis = evaluate_script("document.querySelector('.pi-summary').getBoundingClientRect().right")
        assert evaluate_script("Math.max(...[...document.querySelectorAll('.pi-summary__release')].map((r) => r.getBoundingClientRect().right))") <= axis
      end
    end
  end
end
