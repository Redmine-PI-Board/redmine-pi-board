# frozen_string_literal: true

# Test coverage of the plugin alone (.gitlab-ci.yml, job test): CI copies this
# file to Redmine's root as .simplecov, which SimpleCov reads when Redmine's test
# helper starts it (COVERAGE=1). Besides Redmine's HTML report it writes a
# Cobertura report (gem simplecov-cobertura), from which GitLab marks covered
# and uncovered lines in merge requests. To run it locally, from Redmine's root:
#   cp plugins/redmine_pi_board/test/ci/simplecov.rb .simplecov
#   COVERAGE=1 bin/rails test plugins/redmine_pi_board/test
# (with gem 'simplecov-cobertura' in Redmine's Gemfile.local), then open
# plugins/redmine_pi_board/coverage/index.html.

# Paths in the reports are relative to the plugin, as in its repository.
SimpleCov.root File.expand_path('plugins/redmine_pi_board')
# Files no test loads count as uncovered, instead of being left out.
SimpleCov.track_files '{init.rb,app/**/*.rb,lib/**/*.rb}'

SimpleCov.at_exit do
  SimpleCov.result.format!
  require 'simplecov-cobertura'
  SimpleCov::Formatter::CoberturaFormatter.new.format(SimpleCov.result)
end
