# frozen_string_literal: true

require_relative '../test_helper'

# PB-405 is stylesheet and script only, and the repository has no browser tests, so these tests
# pin what the story promises: the rule that dims, that it keeps the cards operable and
# readable and does not depend on the feature's color, and the two ways to end the highlight.
# How it looks is checked by hand.
class PiBoardDimmingTest < ActiveSupport::TestCase
  ASSETS = File.expand_path('../../assets', __dir__)

  def stylesheet = File.read(File.join(ASSETS, 'stylesheets', 'pi_board.css'))
  def script = File.read(File.join(ASSETS, 'javascripts', 'pi_board_features.js'))

  def dimming_rule
    stylesheet[/\.pi-board--feature-selected \.pi-card:not\(\.pi-card--feature\)\s*\{([^}]*)\}/, 1]
  end

  def test_cards_outside_the_selected_feature_are_dimmed
    assert_not_nil dimming_rule, 'the rule that dims the other cards is missing'
  end

  def test_dimmed_cards_stay_operable_and_readable
    assert_no_match(/pointer-events|opacity|visibility|display/, dimming_rule.to_s)
    assert_match(/color:\s*#555/, dimming_rule.to_s)
  end

  def test_the_difference_does_not_depend_on_the_feature_color
    assert_no_match(/--pi-feature-color/, dimming_rule.to_s)
  end

  def test_selecting_again_or_pressing_escape_ends_the_highlight
    assert_includes script, 'pi-board--feature-selected'
    assert_includes script, 'selected = selected === id ? null : id'
    assert_includes script, "'Escape'"
  end
end
