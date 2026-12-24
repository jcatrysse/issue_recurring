# frozen_string_literal: true

class AddLeadDaysToIssueRecurrences < ActiveRecord::Migration[7.0]
  def change
    add_column :issue_recurrences, :lead_days, :integer, null: false, default: 0
  end
end
