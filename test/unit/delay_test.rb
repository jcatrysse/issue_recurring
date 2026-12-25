# frozen_string_literal: true

require_relative '../test_helper'

# A delay moves the whole schedule later: each date is the planned one plus the delay.
class DelayTest < ActiveSupport::TestCase
  self.fixture_paths = [File.expand_path('../fixtures', __dir__)]
  self.fixture_table_names = []
  fixtures :issues, :issue_statuses,
    :users, :email_addresses, :trackers, :projects,
    :roles, :members, :member_roles, :enabled_modules, :workflow_transitions,
    :custom_fields, :enumerations

  LAST_ISSUE = %w[last_issue_fixed last_issue_fixed_after_close].freeze

  def setup
    User.current = users(:alice)
    Setting.plugin_issue_recurring = Setting.plugin_issue_recurring.merge(ahead_multiplier: 0, ahead_mode: :days)
    travel_to(Date.new(2027, 1, 20) + 10.hours)
    @issue = issues(:issue_01)
  end

  def teardown
    User.current = nil
  end

  def schedule(start_date, due_date = nil, **attributes)
    @issue.update!(start_date: start_date, due_date: due_date)
    IssueRecurrence.create!(issue: @issue, anchor_to_start: true, **attributes)
  end

  def upcoming(recurrence, limit = 5)
    recurrence.reload.upcoming(limit).pluck(:start).map(&:to_s)
  end

  # Renew on the day of each next recurrence, closing the last one on the day before if
  # the schedule waits for that. Return start dates of the issues created or reopened.
  def happened(recurrence, times)
    Array.new(times) do
      last_issue = recurrence.reload.last_issue || recurrence.issue
      day = recurrence.upcoming(1).first[:start]
      travel_to(day - 1 + 10.hours)
      if recurrence.close_based?
        last_issue.update_columns(status_id: issue_statuses(:closed).id, closed_on: Time.current)
      end
      travel_to(day + 10.hours)
      IssueRecurrence.renew_all(true)
      recurrence.reload.last_issue.start_date.to_s
    end
  end

  # Third Thursday of the month and two days: not the third Saturday (15 May)
  THIRD_THURSDAY = %w[2027-02-20 2027-03-20 2027-04-17 2027-05-22 2027-06-19].freeze

  ['first_issue_fixed', *LAST_ISSUE].each do |anchor_mode|
    define_method "test_day_of_week_is_the_planned_one_for_#{anchor_mode}" do
      recurrence = schedule('2027-01-21', '2027-01-22', mode: :monthly_dow_from_first,
                            anchor_mode: anchor_mode, delay_multiplier: 2)
      assert_equal THIRD_THURSDAY, upcoming(recurrence)
      assert_equal THIRD_THURSDAY, happened(recurrence, 5)
      assert_equal recurrence.last_issue.start_date + 1, recurrence.last_issue.due_date
    end
  end

  def test_day_of_week_is_the_planned_one_for_a_reopened_issue
    recurrence = schedule('2027-01-21', mode: :monthly_dow_from_first, creation_mode: :reopen,
                          anchor_mode: :last_issue_fixed_after_close, delay_multiplier: 2)
    assert_equal THIRD_THURSDAY, happened(recurrence, 5)
    assert_equal @issue, recurrence.last_issue
  end

  # 31 January, 28 February, 31 March and so on, a month later each
  def test_last_day_of_the_month_delayed_by_a_month
    dates = %w[2027-03-28 2027-04-30 2027-05-30 2027-06-30 2027-07-30]
    LAST_ISSUE.each do |anchor_mode|
      travel_to(Date.new(2027, 1, 20) + 10.hours)
      recurrence = schedule('2027-01-31', mode: :monthly_day_to_last, anchor_mode: anchor_mode,
                            delay_multiplier: 1, delay_mode: :months)
      assert_equal dates, upcoming(recurrence)
      assert_equal dates, happened(recurrence, 5)
      recurrence.destroy
    end
  end

  # From 31 December, a month later each: planned for 31 January, 28 February and 31 March
  def test_due_date_changed_by_hand_does_not_move_the_start_dates
    ['2027-03-02', '2027-03-10', nil].each do |due_date|
      travel_to(Date.new(2027, 1, 20) + 10.hours)
      recurrence = schedule('2026-12-31', '2027-01-02', mode: :monthly_day_to_last,
                            anchor_mode: :last_issue_fixed, delay_multiplier: 1, delay_mode: :months)
      assert_equal %w[2027-02-28], happened(recurrence, 1)
      recurrence.last_issue.update_columns(due_date: due_date)
      assert_equal %w[2027-03-28 2027-04-30 2027-05-30], upcoming(recurrence, 3)
      recurrence.destroy
    end
  end

  # Moved by hand from 20 to 23 February: planned for Sunday 21, the third one
  def test_a_recurrence_moved_by_hand_moves_the_ones_after_it
    recurrence = schedule('2027-01-21', mode: :monthly_dow_from_first,
                          anchor_mode: :last_issue_fixed, delay_multiplier: 2)
    happened(recurrence, 1)
    recurrence.last_issue.update_columns(start_date: '2027-02-23')
    assert_equal %w[2027-03-23 2027-04-20 2027-05-18], upcoming(recurrence, 3)
  end

  # 29, 30 and 31 January plus a month are all 28 February: one recurrence a day all the same
  def test_daily_schedule_goes_on_day_by_day_after_a_delay_of_a_month
    dates = %w[2027-02-27 2027-02-28 2027-03-01 2027-03-02]
    recurrence = schedule('2027-01-26', mode: :daily, anchor_mode: :last_issue_fixed,
                          delay_multiplier: 1, delay_mode: :months)
    assert_equal dates, upcoming(recurrence, 4)
    travel_to(Date.new(2027, 3, 2) + 10.hours)
    assert_difference('Issue.count', 4) { IssueRecurrence.renew_all(true) }
    assert_equal dates, Issue.last(4).map { |issue| issue.start_date.to_s }
  end

  def test_the_schedule_starts_again_when_its_only_recurrence_is_deleted
    recurrence = schedule('2027-01-21', mode: :monthly_dow_from_first,
                          anchor_mode: :last_issue_fixed, delay_multiplier: 2)
    happened(recurrence, 1)
    recurrence.last_issue.destroy
    assert_nil recurrence.reload.last_issue
    assert_equal THIRD_THURSDAY.first(2), upcoming(recurrence, 2)
  end

  # Weekly from 15 December, two days later each time: 17, 24 and 31 December, 7, 14, 21 January
  def test_periods_passed_over_do_not_add_up_the_delay
    recurrence = schedule('2026-12-15', mode: :weekly, delay_multiplier: 2,
                          anchor_mode: :last_issue_fixed_after_close)
    @issue.update_columns(status_id: issue_statuses(:closed).id, closed_on: Time.current)
    assert_equal %w[2027-01-21 2027-01-28 2027-02-04], upcoming(recurrence, 3)

    recurrence.update!(date_limit: '2027-01-21')
    assert_equal %w[2027-01-21], upcoming(recurrence)
    recurrence.update!(date_limit: '2027-01-22', delay_multiplier: 5)
    assert_empty upcoming(recurrence)
  end

  def test_date_limit_counts_for_the_delayed_date
    recurrence = schedule('2027-01-21', mode: :monthly_dow_from_first, delay_multiplier: 2,
                          anchor_mode: :last_issue_fixed, date_limit: '2027-05-22')
    assert_equal THIRD_THURSDAY.first(4), upcoming(recurrence)
    recurrence.update!(date_limit: '2027-05-21')
    assert_equal THIRD_THURSDAY.first(3), upcoming(recurrence)
  end

  def test_description_names_the_planned_day_after_a_recurrence
    recurrence = schedule('2027-01-21', mode: :monthly_dow_from_first,
                          anchor_mode: :last_issue_fixed, delay_multiplier: 2)
    assert_includes recurrence.to_s, '3rd Thursday'
    happened(recurrence, 1)
    assert_includes recurrence.to_s, '3rd Thursday'
  end
end
