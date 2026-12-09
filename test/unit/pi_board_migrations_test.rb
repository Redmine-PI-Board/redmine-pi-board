# frozen_string_literal: true

require_relative '../test_helper'

# Uninstalling the plugin runs its migrations down, installing runs them up (README.md,
# "Uninstall"); neither touches an issue.
class PiBoardMigrationsTest < ActiveSupport::TestCase
  MIGRATIONS = File.expand_path('../../db/migrate', __dir__)

  # Everything Redmine keeps of the issues: the issues, their custom field values and their history.
  def issue_data
    [Issue.order(:id).pluck(*Issue.column_names),
     CustomValue.where(customized_type: 'Issue').order(:id).pluck(:id, :custom_field_id, :customized_id, :value),
     Journal.where(journalized_type: 'Issue').order(:id).pluck(:id, :journalized_id, :notes)]
  end

  def migrate(direction)
    migrations = ActiveRecord::MigrationContext.new(MIGRATIONS).migrations
    migrations = migrations.reverse if direction == :down
    ActiveRecord::Migration.suppress_messages { migrations.each { |migration| migration.migrate(direction) } }
  end

  # The test runs the migrations inside its transaction, which only a database with
  # transactional DDL (PostgreSQL) rolls back afterwards.
  def test_uninstalling_and_installing_again_leaves_every_issue_as_it_was
    skip 'needs a database with transactional DDL' unless ActiveRecord::Base.connection.supports_ddl_transactions?
    PiBoardCapacity.create!(user_id: 2, version_id: 2, days: 3)
    before = issue_data

    migrate(:down)
    assert_not ActiveRecord::Base.connection.table_exists?(:pi_board_capacities)
    assert_equal before, issue_data

    migrate(:up)
    assert ActiveRecord::Base.connection.table_exists?(:pi_board_capacities)
    assert_equal before, issue_data
  ensure
    PiBoardCapacity.reset_column_information
  end
end
