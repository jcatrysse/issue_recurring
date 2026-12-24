require_relative '../test_helper'

class MigrationsTest < IssueRecurringIntegrationTestCase
  self.use_transactional_tests = false

  # NOTE: remove when https://www.redmine.org/issues/31116 is fixed
  Redmine::Plugin::MigrationContext.class_eval do
    def current_version
      Redmine::Plugin::Migrator.current_version
    end
  end

  def migrate(version)
    clear_statements
    # Force refresh of schema_migration state
    Redmine::Plugin::Migrator.instance_variable_get(:@all_versions)
      &.delete('issue_recurring')

    ActiveRecord::Migration.suppress_messages do
      Redmine::Plugin.migrate('issue_recurring', version)
    end
  ensure
    clear_statements
  end

  # PostgreSQL refuses a statement prepared when the table had other columns
  def clear_statements
    ActiveRecord::Base.connection.clear_cache!
  end

  def setup
    super

    @plugin = Redmine::Plugin.find('issue_recurring')
    @issue1 = issues(:issue_01)
    @issue2 = issues(:issue_02)
  end

  def teardown
    # Tests here run without transactions. Leave the plugin fully migrated
    # (test_migration_003 ends at version 2) and without the recurrences
    # created here, for the tests that run after these in the same process.
    migrate @plugin.latest_migration
    [::Issue, ::IssueRecurrence, IssueRecurrence].each(&:reset_column_information)
    IssueRecurrence.delete_all
    super
  end

  class IssueRecurrence < ActiveRecord::Base
  end

  def test_migrate_with_no_recurrences
    assert 0, IssueRecurrence.count
    migrate 0
    migrate @plugin.latest_migration
  end

  def test_migrate_with_recurrences_present
    migrate 1
    # Fixed schedule, every 1 week
    ir = IssueRecurrence.new(issue_id: @issue1.id, anchor_mode: 0, mode: 100, multiplier: 1)
    assert_difference 'IssueRecurrence.count', 1 do
      ir.save!
    end
    assert_no_difference 'IssueRecurrence.count' do
      migrate @plugin.latest_migration
    end
  end

  def test_migration_003
    migrate 2

    # Fixed schedule, monthly, day to last day of month based on start date
    ir1 = IssueRecurrence
      .new(issue_id: @issue1.id, anchor_mode: 0, mode: 210, multiplier: 1)

    # Flexible schedule, weekly, only due date present
    @issue2.update!(due_date: Date.current)
    assert_nil @issue2.start_date
    ir2 = IssueRecurrence
      .new(issue_id: @issue2.id, anchor_mode: 2, mode: 100, multiplier: 1)

    assert_difference 'IssueRecurrence.count', 2 do
      [ir1, ir2].map(&:save!)
    end

    assert_no_difference 'IssueRecurrence.count' do
      migrate 3
    end
    [ir1, ir2].map(&:reload)

    assert_equal 212, ir1.mode
    assert_includes [1, true], ir1.anchor_to_start
    assert_equal 100, ir2.mode
    assert_includes [0, false], ir2.anchor_to_start

    assert_no_difference 'IssueRecurrence.count' do
      migrate 2
    end
    [ir1, ir2].map(&:reload)

    assert_equal 210, ir1.mode
    assert_not ir1.has_attribute?(:anchor_to_start)
    assert_equal 100, ir2.mode
    assert_not ir2.has_attribute?(:anchor_to_start)
  end

  # Existing schedules create their next recurrence on the day itself
  def test_migration_009
    migrate 8
    IssueRecurrence.reset_column_information
    ir = IssueRecurrence.create!(issue_id: @issue1.id, anchor_mode: 0, mode: 100, multiplier: 1)
    assert_not ir.has_attribute?(:lead_days)

    migrate 9
    IssueRecurrence.reset_column_information
    assert_equal 0, IssueRecurrence.find(ir.id).lead_days

    migrate 8
    IssueRecurrence.reset_column_information
    assert_not IssueRecurrence.find(ir.id).has_attribute?(:lead_days)
  end
end
