# frozen_string_literal: true

require_relative '../test_helper'

# When a recurrence is created: 'lead_days' before its date, never earlier.
class LeadDaysTest < ActiveSupport::TestCase
  self.fixture_paths = [File.expand_path('../fixtures', __dir__)]
  self.fixture_table_names = []
  fixtures :issues, :issue_statuses,
    :users, :email_addresses, :trackers, :projects,
    :roles, :members, :member_roles, :enabled_modules, :workflow_transitions,
    :custom_fields, :enumerations

  def setup
    User.current = users(:alice)
    ahead(0, :days)
    @issue = issues(:issue_01)
  end

  def teardown
    User.current = nil
  end

  def ahead(multiplier, mode)
    Setting.plugin_issue_recurring =
      Setting.plugin_issue_recurring.merge(ahead_multiplier: multiplier, ahead_mode: mode)
  end

  def schedule(start_date, due_date = nil, **attributes)
    @issue.update!(start_date: start_date, due_date: due_date)
    IssueRecurrence.create!(issue: @issue, anchor_to_start: start_date.present?,
                            mode: :weekly, **attributes)
  end

  # Start (or due) dates of the issues created on a day
  def created_on(day)
    travel_to(day.to_date + 12.hours)
    last_id = Issue.maximum(:id)
    IssueRecurrence.renew_all(true)
    Issue.where('id > ?', last_id).order(:id).map { |issue| (issue.start_date || issue.due_date).to_s }
  end

  def close(issue, day)
    travel_to(day.to_date + 11.hours)
    issue.reload.update_columns(status_id: issue_statuses(:closed).id, closed_on: Time.current)
  end

  def test_a_fixed_schedule_waits_for_the_day_itself
    %w[first_issue_fixed last_issue_fixed].each do |anchor_mode|
      travel_to(Date.new(2026, 12, 23))
      recurrence = schedule('2026-12-20', '2026-12-22', mode: :yearly, anchor_mode: anchor_mode)
      assert_empty created_on('2026-12-23')
      assert_empty created_on('2027-12-19')
      assert_equal ['2027-12-20'], created_on('2027-12-20')
      assert_empty created_on('2027-12-21')
      assert_empty created_on('2028-12-19')
      assert_equal ['2028-12-20'], created_on('2028-12-20')
      recurrence.reload.destroy
    end
  end

  def test_lead_days_before_the_start_date
    travel_to(Date.new(2026, 12, 23))
    schedule('2026-12-20', '2026-12-31', mode: :yearly, lead_days: 14)
    assert_empty created_on('2027-12-05')
    assert_equal ['2027-12-20'], created_on('2027-12-06')
    assert_empty created_on('2027-12-07')
  end

  def test_lead_days_before_the_due_date_without_a_start_date
    travel_to(Date.new(2026, 12, 23))
    schedule(nil, '2026-12-20', mode: :monthly_day_from_first, lead_days: 5)
    assert_empty created_on('2027-01-14')
    assert_equal ['2027-01-20'], created_on('2027-01-15')
  end

  def test_missed_days_are_made_up_for
    travel_to(Date.new(2026, 12, 1))
    schedule('2026-12-01')
    assert_equal %w[2026-12-08 2026-12-15 2026-12-22], created_on('2026-12-23')
  end

  def test_a_lead_time_longer_than_the_interval_creates_several
    travel_to(Date.new(2026, 12, 1))
    schedule('2026-12-01', mode: :daily, lead_days: 3)
    assert_equal %w[2026-12-02 2026-12-03 2026-12-04], created_on('2026-12-01')
    assert_equal ['2026-12-05'], created_on('2026-12-02')
  end

  # The last issue is closed on 2026-12-23, a day after its due date
  {
    last_issue_flexible: '2027-01-23',
    last_issue_flexible_on_delay: '2027-01-23',
    last_issue_fixed_after_close: '2027-01-20',
    date_fixed_after_close: '2027-01-15'
  }.each do |anchor_mode, date|
    define_method "test_#{anchor_mode}_waits_for_the_day_after_closing" do
      travel_to(Date.new(2026, 12, 1))
      anchor_date = '2026-12-15' if anchor_mode == :date_fixed_after_close
      recurrence = schedule('2026-12-20', '2026-12-22', mode: :monthly_day_from_first,
                                                        anchor_mode: anchor_mode, anchor_date: anchor_date)
      assert_empty created_on('2026-12-23')
      close(@issue, '2026-12-23')
      assert_empty created_on('2026-12-23')
      assert_equal [date.to_date], IssueRecurrence.issue_dates(@issue.reload, true)[recurrence].pluck(:start)
      assert_empty created_on(date.to_date - 1)
      assert_equal [date], created_on(date)
    end
  end

  def test_lead_days_after_closing
    travel_to(Date.new(2026, 12, 1))
    schedule('2026-12-20', anchor_mode: :last_issue_fixed_after_close, lead_days: 4)
    close(@issue, '2026-12-20')
    assert_empty created_on('2026-12-22')
    assert_equal ['2026-12-27'], created_on('2026-12-23')
  end

  def test_an_issue_is_reopened_on_the_day_too
    travel_to(Date.new(2026, 12, 1))
    schedule('2026-12-20', anchor_mode: :last_issue_fixed_after_close, creation_mode: :reopen)
    close(@issue, '2026-12-20')
    created_on('2026-12-26')
    assert_predicate @issue.reload, :closed?
    created_on('2026-12-27')
    assert_not @issue.reload.closed?
    assert_equal Date.new(2026, 12, 27), @issue.start_date
  end

  def test_the_plugin_setting_is_the_least_for_all_schedules
    travel_to(Date.new(2026, 12, 1))
    recurrence = schedule('2026-12-01', mode: :yearly, lead_days: 40)
    dates = { start: Date.new(2027, 12, 1) }
    ahead(1, :months)
    assert_equal Date.new(2027, 10, 22), recurrence.creation_date(dates)
    ahead(2, :months)
    assert_equal Date.new(2027, 10, 1), recurrence.creation_date(dates)
  end

  def test_lead_days_are_a_whole_number_of_days
    recurrence = schedule('2026-12-01')
    [-1, 1.5, IssueRecurrence::MAX_LEAD_DAYS + 1, nil].each do |value|
      recurrence.lead_days = value
      assert_not recurrence.valid?, value.inspect
      assert_not_empty recurrence.errors[:lead_days]
    end
  end

  # As in data from before Redmine kept the day of closing
  def test_a_fixed_schedule_does_not_need_the_day_of_closing
    recurrence = schedule('2026-12-01', nil, mode: :monthly_day_from_first)
    close(recurrence.issue, '2026-12-05')
    recurrence.issue.update_columns(closed_on: nil)

    assert_equal %w[2027-01-01], created_on('2027-01-01')
    assert_equal Date.new(2027, 2, 1), recurrence.reload.upcoming(1).first[:start]
  end

  def test_upcoming_changes_nothing
    travel_to(Date.new(2026, 12, 23))
    recurrence = schedule('2026-12-20', '2026-12-22', mode: :yearly, lead_days: 14, count_limit: 3)
    recurrence.update_columns(count: 1, last_issue_id: issues(:issue_02).id)
    before = recurrence.attributes
    assert_equal [{ start: '2028-12-20', due: '2028-12-22', created: '2028-12-06' },
                  { start: '2029-12-20', due: '2029-12-22', created: '2029-12-06' }],
                 recurrence.upcoming.map { |dates| dates.transform_values(&:to_s) }
    assert_equal before, recurrence.attributes
    assert_not recurrence.changed?
  end

  # Weekly from Tuesday 2026-12-15 to 12-17, seen on 2026-12-23: the start dates and, per
  # number of days ahead, the days of creation. Closed on that day, the next ones on their
  # due date.
  FIXED = {
    :starts => %w[12-23 12-30 01-06 01-13],
    0 => %w[12-23 12-30 01-06 01-13],
    3 => %w[12-23 12-27 01-03 01-10],
    12 => %w[12-23 12-23 12-25 01-01]
  }.freeze
  EXPECTED = {
    'first_issue_fixed' => FIXED,
    'last_issue_fixed' => FIXED,
    'last_issue_flexible' => {
      :starts => %w[12-30 01-08 01-17 01-26],
      0 => %w[12-30 01-08 01-17 01-26],
      3 => %w[12-27 01-05 01-14 01-23],
      12 => %w[12-23 01-01 01-10 01-19]
    },
    'last_issue_flexible_on_delay' => {
      :starts => %w[12-30 01-06 01-13 01-20],
      0 => %w[12-30 01-06 01-13 01-20],
      3 => %w[12-27 01-03 01-10 01-17],
      12 => %w[12-23 01-01 01-08 01-15]
    },
    # The delay counts for each of the two weeks passed over at first
    'last_issue_fixed_after_close' => {
      :starts => %w[12-31 01-07 01-14 01-21],
      0 => %w[12-31 01-07 01-14 01-21],
      3 => %w[12-28 01-04 01-11 01-18],
      12 => %w[12-23 01-02 01-09 01-16]
    },
    'date_fixed_after_close' => {
      :starts => %w[12-25 01-01 01-08 01-15],
      0 => %w[12-25 01-01 01-08 01-15],
      3 => %w[12-23 12-29 01-05 01-12],
      12 => %w[12-23 12-27 01-03 01-10]
    }
  }.freeze

  def expected_dates(anchor_mode, lead_days)
    EXPECTED[anchor_mode].values_at(:starts, lead_days).transpose.map do |dates|
      dates.map { |date| Date.parse("#{date.start_with?('12') ? 2026 : 2027}-#{date}") }
    end
  end

  # What the form promises is what happens, day by day
  IssueRecurrence.anchor_modes.each_key do |anchor_mode|
    [0, 3, 12].each do |lead_days|
      define_method "test_upcoming_comes_true_for_#{anchor_mode}_with_#{lead_days}_lead_days" do
        today = Date.new(2026, 12, 23)
        travel_to(today + 10.hours)
        attributes = { anchor_mode: anchor_mode, lead_days: lead_days }
        attributes[:delay_multiplier] = 1 unless anchor_mode.include?('_flexible')
        attributes[:anchor_date] = '2026-12-10' if anchor_mode == 'date_fixed_after_close'
        recurrence = schedule('2026-12-15', '2026-12-17', **attributes)
        expected = expected_dates(anchor_mode, lead_days)
        assert_equal expected, recurrence.upcoming(4).map { |dates| dates.values_at(:start, :created) }

        close(@issue, today) if recurrence.close_based?
        happened = []
        (today..expected.last.last).each do |day|
          last_issue = recurrence.reload.last_issue
          finished = last_issue && !last_issue.closed? && last_issue.due_date <= day
          close(last_issue, day) if finished && recurrence.close_based?
          happened.concat(created_on(day).map { |start| [start.to_date, day] })
        end
        assert_equal expected, happened.first(4)
      end
    end
  end
end
