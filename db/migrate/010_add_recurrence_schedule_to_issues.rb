# frozen_string_literal: true

# Which schedule made a recurrence. Until now that was not stored: recurrences
# only refer to the recurring issue, that can have several schedules.
class AddRecurrenceScheduleToIssues < ActiveRecord::Migration[7.0]
  class Issue < ApplicationRecord
  end

  class IssueRecurrence < ApplicationRecord
  end

  def up
    add_reference :issues, :recurrence_schedule, type: :integer, index: true
    add_column :issues, :recurrence_schedule_up_to, :integer
    Issue.reset_column_information

    IssueRecurrence.order(:id).group_by(&:issue_id).each do |issue_id, schedules|
      assign_copies(issue_id, schedules)
    end
  end

  def down
    remove_column :issues, :recurrence_schedule_up_to
    remove_reference :issues, :recurrence_schedule, index: true
  end

  private

  # All recurrences are from the only schedule of an issue. With several schedules
  # just the last recurrence of each is known, the others are from one of the
  # schedules up to the last id there is now, not from a later one.
  def assign_copies(issue_id, schedules)
    parents = Issue.where(recurrence_of_id: issue_id).where.not(id: issue_id)
      .pluck(:id, :parent_id).to_h
    # Without the subtasks copied along
    copies = parents.reject { |_, parent_id| parents.key?(parent_id) }.keys
    return assign(copies, schedules.first) if schedules.one?

    schedules.each { |schedule| assign(copies & [schedule.last_issue_id], schedule) }
    Issue.where(id: copies - schedules.map(&:last_issue_id))
      .update_all(recurrence_schedule_up_to: schedules.last.id)
  end

  def assign(ids, schedule)
    Issue.where(id: ids).update_all(recurrence_schedule_id: schedule.id)
  end
end
