# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# The colors of the PI-Features (PB-203). How they look is checked by hand.
class PiBoardFeatureColorsTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  ASSETS = File.expand_path('../../assets', __dir__)

  def test_a_color_is_derived_from_the_feature_and_the_same_every_time
    assert_equal PiBoardFeatures.color_for(1001), PiBoardFeatures.color_for(1001)
    assert_includes PiBoardFeatures::PALETTE, PiBoardFeatures.color_for(1001)
  end

  def test_consecutive_issue_numbers_get_different_colors
    size = PiBoardFeatures::PALETTE.size
    colors = (1001...(1001 + size)).map { |id| PiBoardFeatures.color_for(id) }

    assert_equal size, colors.uniq.size
  end

  def test_the_palette_has_neither_grey_nor_red
    assert_empty PiBoardFeatures::PALETTE & %w[#888888 #9e9e9e #bbbbbb #b3261e #d62728]
  end

  def test_the_entries_of_the_panel_use_the_palette
    with_backlog_board do |board|
      feature = board.feature

      entry = board.backlog.groups.filter_map(&:entry).find { |e| e.issue.id == feature.id }

      assert_equal PiBoardFeatures.color_for(feature.id), entry.color
    end
  end

  def test_the_script_no_longer_takes_the_color_from_the_panel
    script = File.read(File.join(ASSETS, 'javascripts', 'pi_board_features.js'))

    assert_not_includes script, "removeProperty('--pi-feature-color')"
    assert_not_includes script, "setProperty('--pi-feature-color'"
  end
end
