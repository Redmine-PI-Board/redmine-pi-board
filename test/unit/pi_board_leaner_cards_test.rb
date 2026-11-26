# frozen_string_literal: true

require_relative '../test_helper'

# PB-215: the browser draws the card (pi_board_render.js) and the fast suite has no browser tests, so
# these tests pin the markup and the styles the story promises: two lines, nothing repeated.
class PiBoardLeanerCardsTest < ActiveSupport::TestCase
  ASSETS = File.expand_path('../../assets', __dir__)

  def script = File.read(File.join(ASSETS, 'javascripts', 'pi_board_render.js'))
  def stylesheet = File.read(File.join(ASSETS, 'stylesheets', 'pi_board.css')).gsub(%r{/\*.*?\*/}m, '')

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

  def test_the_compact_card_keeps_the_initials_and_hides_the_status
    assert_nil declared('.pi-board--compact .pi-card__assignee', 'display')
    assert_equal 'none', declared('.pi-board--compact .pi-card__status', 'display')
  end

  # E2E 26.11.2026: a one-line card is 42 px (16 + 18 px lines, padding, border), and the dependency button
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
end
