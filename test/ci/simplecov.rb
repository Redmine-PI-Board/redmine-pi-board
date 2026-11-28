# frozen_string_literal: true

# Test coverage of the plugin alone (.gitlab-ci.yml, job test): CI copies this
# file to Redmine's root as .simplecov, which SimpleCov reads when Redmine's test
# helper starts it (COVERAGE=1). Besides Redmine's HTML report it writes a
# Cobertura report (gem simplecov-cobertura), from which GitLab marks covered
# and uncovered lines in merge requests, and coverage.json (SimpleCov's JSON
# formatter) for SonarQube, which cannot read the .resultset.json of SimpleCov
# 0.18 and later. To run it locally, from Redmine's root:
#   cp plugins/redmine_pi_board/test/ci/simplecov.rb .simplecov
#   COVERAGE=1 bin/rails test plugins/redmine_pi_board/test
# (with gem 'simplecov-cobertura' in Redmine's Gemfile.local), then open
# plugins/redmine_pi_board/coverage/index.html.

# Paths in the reports are relative to the plugin, as in its repository.
SimpleCov.root File.expand_path('plugins/redmine_pi_board')
# Files no test loads count as uncovered, instead of being left out.
SimpleCov.track_files '{init.rb,app/**/*.rb,lib/**/*.rb}'

# With parallel workers (PARALLEL_WORKERS), each worker saves its part when it
# ends and this process merges them (SimpleCov's README, "Running tests in
# parallel"). Rails also runs the teardown in this process, without a worker.
require 'active_support/lazy_load_hooks'
ActiveSupport.on_load(:active_support_test_case) do
  parallelize_setup {|worker| SimpleCov.command_name "#{SimpleCov.command_name}-#{worker}"}
  parallelize_teardown {|worker| SimpleCov.result if worker}
end

SimpleCov.at_exit do
  SimpleCov.result.format!
  require 'simplecov-cobertura'
  SimpleCov::Formatter::CoberturaFormatter.new.format(SimpleCov.result)
  require 'simplecov_json_formatter'
  SimpleCov::Formatter::JSONFormatter.new.format(SimpleCov.result)
end
