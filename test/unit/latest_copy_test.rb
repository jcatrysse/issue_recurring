# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../recurrence_series_helper'

# The last recurrence of a schedule after the one it had is deleted
class LatestCopyTest < ActiveSupport::TestCase
  include RecurrenceSeriesHelper

  self.fixture_paths = [File.expand_path('../fixtures', __dir__)]
  self.fixture_table_names = []
  fixtures :issues, :issue_statuses,
    :users, :email_addresses, :trackers, :projects,
    :roles, :members, :member_roles, :enabled_modules, :workflow_transitions,
    :custom_fields, :enumerations

  def setup
    User.current = users(:alice)
  end

  def teardown
    User.current = nil
  end

  def template(**attributes)
    issues(:issue_01).tap do |issue|
      issue.update!(start_date: Date.current - 30, due_date: Date.current - 30, **attributes)
    end
  end

  def test_not_a_subtask_copied_along
    build_series
    assert_operator @subtask_copy1.id, :>, @copy1.id
    assert_equal @template, @subtask_copy1.recurrence_of

    @copy2.reload.destroy
    assert_equal @copy1, @recurrence.reload.last_issue

    @copy1.reload.destroy
    assert_nil @recurrence.reload.last_issue
  end

  def test_recurrences_of_a_subtask_are_below_the_same_parent
    parent = issues(:issue_02)
    recurrence = schedule(template(parent_issue_id: parent.id))
    copies = renew(recurrence, 2)
    assert_equal [parent, parent], copies.map(&:parent)

    copies.last.destroy
    assert_equal copies.first, recurrence.reload.last_issue
  end

  def test_not_the_last_recurrence_of_another_schedule
    issue = template
    first = schedule(issue)
    second = schedule(issue)
    copy1, = renew(first)
    copy2, = renew(first)
    other, = renew(second)

    copy2.destroy
    assert_equal [copy1, other], [first, second].map { |recurrence| recurrence.reload.last_issue }

    copy1.reload.destroy
    assert_equal [nil, other], [first, second].map { |recurrence| recurrence.reload.last_issue }
  end

  def test_not_the_issue_itself_when_it_has_been_reopened
    issue = template
    recurrence = schedule(issue)
    copy, = renew(recurrence)
    reopening = schedule(issue, creation_mode: :reopen, anchor_mode: :last_issue_flexible)
    renew(reopening)
    assert_equal issue, reopening.reload.last_issue
    reopening.destroy

    copy.reload.destroy
    assert_nil recurrence.reload.last_issue
  end

  def test_deletes_an_issue_that_has_been_reopened
    recurrence = schedule(template, creation_mode: :reopen, anchor_mode: :last_issue_flexible)
    renew(recurrence)
    assert_equal recurrence.issue, recurrence.issue.reload.recurrence_of

    assert_difference('IssueRecurrence.count' => -1, 'Issue.count' => -1) { recurrence.issue.destroy }
  end

  # Without an order PostgreSQL returns a schedule that was changed after the others
  def test_schedules_of_an_issue_keep_their_order
    issue = template
    schedules = [30, 20, 10].map { |id| schedule(issue, id: id) }

    assert_equal schedules.reverse, issue.recurrences.reload.to_a
  end
end
