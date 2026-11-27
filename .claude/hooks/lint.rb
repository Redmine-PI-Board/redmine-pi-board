#!/usr/bin/env ruby
# frozen_string_literal: true

# PostToolUse hook for Claude Code (.claude/settings.json): after an Edit or
# Write, corrects what RuboCop or ESLint can correct safely in the changed file
# and shows Claude what is left (exit 2 sends stderr to Claude). Files the
# linters do not check, and setups without Redmine or node_modules, pass.
require 'json'
require 'open3'

plugin = File.expand_path('../..', __dir__)
redmine = File.expand_path('../..', plugin)
path = File.expand_path(JSON.parse($stdin.read).dig('tool_input', 'file_path').to_s)
exit 0 unless path.start_with?("#{plugin}/") && File.file?(path)

relative = path.delete_prefix("#{plugin}/")
exit 0 if relative.start_with?('node_modules/', 'test/load/results/')

command, dir =
  case relative
  when /\.(rb|rake)\z/
    exit 0 unless File.exist?(File.join(redmine, 'Gemfile'))
    [%W[bundle exec rubocop -a --format simple -c plugins/redmine_pi_board/.rubocop.yml
        plugins/redmine_pi_board/#{relative}], redmine]
  when /\.m?js\z/
    eslint = File.join(plugin, 'node_modules/.bin/eslint')
    exit 0 unless File.exist?(eslint)
    [[eslint, '--fix', relative], plugin]
  else
    exit 0
  end

output, status = Open3.capture2e(*command, chdir: dir)
exit 0 if status.success?

warn "Lint offenses left in #{relative} after the safe fixes; fix them:\n#{output}"
exit 2
