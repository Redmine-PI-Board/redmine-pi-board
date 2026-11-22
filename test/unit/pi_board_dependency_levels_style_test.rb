# frozen_string_literal: true

require_relative '../test_helper'

# The levels are not told apart by colour alone (PB-608 AC5): each has its own line pattern.
class PiBoardDependencyLevelsStyleTest < ActiveSupport::TestCase
  def css = File.read(File.expand_path('../../assets/stylesheets/pi_board.css', __dir__)).gsub(%r{/\*.*?\*/}m, '')
  def rule(level) = css[/\.pi-line--#{level}\s*\{([^}]*)\}/, 1].to_s
  def dash(level) = rule(level)[/stroke-dasharray:\s*([^;]+)/, 1]&.strip

  def test_each_level_has_a_colour_of_its_own
    colours = %w[blue orange red].map { |level| rule(level)[/stroke:\s*(#\h+)/, 1] }

    assert_equal 3, colours.compact.uniq.size
  end

  def test_blue_is_solid_orange_dotted_and_red_dashed
    assert_nil dash('blue')
    assert dash('orange')
    assert dash('red')
    assert_not_equal dash('orange'), dash('red')
  end
end
