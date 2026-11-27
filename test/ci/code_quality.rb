# frozen_string_literal: true

# Turns the JSON report of RuboCop or Brakeman into a GitLab Code Quality report,
# so a merge request lists the findings it adds or fixes (.gitlab-ci.yml, jobs
# rubocop and brakeman). Format: https://docs.gitlab.com/ci/testing/code_quality/
#
#   ruby code_quality.rb rubocop|brakeman REPORT.json > gl-code-quality.json
#
# The tools run from Redmine's root, so their paths start with the plugin's
# folder; GitLab needs them relative to the plugin's repository. Brakeman also
# checks Redmine's Gemfile.lock, which is not the plugin's to fix: only findings
# in the plugin's files are kept. For brakeman the script prints those findings
# and exits with 1 if there are any.
require 'json'
require 'digest'

PLUGIN = 'plugins/redmine_pi_board/'

def finding(tool, path, line, check, message, severity)
  {
    description: "#{check}: #{message}",
    check_name: check,
    fingerprint: Digest::SHA256.hexdigest([tool, path, check, message].join("\0")),
    severity: severity,
    location: {path: path.delete_prefix(PLUGIN), lines: {begin: line || 1}}
  }
end

# A fingerprint must be unique; GitLab compares them to tell new from fixed findings.
def unique(findings)
  seen = Hash.new(0)
  findings.each {|f| f[:fingerprint] = "#{f[:fingerprint]}-#{seen[f[:fingerprint]] += 1}"}
end

RUBOCOP_SEVERITY = {'info' => 'info', 'refactor' => 'minor', 'convention' => 'minor',
                    'warning' => 'major', 'error' => 'critical', 'fatal' => 'blocker'}.freeze
BRAKEMAN_SEVERITY = {'High' => 'critical', 'Medium' => 'major', 'Weak' => 'minor'}.freeze

tool, file = ARGV
report = JSON.parse(File.read(file))
findings =
  case tool
  when 'rubocop'
    report['files'].flat_map do |f|
      f['offenses'].map do |o|
        finding(tool, f['path'], o.dig('location', 'start_line'), o['cop_name'], o['message'],
                RUBOCOP_SEVERITY.fetch(o['severity'], 'minor'))
      end
    end
  when 'brakeman'
    report['warnings'].select {|w| w['file'].start_with?(PLUGIN)}.map do |w|
      warn "#{w['confidence']} #{w['warning_type']}: #{w['message']} (#{w['file']}:#{w['line']}, #{w['link']})"
      finding(tool, w['file'], w['line'], w['check_name'], w['message'],
              BRAKEMAN_SEVERITY.fetch(w['confidence'], 'major'))
    end
  else
    abort 'usage: ruby code_quality.rb rubocop|brakeman REPORT.json'
  end

puts JSON.pretty_generate(unique(findings))
exit 1 if tool == 'brakeman' && findings.any?
