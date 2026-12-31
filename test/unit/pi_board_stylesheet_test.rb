# frozen_string_literal: true

require_relative '../test_helper'

# What the stylesheet promises for a dense board, and the markup of the card that the script
# draws, read from the files because the fast suite has no browser. What the script does
# (choices kept, rows collapsed by keyboard) is tested in a browser, test/system.
class PiBoardStylesheetTest < ActiveSupport::TestCase
  ASSETS = File.expand_path('../../assets', __dir__)

  def stylesheet = File.read(File.join(ASSETS, 'stylesheets', 'pi_board.css')).gsub(%r{/\*.*?\*/}m, '')
  def script(name = 'pi_board_render.js') = File.read(File.join(ASSETS, 'javascripts', name))

  # The declarations of every rule that names exactly this selector.
  def rules(selector)
    stylesheet.scan(/([^{}]+)\{([^}]*)\}/).filter_map do |selectors, body|
      body if selectors.split(',').map(&:strip).include?(selector)
    end
  end

  def declared(selector, property)
    rules(selector).filter_map { |body| body[/(?:\A|[\s;])#{Regexp.escape(property)}:\s*([^;]+)/, 1]&.strip }.last
  end

  # The elements of the head or the second line of the card, up to the end of their list.
  def part(name) = script[/class: 'pi-card__#{name}' \}, \[(.*?)\n      \]\),/m, 1]

  def test_the_iteration_headers_stay_on_top
    assert_equal 'sticky', declared('.pi-board__header', 'position')
    assert_equal '0', declared('.pi-board__header', 'top')
  end

  def test_the_corner_stays_in_both_directions
    %w[position top left].zip(%w[sticky 0 0]).each { |property, value| assert_equal value, declared('.pi-board__corner', property) }
  end

  # The name of a collapsed iteration runs down over its strip, so it must lie
  # above the sticky team loads of the people view, which would cover it.
  def test_the_name_of_a_collapsed_iteration_lies_above_the_team_loads
    assert_operator declared('.pi-board__header.pi-col--collapsed', 'z-index').to_i, :>, declared('.pi-board__team-load', 'z-index').to_i
  end

  def test_the_row_headers_stay_on_the_left
    ['.pi-board__team', '.pi-board__team-header'].each do |selector|
      assert_equal 'sticky', declared(selector, 'position'), selector
      assert_equal '0', declared(selector, 'left'), selector
    end
  end

  def test_the_row_name_stays_in_view_while_its_row_scrolls
    assert_equal 'sticky', declared('.pi-board__team-name', 'position')
    assert_match(/--pi-header-height/, declared('.pi-board__team-name', 'top'))
  end

  def test_the_team_row_of_the_people_view_stays_above_its_people
    ['.pi-board__team-header', '.pi-board__team-load'].each do |selector|
      assert_equal 'sticky', declared(selector, 'position'), selector
      assert_match(/--pi-header-height/, declared(selector, 'top'), selector)
    end
    assert_operator declared('.pi-board__team-header', 'z-index').to_i, :>, declared('.pi-board__team', 'z-index').to_i
  end

  def test_the_rows_of_a_collapsed_team_are_hidden
    assert_equal 'none', declared('.pi-lane--hidden', 'display')
  end

  def test_the_menus_of_the_toolbar_open_over_the_board
    assert_equal 'absolute', declared('.pi-menu__panel', 'position')
    assert_operator declared('.pi-menu__panel', 'z-index').to_i, :>, declared('.pi-board__corner', 'z-index').to_i
  end

  def test_focus_mode_hides_the_header_and_the_menu_of_redmine
    %w[#header #top-menu #main-menu #sidebar].each do |id|
      assert_equal 'none', declared("body.pi-board-focus #{id}", 'display'), id
    end
  end

  def test_the_overview_draws_a_card_as_a_square_with_a_red_frame_for_a_warning
    square = '.pi-board.pi-board--overview .pi-cell:not(.pi-row--cards) .pi-card'
    assert_equal '8px', declared(square, 'width')
    assert_equal '8px', declared(square, 'height')
    assert_equal 'none', declared("#{square} > *", 'display')
    assert_equal '#b3261e', declared("#{square}--warning", 'border-color')
    assert_equal '1px dotted #8a6d00', declared("#{square}--no-feature", 'border')
    assert_equal '0.35', declared("#{square}--closed", 'opacity')
  end

  # About 33 px per person in the overview: the cell's first line beside its squares, no "+".
  def test_the_overview_puts_the_first_line_beside_the_squares
    cell = '.pi-board--overview .pi-cell:not(.pi-row--cards)'
    assert_equal 'row', declared(cell, 'flex-direction')
    assert_equal '0 0 5.2rem', declared("#{cell} > .pi-cell__load", 'flex')
    assert_equal 'none', declared("#{cell} .pi-cell__add-task", 'display')
  end

  def test_the_load_bar_shows_only_in_the_overview_and_turns_red_over_capacity
    assert_equal 'none', declared('.pi-cell__bar', 'display')
    assert_equal 'block', declared('.pi-board--overview .pi-cell__bar', 'display')
    assert_equal '#b3261e', declared('.pi-cell__load--over .pi-cell__bar-fill', 'background')
  end

  def test_the_side_panel_sits_beside_the_board_and_closes_to_nothing
    assert_equal '0 0 22rem', declared('.pi-side', 'flex')
    assert_equal 'none', declared('.pi-board-layout--side-closed .pi-side', 'display')
  end

  # One line per feature in the side panel, "Break down" under the selected one only.
  def test_a_feature_is_one_line_and_break_down_shows_on_the_selected_one
    assert_equal 'grid', declared('.pi-side .pi-feature', 'display')
    assert_equal 'none', declared('.pi-side .pi-feature__breakdown', 'display')
    assert_equal 'inline-block', declared('.pi-side .pi-feature--selected .pi-feature__breakdown', 'display')
    assert_equal 'nowrap', declared('.pi-side__tab', 'white-space')
  end

  def test_the_backlog_in_the_unplanned_tab_scrolls_with_the_panel_and_folds_empty_features
    assert_equal 'none', declared('.pi-side .pi-backlog', 'max-height')
    assert_equal 'none', declared('.pi-backlog__feature--folded .pi-backlog__tasks', 'display')
  end

  def test_the_count_of_a_string_in_the_overview_is_centred_and_red_for_a_wrong_order
    assert_equal 'middle', declared('.pi-line__count', 'text-anchor')
    assert_equal '#b3261e', declared('.pi-line__count--red', 'fill')
  end

  # An empty cell keeps room to drop a card: 4.5rem, not 8rem.
  def test_an_empty_cell_is_low
    assert_equal '4.5rem', declared('.pi-cell', 'min-height')
  end

  def test_the_left_edge_of_a_card_belongs_to_the_feature_alone
    assert_equal '4px solid var(--pi-feature-color, #9e9e9e)', declared('.pi-card', 'border-left')
    %w[.pi-card--warning .pi-card--caution .pi-card--closed .pi-card--expected-spillover].each do |state|
      assert_empty declared(state, 'border-left-color').to_s, state
      assert_empty declared(state, 'border-left').to_s, state
    end
  end

  def test_a_card_without_a_feature_has_a_dotted_edge
    assert_equal 'dotted', declared('.pi-card--no-feature', 'border-left-style')
  end

  def test_the_state_of_a_card_is_a_light_tint
    assert_equal '#fdecea', declared('.pi-card--warning', 'background')
    assert_equal '#fff4e5', declared('.pi-card--caution', 'background')
    assert_equal '#fffbef', declared('.pi-card--expected-spillover', 'background')
  end

  # WCAG 1.4.3 and 2.5.8: small text keeps a contrast of 4.5:1, the buttons on a card are 24 px.
  def luminance(color)
    hex = color.delete('#')
    hex = hex.chars.map { |digit| digit * 2 }.join if hex.length == 3
    red, green, blue = hex.scan(/../).map { |pair| pair.hex / 255.0 }.map { |c| c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4 }
    (0.2126 * red) + (0.7152 * green) + (0.0722 * blue)
  end

  def contrast(foreground, background)
    light, dark = [luminance(foreground), luminance(background)].sort.reverse
    (light + 0.05) / (dark + 0.05)
  end

  def test_small_text_keeps_a_contrast_of_at_least_4_5_to_1
    cards = %w[.pi-card .pi-card--warning .pi-card--caution .pi-card--closed .pi-card--expected-spillover]
            .map { |selector| declared(selector, 'background') }
    checks = [['.pi-card__meta', cards], ['.pi-card__status', cards], ['.pi-card--closed .pi-card__meta', [declared('.pi-card--closed', 'background')]],
              ['.pi-card__spillover', [declared('.pi-card--expected-spillover', 'background')]],
              ['.pi-cell__load--unset', [declared('.pi-cell__load--unset', 'background')]],
              ['.pi-cell__unestimated', %w[.pi-cell__load .pi-cell__load--unset].map { |selector| declared(selector, 'background') }],
              ['.pi-backlog__empty', ['#fff']]]
    checks.each do |selector, backgrounds|
      backgrounds.each do |background|
        ratio = contrast(declared(selector, 'color'), background)
        assert_operator ratio, :>=, 4.5, "#{selector} on #{background} is #{ratio.round(2)}:1"
      end
    end
  end

  def test_card_text_is_between_11_and_12_px
    assert_equal '12px', declared('.pi-card', 'font-size')
    %w[.pi-card__meta .pi-card__spillover .pi-card__tag .pi-card__deps].each { |selector| assert_equal '11px', declared(selector, 'font-size'), selector }
  end

  def test_the_buttons_on_a_card_are_at_least_24_px
    assert_equal '24px', declared('.pi-card__deps', 'min-width')
    %w[.pi-card__deps .pi-cell__more .pi-cell__add-task].each { |selector| assert_equal '24px', declared(selector, 'min-height'), selector }
  end

  # In the overview a click on the load of a cell closes a row that is open as cards, so the click area of
  # an absence bar does not reach over it there.
  def test_the_click_area_of_an_absence_bar_leaves_the_load_alone_in_the_overview
    assert_equal '24px', declared('button.pi-absence::after', 'height')
    assert_equal 'none', declared('.pi-board--overview button.pi-absence::after', 'content')
  end

  def test_the_extra_tags_show_in_a_tooltip_that_leaves_the_card_alone
    assert_equal 'fixed', declared('.pi-tip', 'position')
    assert_equal 'none', declared('.pi-tip', 'pointer-events')
  end

  def test_remove_from_pi_is_an_entry_in_a_menu_with_a_click_target_of_24_px
    assert_equal '24px', declared('.pi-feature__menu > summary', 'min-height')
    assert_equal '24px', declared('.pi-feature__remove', 'min-height')
  end

  def test_a_cell_never_scrolls
    assert_nil declared('.pi-cell', 'max-height')
    assert_nil declared('.pi-cell__cards', 'overflow-y')
  end

  def test_cards_beyond_the_limit_are_hidden_and_the_link_looks_clickable
    assert_equal 'none', declared('.pi-board .pi-cell .pi-card.pi-card--beyond', 'display')
    assert_equal 'pointer', declared('.pi-cell__more', 'cursor')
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
    %w[status forecast tags].each do |part|
      assert_equal 'none', declared(".pi-board--compact .pi-card__#{part}", 'display'), part
    end
  end

  def test_the_row_arrow_is_big_enough_to_hit_and_looks_clickable
    assert_equal 'pointer', declared('.pi-lane-arrow', 'cursor')
    assert_equal '24px', declared('.pi-lane-arrow', 'min-width')
    assert_equal '24px', declared('.pi-lane-arrow', 'min-height')
  end

  def test_a_collapsed_row_hides_its_cards_and_keeps_its_header
    assert_equal 'none', declared('.pi-lane--collapsed .pi-cell__cards', 'display')
    assert_equal '0', declared('.pi-lane--collapsed.pi-cell', 'min-height')
  end

  def test_the_head_holds_the_number_and_the_icons_but_not_the_status
    head = part('head')

    assert_includes head, 'pi-card__id'
    assert_includes head, "icon('warning'"
    assert_not_includes head, 'pi-card__status'
    assert_not_includes head, 'pi-card__priority'
  end

  def test_the_second_line_holds_estimate_status_and_initials
    meta = part('meta')

    %w[pi-card__estimate pi-card__forecast pi-card__status pi-card__priority pi-card__assignee].each do |name|
      assert_includes meta, name
    end
    assert_includes meta, 'c.assignee_initials'
    assert_includes meta, 'title: c.assignee'
  end

  def test_the_dependency_button_is_drawn_only_when_there_are_dependencies
    assert_includes script, "(deps.predecessors > 0 || deps.successors > 0) && el('button'"
  end

  def test_add_task_is_a_plus_that_names_itself_for_screen_readers
    assert_includes script, "text: '+', attrs: { type: 'button', title: board.texts.add_task"
    assert_includes script, "'aria-label': board.texts.add_task"
  end

  def test_the_card_puts_the_number_and_the_subject_on_the_first_line
    card = '.pi-board:not(.pi-board--compact) .pi-card'

    assert_equal 'grid', declared(card, 'display')
    assert_equal '1', declared("#{card} > .pi-card__head", 'grid-column')
    assert_equal '2', declared("#{card} > .pi-card__subject", 'grid-column')
    assert_equal '1 / -1', declared("#{card} > *", 'grid-column')
  end

  def test_the_people_view_does_not_repeat_the_person
    assert_equal 'none', declared('.pi-cell--lane .pi-card__assignee', 'display')
  end

  def test_the_compact_card_keeps_the_initials
    assert_nil declared('.pi-board--compact .pi-card__assignee', 'display')
  end

  # A one-line card is 42 px (16 + 18 px lines, padding, border), and the dependency button
  # sits in the second line instead of a line of its own across the card.
  def test_a_one_line_card_is_42_px_and_the_dependencies_are_in_the_second_line
    card = '.pi-board:not(.pi-board--compact) .pi-card'

    assert_equal '16px', declared(card, 'line-height')
    assert_equal '3px 6px', declared(card, 'padding')
    assert_equal '18px', declared('.pi-board:not(.pi-board--compact) .pi-card__meta', 'line-height')
    assert_includes part('meta'), "'pi-card__deps'"
  end

  def test_a_long_subject_wraps_onto_a_second_line_and_is_cut_after_it
    subject = '.pi-board:not(.pi-board--compact) .pi-card__subject'

    assert_equal 'normal', declared(subject, 'white-space')
    assert_equal '2', declared(subject, '-webkit-line-clamp')
  end

  def test_the_plus_sits_in_the_first_line_of_the_cell
    assert_equal 'absolute', declared('.pi-cell__add-task', 'position')
    assert_equal 'relative', declared('.pi-cell', 'position')
    assert_equal '0', declared('.pi-cell__add-task', 'top')
  end

  def test_the_secondary_text_of_a_dimmed_card_keeps_a_contrast_of_at_least_4_5_to_1
    dimmed = '.pi-board--feature-selected .pi-card:not(.pi-card--feature)'
    background = declared(dimmed, 'background')
    %w[.pi-card__status .pi-card__meta .pi-card__spillover].each do |part|
      ratio = contrast(declared("#{dimmed} #{part}", 'color'), background)
      assert_operator ratio, :>=, 4.5, "#{part} on #{background} is #{ratio.round(2)}:1"
    end
  end
end
