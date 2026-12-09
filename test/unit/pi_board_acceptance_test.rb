# frozen_string_literal: true

require_relative '../test_helper'

# The acceptance criteria the plugin was built from and the tests that prove
# them (test/acceptance): every criterion of a story that was built names a
# test or says what is open, every test it names exists, and every scenario
# test is named.
class PiBoardAcceptanceTest < ActiveSupport::TestCase
  TESTS = File.expand_path('..', __dir__)
  ENTRIES = Dir[File.join(TESTS, 'acceptance/*.yml')].flat_map { |file| YAML.load_file(file).to_a }

  # Every criterion as [name, entry]: "PB-301 (3)" for a criterion of a story, "R4" for a requirement.
  def criteria
    ENTRIES.flat_map do |id, entry|
      next [] if entry['not_built']
      next [[id, entry]] if entry['text']

      entry.fetch('criteria').map { |number, criterion| ["#{id} (#{number})", criterion] }
    end
  end

  def test_every_criterion_names_what_proves_it
    open = criteria.select { |_, criterion| %w[tests elsewhere gap].all? { |key| criterion[key].blank? } }.map(&:first)

    assert_empty open, 'criteria without a test, a place where they are checked or a gap (test/acceptance/README.md)'
  end

  def test_every_test_a_criterion_names_exists
    missing = criteria.flat_map do |name, criterion|
      Array(criterion['tests']).reject { |test| defined_test?(test) }.map { |test| "#{name}: #{test}" }
    end

    assert_empty missing, 'tests that a criterion names and that do not exist (renamed or removed?)'
  end

  def test_every_scenario_is_named_by_a_requirement_or_a_criterion
    named = criteria.flat_map { |_, criterion| Array(criterion['tests']) }
    scenarios = Dir[File.join(TESTS, 'system/scenarios/*_test.rb')].flat_map do |path|
      File.read(path).scan(/^\s*def (test_\w+)/).flatten.map { |name| "#{path.delete_prefix("#{TESTS}/")}##{name}" }
    end

    assert_empty scenarios - named, 'scenario tests that no requirement or criterion names (test/acceptance/README.md)'
  end

  private

  # "functional/board_move_test.rb#test_a_card_moves": a test method of a file below test/.
  def defined_test?(reference)
    file, name = reference.split('#', 2)
    path = File.join(TESTS, file)
    name.present? && File.file?(path) && File.read(path).match?(/^\s*def #{Regexp.escape(name)}\b/)
  end
end
