# frozen_string_literal: true

require 'open3'
require_relative '../test_helper'

# The scripts of the pipeline's jobs commit-messages and release (.gitlab-ci.yml),
# run here in a shell with what GitLab would give them.
class PiBoardPipelineTest < ActiveSupport::TestCase
  CI = YAML.unsafe_load_file(File.expand_path('../../.gitlab-ci.yml', __dir__))

  # The check of the commit messages, with these subjects as the commits of the branch.
  def check_commits(*subjects)
    log = subjects.each_with_index.map { |subject, i| "#{format('%07x', i + 1)} #{subject}" }.join("\n")
    git = "git() { printf '%s\\n' #{Shellwords.escape(log)}; }\n"
    script = CI.dig('commit-messages', 'script').find { |line| line.include?('pattern=') }
    Open3.capture2e('sh', '-c', git + script)
  end

  # The release job's script on this changelog for this tag: its status and the release notes it wrote.
  def release(changelog, tag)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'CHANGELOG.md'), changelog)
      _, status = Open3.capture2e({ 'CI_COMMIT_TAG' => tag }, 'sh', '-c', CI.dig('release', 'script').join("\n"), chdir: dir)
      [status.success?, File.read(File.join(dir, 'release-notes.md'))]
    end
  end

  CHANGELOG = <<~MD
    # Changelog

    ## [2.1.0] - 2026-12-01

    ### Features

    - Move a card to another iteration

    ## [2.0.0] - 2026-11-27

    - Older work
  MD

  def test_the_commits_of_a_branch_must_be_conventional_commits_in_lower_case
    subjects = %w[feat fix test docs refactor perf ci chore].map { |type| "#{type}(pb-302): move a card" } +
               ['docs: explain the settings', 'feat!: drop the old setting', 'chore(release): prepare for v2.1.0']
    output, status = check_commits(*subjects)
    assert status.success?, output

    rule = CI.dig('commit-messages', 'rules', 0, 'if')
    assert_includes rule, '$CI_COMMIT_BRANCH != $CI_DEFAULT_BRANCH', 'every branch but main'
    assert_includes CI.dig('commit-messages', 'script').join, 'FETCH_HEAD..HEAD', 'the commits since main'
  end

  def test_other_commits_fail_the_job_and_are_listed
    output, status = check_commits('feat(pb-302): move a card', 'Fix the board', 'feat(pb-302): Move a card', 'feature: lanes')

    assert_not status.success?
    assert_includes output, 'Fix the board'
    assert_includes output, 'feat(pb-302): Move a card'
    assert_includes output, 'feature: lanes'
    assert_not_includes output, 'move a card'
  end

  def test_the_release_notes_are_the_section_of_the_tagged_version
    success, notes = release(CHANGELOG, 'v2.1.0')

    assert success
    assert_equal "## [2.1.0] - 2026-12-01\n\n### Features\n\n- Move a card to another iteration\n\n", notes
  end

  def test_the_release_fails_if_the_changelog_does_not_start_with_the_tagged_version
    assert_not release(CHANGELOG, 'v2.2.0').first
    assert_not release(CHANGELOG, 'v2.0.0').first
  end
end
