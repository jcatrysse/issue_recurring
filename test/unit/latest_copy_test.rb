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
    # Combined before that was refused
    reopening = schedule(issue, anchor_mode: :last_issue_flexible)
    reopening.update_columns(creation_mode: :reopen)
    renew(reopening)
    assert_equal issue, reopening.reload.last_issue
    reopening.destroy

    copy.reload.destroy
    assert_nil recurrence.reload.last_issue
  end

  def test_own_previous_one_between_those_of_another_schedule
    first, second, a1, b1, _b2, a2 = interleaved
    assert_equal [first.id, second.id], [a1, b1].map(&:recurrence_schedule_id)

    a2.destroy
    assert_equal a1, first.reload.last_issue
    a1.reload.destroy
    assert_nil first.reload.last_issue
    assert_equal 2, second.reload.copies.count
  end

  def test_not_one_of_a_deleted_schedule
    first, second, _a1, b1, b2, _a2 = interleaved
    first.destroy
    assert_equal [nil], template.recurrence_copies.where.not(id: [b1, b2]).distinct.pluck(:recurrence_schedule_id)

    [b2, b1].each { |copy| copy.reload.destroy }
    assert_nil second.reload.last_issue
  end

  # Not known for recurrences made before their schedule was stored
  def test_unknown_ones_only_after_the_known_ones
    first, second, a1, b1, _b2, a2 = interleaved
    [a1, b1].each { |copy| unknown_schedule(copy, second) }
    _b3, b4 = renew(second.reload, 2)
    a3, = renew(first.reload)

    a3.destroy
    assert_equal a2, first.reload.last_issue
    a2.reload.destroy
    assert_equal b1, first.reload.last_issue
    assert_equal b4, second.reload.last_issue
  end

  def test_unknown_ones_are_not_those_of_a_deleted_schedule
    first, second, a1, b1, b2, _a2 = interleaved
    [a1, b1].each { |copy| unknown_schedule(copy, second) }
    first.destroy

    b2.reload.destroy
    assert_equal b1, second.reload.last_issue
  end

  def test_unknown_ones_are_not_those_of_a_later_schedule
    _first, second, a1, b1, = interleaved
    [a1, b1].each { |copy| unknown_schedule(copy, second) }
    third = schedule(template)
    c1, = renew(third)

    c1.destroy
    assert_nil third.reload.last_issue
  end

  def test_schedule_is_stored_for_recurrences_only
    build_series
    assert_equal [@recurrence.id] * 2, [@copy1, @copy2].map(&:recurrence_schedule_id)
    assert_equal [nil] * 4, [@template, @subtask_copy1, @subtask_copy2, @manual].map(&:recurrence_schedule_id)
    unknown_schedule(@copy1, @recurrence)
    assert_equal [nil, nil],
      Issue.new.copy_from(@copy1).values_at(:recurrence_schedule_id, :recurrence_schedule_up_to)
    assert_equal [nil, nil],
      Issue.new.copy_from(@copy2).values_at(:recurrence_schedule_id, :recurrence_schedule_up_to)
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

  # The copy of one issue, itself reopened by a schedule of its own
  def test_a_reopened_recurrence_stays_one_of_its_schedule
    recurrence = schedule(template)
    copy1, copy2 = renew(recurrence, 2)
    renew(schedule(copy2.reload, creation_mode: :reopen, anchor_mode: :last_issue_flexible))
    assert_equal recurrence.id, copy2.reload.recurrence_schedule_id

    copy2.destroy
    assert_equal copy1, recurrence.reload.last_issue
  end

  private

  # As the migration leaves a recurrence of an issue with several schedules
  def unknown_schedule(copy, last_schedule)
    copy.update_columns(recurrence_schedule_id: nil, recurrence_schedule_up_to: last_schedule.id)
  end

  # Two schedules that made recurrences in the order A1, B1, B2, A2
  def interleaved
    issue = template
    first = schedule(issue)
    second = schedule(issue)
    [first, second, *[first, second, second, first].flat_map { |recurrence| renew(recurrence) }]
  end
end
