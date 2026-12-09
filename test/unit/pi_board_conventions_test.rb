# frozen_string_literal: true

require_relative '../test_helper'

# The shape the plugin promises to keep (CONTRIBUTING.md, "Where code goes"),
# checked here so that a slip shows in the tests and not in someone's Redmine.
class PiBoardConventionsTest < ActiveSupport::TestCase
  ROOT = File.expand_path('../..', __dir__)

  def all_controllers
    Dir[File.join(ROOT, 'app/controllers/*_controller.rb')].map { |file| File.basename(file, '.rb').camelize.constantize } - [PiBoardBaseController]
  end

  # The controllers of the program board, which Redmine's project permissions guard, and their actions
  # as "controller/action". The other controllers are administration pages.
  def controllers
    all_controllers.select { |controller| controller < PiBoardBaseController }
  end

  def actions(of = controllers)
    of.flat_map { |controller| controller.public_instance_methods(false).map { |action| "#{controller.controller_path}/#{action}" } }
  end

  def permitted_actions
    Redmine::AccessControl.permissions.select { |permission| permission.project_module == :program_board }.flat_map(&:actions)
  end

  # Redmine refuses an action that no permission names: a new action without one answers 403 for everyone.
  def test_every_action_has_a_permission
    assert_empty actions - permitted_actions, 'actions that no permission in init.rb names'
  end

  # A controller outside the program board is an administration page, for administrators only.
  def test_every_other_controller_is_for_administrators
    others = all_controllers - controllers
    assert_not_empty others
    others.each do |controller|
      filters = controller._process_action_callbacks.select { |callback| callback.kind == :before }.map(&:filter)
      assert_includes filters, :require_admin, "#{controller} must require an administrator"
    end
  end

  # A permission that names an action which is gone protects nothing and hides a typo.
  def test_every_permission_names_an_action_that_exists
    assert_empty permitted_actions - actions, 'actions in the permissions of init.rb that no controller has'
  end

  def test_every_action_has_a_route
    routed = Rails.application.routes.routes.map { |route| "#{route.defaults[:controller]}/#{route.defaults[:action]}" }

    assert_empty actions(all_controllers) - routed, 'actions without a route in config/routes.rb'
  end

  # The board deletes no issue: its only deletions are a dependency, a feature's PI and an iteration of its own calendar.
  def test_no_route_of_the_board_deletes_an_issue
    deletions = Rails.application.routes.routes.select { |route| route.verb == 'DELETE' }
                     .map { |route| "#{route.defaults[:controller]}##{route.defaults[:action]}" }
                     .select { |name| name.start_with?('pi_board_', 'program_boards') }

    assert_equal %w[pi_board_dependencies#destroy pi_board_feature_pis#destroy pi_board_iterations#destroy], deletions.sort
  end

  # Redmine and every other plugin share one namespace with us.
  def test_files_and_tables_carry_the_prefix_of_the_plugin
    names = Dir[File.join(ROOT, '{app,lib}/**/*.rb')].map { |file| File.basename(file) }
    models = Dir[File.join(ROOT, 'app/models/*.rb')].map { |file| File.basename(file, '.rb').camelize.constantize }

    assert_empty(names.reject { |name| name.start_with?('pi_board_', 'program_boards_') }, 'files without the prefix pi_board_')
    assert_empty(models.reject { |model| model.table_name.start_with?('pi_board_') }, 'tables without the prefix pi_board_')
  end

  # The plugin's own data is the capacity table, the plugin's own calendar and the
  # change log of the boards, which only says which issue changed when; settings
  # are Redmine's.
  # Feature colors are derived from the issue number, not stored.
  def test_the_plugin_keeps_no_copy_of_issue_data
    tables = ActiveRecord::Base.connection.tables.grep(/\Api_board/)

    assert_equal %w[pi_board_capacities pi_board_changes pi_board_iterations], tables.sort
    assert_equal %w[created_at days id pi_board_iteration_id updated_at user_id version_id],
                 ActiveRecord::Base.connection.columns('pi_board_capacities').map(&:name).sort
    assert_equal %w[created_at id issue_id project_id], ActiveRecord::Base.connection.columns('pi_board_changes').map(&:name).sort
    assert_equal %w[created_at end_date id locked number pi start_date updated_at],
                 ActiveRecord::Base.connection.columns('pi_board_iterations').map(&:name).sort
  end

  # In production Redmine loads every file of app/ and lib/ at start, and each must define the class its name says.
  def test_every_file_defines_the_class_its_name_says
    Dir[File.join(ROOT, '{app/*,lib}')].select { |dir| File.directory?(dir) && Dir[File.join(dir, '**/*.rb')].any? }.each do |dir|
      assert_nothing_raised { Rails.autoloaders.main.eager_load_dir(dir) }
    end
  end

  # A default nobody reads is a dead setting; a setting without a default is missing from a fresh installation.
  def test_every_setting_has_a_default_and_is_read
    defaults = Redmine::Plugin.find(:redmine_pi_board).settings[:default].keys
    source = File.read(File.join(ROOT, 'app/services/pi_board_settings.rb'))
    read = (source.scan(/@values\[:(\w+)\]/) + source.scan(/(?:issue_field|custom_field)\((?:[A-Z]\w+, )?:(\w+)/)).flatten.uniq

    assert_empty defaults - read, 'defaults in init.rb that PiBoardSettings never reads'
    assert_empty read - defaults, 'settings PiBoardSettings reads that have no default in init.rb'
  end

  # Only PiBoardSettings knows where the settings are stored, so settings per project can be added behind it.
  def test_only_the_settings_class_reads_the_stored_settings
    readers = Dir[File.join(ROOT, 'app/**/*.{rb,erb}')].select { |file| File.read(file).include?('Setting.plugin_redmine_pi_board') }

    assert_equal ['app/services/pi_board_settings.rb'], readers.map { |file| file.delete_prefix("#{ROOT}/") }
  end

  # A new contributor finds a class through the developer guide, so the guide must not fall behind the code.
  def test_the_developer_guide_names_every_class
    guide = File.read(File.join(ROOT, 'docs/developers.md'))
    classes = Dir[File.join(ROOT, 'app/{services,models,jobs,channels,controllers}/*.rb')].map { |file| File.basename(file, '.rb').camelize }

    assert_empty classes.reject { |name| guide.include?("`#{name}`") },
                 'classes that docs/developers.md does not name: add each, in backticks, to "Main services" or "Controllers"'
  end

  def test_changes_to_issues_and_relations_reach_the_boards
    assert Issue.include?(PiBoardChangeHooks::Issue)
    assert IssueRelation.include?(PiBoardChangeHooks::Relation)
  end
end
