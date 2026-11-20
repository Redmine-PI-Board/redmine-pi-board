require_relative '../test_helper'

# PB-213 is stylesheet and script, and the repository has no browser tests, so these tests pin what the
# story promises. How it feels on a laptop is checked by hand.
class PiBoardLayoutTest < ActiveSupport::TestCase
  ASSETS = File.expand_path('../../assets', __dir__)

  def stylesheet = File.read(File.join(ASSETS, 'stylesheets', 'pi_board.css')).gsub(%r{/\*.*?\*/}m, '')
  def script(name) = File.read(File.join(ASSETS, 'javascripts', name))

  # The declarations of every rule that names exactly this selector.
  def rules(selector)
    stylesheet.scan(/([^{}]+)\{([^}]*)\}/).filter_map do |selectors, body|
      body if selectors.split(',').map(&:strip).include?(selector)
    end
  end

  def declared(selector, property)
    rules(selector).filter_map { |body| body[/(?:\A|[\s;])#{Regexp.escape(property)}:\s*([^;]+)/, 1]&.strip }.last
  end

  def test_the_iteration_headers_stay_on_top
    assert_equal 'sticky', declared('.pi-board__header', 'position')
    assert_equal '0', declared('.pi-board__header', 'top')
  end

  def test_the_corner_stays_in_both_directions
    %w[position top left].zip(%w[sticky 0 0]).each { |property, value| assert_equal value, declared('.pi-board__corner', property) }
  end

  def test_the_row_headers_stay_on_the_left
    ['.pi-board__team', '.pi-board__team-header'].each do |selector|
      assert_equal 'sticky', declared(selector, 'position'), selector
      assert_equal '0', declared(selector, 'left'), selector
    end
  end

  def test_the_headers_lie_above_the_dependency_lines
    lines = declared('.pi-board-lines', 'z-index').to_i
    ['.pi-board__corner', '.pi-board__header', '.pi-board__team', '.pi-board__team-header'].each do |selector|
      assert_operator declared(selector, 'z-index').to_i, :>, lines, selector
    end
  end

  def test_the_board_scrolls_inside_the_window_and_its_height_follows_the_window
    assert_equal 'auto', declared('.pi-board', 'overflow')
    assert_match(/\Avar\(--pi-board-max-height, \d+vh\)\z/, declared('.pi-board', 'max-height'))
    assert_no_match(/\d+px/, declared('.pi-board', 'max-height'))
  end

    def test_compact_cards_take_one_line_and_leave_out_what_is_not_needed
      assert_equal 'flex', declared('.pi-board--compact .pi-card', 'display')
      assert_equal 'nowrap', declared('.pi-board--compact .pi-card', 'white-space')
      %w[status assignee forecast].each do |part|
        assert_equal 'none', declared(".pi-board--compact .pi-card__#{part}", 'display'), part
      end
    end

    def test_a_collapsed_row_hides_its_cards_and_keeps_its_header
      assert_equal 'none', declared('.pi-lane--collapsed .pi-cell__cards', 'display')
      assert_equal '0', declared('.pi-lane--collapsed.pi-cell', 'min-height')
    end

    def test_the_choices_are_kept_for_the_next_visit
      layout = script('pi_board_layout.js')

      assert_includes layout, 'localStorage'
      assert_includes layout, 'catch (e)'
      assert_includes layout, 'piBoardCompactCards'
      assert_includes layout, 'piBoardCollapsedRows'
    end

    def test_the_collapsed_rows_are_applied_again_after_a_refresh
      assert_includes script('pi_board_layout.js'), 'MutationObserver'
    end

    def test_a_link_or_button_in_a_row_header_does_not_collapse_it_and_the_keyboard_does
      layout = script('pi_board_layout.js')

      assert_includes layout, "'a, button'"
      assert_includes layout, "'Enter'"
      assert_includes layout, "' '"
    end

    def test_the_lines_follow_a_change_of_the_layout_and_skip_cards_that_are_not_drawn
      assert_includes script('pi_board_layout.js'), "new Event('resize')"
      assert_includes script('pi_board_lines.js'), 'offsetParent === null'
    end
  end
