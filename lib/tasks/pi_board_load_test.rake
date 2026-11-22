# frozen_string_literal: true

# PB-1003: the boards of realistic size for the load test (see test/load/README.md).
namespace :redmine do
  namespace :pi_board do
    namespace :load_test do
      desc 'Creates the load test boards. SIZE=760|2250|all (default all), PASSWORD for the 25 test users.'
      task seed: :environment do
        password = ENV['PASSWORD'].presence or abort 'Set PASSWORD for the test users.'
        sizes = ENV['SIZE'].presence.in?([nil, 'all']) ? PiBoardLoadTestSeed::SIZES.values : [PiBoardLoadTestSeed::SIZES.fetch(ENV['SIZE'])]
        User.current = User.admin.active.first
        seed = PiBoardLoadTestSeed.new(password: password)
        sizes.each { |size| seed.seed(size) }
      end

      desc 'Removes the load test boards, users, role, team values and PI start dates.'
      task remove: :environment do
        User.current = User.admin.active.first
        PiBoardLoadTestSeed.new(password: nil).remove
      end
    end
  end
end
