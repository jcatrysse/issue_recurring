# frozen_string_literal: true

require_relative '../test_helper'

# The screen tests enter random recurrences into the form, that refuses these limits
class RandomRecurrenceTest < ActiveSupport::TestCase
  include IssueRecurringTestCase

  self.fixture_paths = [File.expand_path('../fixtures', __dir__)]
  self.fixture_table_names = []
  fixtures :issues, :issue_statuses, :trackers, :projects, :users, :enumerations

  def test_random_recurrence_is_within_what_the_form_accepts
    issue = issues(:issue_01)
    recurrences = Array.new(1000) { random_recurrence(issue, anchor_date: random_date) }

    assert_operator recurrences.pluck(:count_limit).compact.min, :>=, 1
    limited = recurrences.select { |recurrence| recurrence[:date_limit] }
    assert_not_empty limited
    limited.each do |recurrence|
      earliest = [recurrence[:anchor_date], Date.current].compact.max + 1.day
      assert_operator recurrence[:date_limit], :>=, earliest
    end
  end
end
