# frozen_string_literal: true

require_relative '../test_helper'

# A limit can be changed to one the schedule has already passed. That schedule is
# finished; it may not stop the pages or the renewal of other issues.
class RenewPastLimitTest < ActiveSupport::TestCase
  self.fixture_paths = [File.expand_path('../fixtures', __dir__)]
  self.fixture_table_names = []
  fixtures :issues, :issue_statuses,
    :users, :email_addresses, :trackers, :projects,
    :roles, :members, :member_roles, :enabled_modules, :workflow_transitions,
    :custom_fields, :enumerations

  CLOSE_BASED = %w[last_issue_flexible last_issue_flexible_on_delay
                   last_issue_fixed_after_close date_fixed_after_close]

  def setup
    User.current = users(:alice)
    Setting.plugin_issue_recurring = Setting.plugin_issue_recurring.merge(ahead_multiplier: 0, ahead_mode: :days)
  end

  def teardown
    User.current = nil
  end

  # Recurred 5 times already, the last time 5 weeks after the start; the next is today
  def recurred(issue, anchor_mode: 'first_issue_fixed', **limit)
    issue.update_columns(start_date: Date.current - 42, due_date: Date.current - 40)
    recurrence = IssueRecurrence.new(issue: issue, mode: :weekly, anchor_mode: anchor_mode, anchor_to_start: true)
    recurrence.anchor_date = Date.current - 42 if anchor_mode == 'date_fixed_after_close'
    recurrence.save!
    recurrence.update_columns(count: 5)
    unless anchor_mode == 'first_issue_fixed'
      issues(:issue_03).update_columns(start_date: Date.current - 5, due_date: Date.current - 3)
      recurrence.update_columns(last_issue_id: issues(:issue_03).id)
    end
    recurrence.update!(limit)
    recurrence
  end

  def dates(issue, predict)
    IssueRecurrence.issue_dates(Issue.find(issue.id), predict).values.flatten
  end

  def silently(&)
    capture_io(&).first
  end

  [:date_limit, :count_limit].each do |limit|
    IssueRecurrence.anchor_modes.each_key do |anchor_mode|
      define_method "test_no_dates_past_#{limit}_for_#{anchor_mode}" do
        issue = issues(:issue_01)
        recurrence = recurred(issue, anchor_mode: anchor_mode)
        if CLOSE_BASED.include?(anchor_mode)
          issues(:issue_03).update_columns(status_id: issue_statuses(:closed).id, closed_on: Time.current)
        end
        assert_not_empty dates(issue, false) + dates(issue, true)

        recurrence.update!(limit => limit == :date_limit ? Date.current - 20 : 2)
        assert_empty dates(issue, false)
        assert_empty dates(issue, true)
      end
    end
  end

  def test_dates_up_to_the_limit_stay
    issue = issues(:issue_01)
    recurrence = recurred(issue, count_limit: 6)
    assert_equal [Date.current], dates(issue, false).pluck(:start)
    recurrence.update!(count_limit: nil, date_limit: Date.current)
    assert_equal [Date.current], dates(issue, false).pluck(:start)
    recurrence.update!(date_limit: Date.current - 1)
    assert_empty dates(issue, false)
  end

  def test_other_issues_are_renewed_when_a_schedule_is_past_its_limit
    recurred(issues(:issue_01), count_limit: 2)
    other = recurred(issues(:issue_02))
    assert_difference('Issue.count', 1) { silently { IssueRecurrence.renew_all } }
    assert_equal 6, other.reload.count
  end

  def test_an_issue_that_fails_does_not_stop_the_others
    broken = recurred(issues(:issue_01))
    others = [issues(:issue_02), issues(:issue_03)].map { |issue| recurred(issue) }
    issues(:issue_01).update_columns(subject: '')
    output = nil
    assert_difference('Issue.count', 2) do
      output = silently do
        assert_raises(ActiveRecord::RecordInvalid) { IssueRecurrence.renew_all(true) }
      end
    end
    assert_equal [5, 6, 6], [broken, *others].map { |recurrence| recurrence.reload.count }
    assert_match(/issue ##{issues(:issue_01).id} .*Subject cannot be blank/, output)
    assert_equal users(:alice), User.current
  end
end
