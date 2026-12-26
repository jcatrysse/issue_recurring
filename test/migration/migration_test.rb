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

  def test_migration_010
    migrate 9
    [::Issue, IssueRecurrence].each(&:reset_column_information)
    single, several = [@issue1, @issue2].map(&:id)
    own = Array.new(2) { add_copy(single) }
    subtask = add_copy(single, parent_id: own.last)
    only = add_schedule(single, last_issue_id: own.last, count: 2)
    unknown, a_last, b_last = Array.new(3) { add_copy(several) }
    several_subtask = add_copy(several, parent_id: b_last)
    a = add_schedule(several, last_issue_id: a_last, count: 2)
    b = add_schedule(several, last_issue_id: b_last, count: 1)
    reopen = add_schedule(several, last_issue_id: several, count: 4, creation_mode: 2)

    migrate 10
    [::Issue, IssueRecurrence].each(&:reset_column_information)
    assert_equal [only, only, nil, nil, a, b, nil, nil, nil],
      schedules_of(*own, subtask, unknown, a_last, b_last, several_subtask, single, several)
    assert_equal({unknown => reopen},
      ::Issue.where.not(recurrence_schedule_up_to: nil).pluck(:id, :recurrence_schedule_up_to).to_h)
    assert connection.index_exists?(:issues, :recurrence_schedule_id)

    migrate 9
    [::Issue, IssueRecurrence].each(&:reset_column_information)
    assert_not connection.column_exists?(:issues, :recurrence_schedule_id)
    assert_not connection.column_exists?(:issues, :recurrence_schedule_up_to)
    assert_equal 3, ::Issue.where(id: [unknown, a_last, b_last], recurrence_of_id: several).count
  ensure
    ::Issue.where(recurrence_of_id: [single, several]).delete_all
  end

  private

  def connection
    ActiveRecord::Base.connection
  end

  def add_schedule(issue_id, **attributes)
    IssueRecurrence.create!(issue_id: issue_id, anchor_mode: 0, mode: 100, multiplier: 1,
                            creation_mode: 0, **attributes).id
  end

  def add_copy(issue_id, **attributes)
    row = @issue1.attributes.except('id', 'root_id', 'recurrence_schedule_id', 'recurrence_schedule_up_to')
      .merge('recurrence_of_id' => issue_id, 'subject' => 'Copy')
    ::Issue.insert_all!([row.merge(attributes.stringify_keys)])
    ::Issue.maximum(:id)
  end

  def schedules_of(*ids)
    ::Issue.where(id: ids).pluck(:id, :recurrence_schedule_id).to_h.values_at(*ids)
  end
end
