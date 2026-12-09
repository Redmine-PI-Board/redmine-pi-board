# frozen_string_literal: true

# The boards of realistic size for the load test (CONTRIBUTING.md, "Load test").
namespace :redmine do
  namespace :pi_board do
    namespace :load_test do
      desc 'Creates the load test boards. SIZE=760|2250|all (default all), PASSWORD for the 25 test users.'
      task seed: :environment do
        require_relative '../../test/load/pi_board_load_test_seed'
        password = ENV['PASSWORD'].presence or abort 'Set PASSWORD for the test users.'
        known = PiBoardLoadTestSeed::SIZES
        size = ENV['SIZE'].presence || 'all'
        sizes = size == 'all' ? known.values : [known[size] || abort("Unknown SIZE #{size}: use #{known.keys.join(', ')} or all.")]
        User.current = User.admin.active.first
        seed = PiBoardLoadTestSeed.new(password: password)
        sizes.each { |size| seed.seed(size) }
      end

      desc 'Removes the load test boards, users, role, team values and PI start dates.'
      task remove: :environment do
        require_relative '../../test/load/pi_board_load_test_seed'
        User.current = User.admin.active.first
        PiBoardLoadTestSeed.new(password: nil).remove
      end
    end
  end
end
