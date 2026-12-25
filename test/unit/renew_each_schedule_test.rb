# frozen_string_literal: true

require_relative '../test_helper'

# Each schedule of an issue is renewed on its own: one that cannot be renewed leaves the
# others alone, whichever of them the database returns first.
class RenewEachScheduleTest < ActiveSupport::TestCase
  self.fixture_paths = [File.expand_path('../fixtures', __dir__)]
  self.fixture_table_names = []
  fixtures :issues, :issue_statuses,
    :users, :email_addresses, :trackers, :projects,
    :roles, :members, :member_roles, :enabled_modules, :workflow_transitions,
    :custom_fields, :enumerations

  def setup
    User.current = users(:alice)
    Setting.plugin_issue_recurring = Setting.plugin_issue_recurring.merge(ahead_multiplier: 0, ahead_mode: :days)
    travel_to(Date.new(2027, 1, 12) + 10.hours)
    @issue = issues(:issue_01)
    @issue.update_columns(start_date: '2027-01-05', due_date: '2027-01-07')
  end

  def teardown
    User.current = nil
  end

  def schedule(**attributes)
    IssueRecurrence.create!(issue: @issue, mode: :weekly, anchor_to_start: true, **attributes)
  end

  # PostgreSQL returns the row updated last at the end; MySQL keeps the order of the ids
  def move_to_end(recurrence)
    IssueRecurrence.where(id: recurrence.id).update_all(count: 0)
  end

  def renew
    failure = nil
    output, = capture_io do
      IssueRecurrence.renew_all
    rescue StandardError => e
      failure = e
    end
    [failure, output]
  end

  [true, false].each do |valid_first|
    define_method "test_schedule_that_became_invalid_does_not_stop_the_others_#{valid_first ? 'after' : 'before'}_it" do
      valid, invalid = if valid_first
                         [schedule, schedule(anchor_to_start: false)]
                       else
                         [schedule(anchor_to_start: false), schedule].reverse
                       end
      move_to_end(valid_first ? invalid : valid)
      # The second schedule follows the due date, that is removed afterwards
      @issue.update_columns(due_date: nil)
      assert_not IssueRecurrence.find(invalid.id).valid?(:renew)

      failure = nil
      assert_difference('Issue.count', 1) { failure, = renew }
      assert_nil failure
      assert_equal 1, valid.reload.count
      assert_equal Date.new(2027, 1, 12), valid.last_issue.start_date
      assert_equal 0, invalid.reload.count
      assert_match(/due date/i, @issue.reload.journals.last.notes)
    end

    define_method "test_schedule_that_fails_does_not_stop_the_others_#{valid_first ? 'after' : 'before'}_it" do
      Setting.plugin_issue_recurring = Setting.plugin_issue_recurring.merge(author_login: 'nobody')
      schedules = [schedule, schedule]
      move_to_end(schedules.last)
      valid, failing = valid_first ? schedules : schedules.reverse
      # Two limits are refused when the schedule is saved, after its issue has been created
      failing.update_columns(date_limit: '2027-12-31', count_limit: 5)

      failure = output = nil
      assert_difference('Issue.count', 1) { failure, output = renew }
      assert_kind_of ActiveRecord::RecordInvalid, failure
      assert_equal 1, output.scan("issue ##{@issue.id} not renewed").size
      assert_equal 1, valid.reload.count
      assert_equal Date.new(2027, 1, 12), valid.last_issue.start_date
      assert_equal 0, failing.reload.count
      # Only the issue that has been created is noted on the first one
      notes = @issue.reload.journals.last.notes
      assert_equal ["##{valid.last_issue_id}"], notes.scan(/#\d+/)
      assert_equal users(:alice), User.current
    end
  end

  # Issues closed outside Redmine can lack the day of closing
  def test_schedule_without_calculable_dates_does_not_stop_the_others
    schedule(anchor_mode: :last_issue_flexible)
    fixed = schedule
    @issue.update_columns(status_id: issue_statuses(:closed).id, closed_on: nil)

    failure = nil
    assert_difference('Issue.count', 1) { failure, = renew }
    assert_kind_of NoMethodError, failure
    assert_equal 1, fixed.reload.count
  end

  def test_number_above_the_maximum_saved_before_does_not_stop_the_schedule
    recurrence = schedule(mode: :daily)
    @issue.update_columns(start_date: Date.current - 10_000, due_date: nil)
    recurrence.update_columns(multiplier: 10_000)
    assert_not recurrence.reload.valid?

    failure = nil
    assert_difference('Issue.count', 1) { failure, = renew }
    assert_nil failure
    assert_equal Date.current, recurrence.reload.last_issue.start_date
  end
end
