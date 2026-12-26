require_relative '../test_helper'
require_relative '../recurrence_series_helper'

class IssueRecurrenceSeriesTest < ActiveSupport::TestCase
  self.fixture_paths = [File.expand_path('../../fixtures/', __FILE__)]
  self.fixture_table_names = []
  fixtures :issues, :issue_statuses,
    :users, :email_addresses, :trackers, :projects,
    :roles, :members, :member_roles, :enabled_modules, :workflow_transitions,
    :custom_fields, :enumerations

  include RecurrenceSeriesHelper

  def setup
    User.current = users(:alice)
    build_series
  end

  def teardown
    User.current = nil
  end

  def template_ids(*issues)
    Issue.where(id: issues.map(&:id))
      .pluck(:id, Arel.sql(IssueRecurrenceSeries.template_sql)).to_h
  end

  def test_recurrences_made_by_renewal_point_to_the_template
    [@copy1, @copy2, @subtask_copy1, @subtask_copy2].each do |issue|
      assert_equal @template, issue.recurrence_of, "##{issue.id}"
    end
    assert_equal @copy1, @subtask_copy1.parent
    assert_nil @subtask.recurrence_of
    assert_nil @manual.recurrence_of
  end

  def test_template_sql_assigns_every_issue_to_its_series
    members = [@template, @subtask, @copy1, @subtask_copy1, @manual, @copy2, @subtask_copy2]
    ids = template_ids(*members, @other)
    members.each { |issue| assert_equal @template.id, ids[issue.id], "##{issue.id}" }
    assert_nil ids[@other.id]
  end

  def test_grouping_sql_agrees_with_template_sql_and_has_no_subquery
    assert_no_match(/SELECT/i, IssueRecurrenceSeries.grouping_sql)
    ids = Issue.joins(IssueRecurrenceSeries.grouping_joins).order(:id)
      .pluck(:id, Arel.sql(IssueRecurrenceSeries.grouping_sql)).to_h
    expected = Issue.order(:id).pluck(:id, Arel.sql(IssueRecurrenceSeries.template_sql)).to_h
    assert_equal expected, ids
    assert_equal @template.id, ids[@subtask_copy2.id]
  end

  def test_time_report_has_one_row_per_series_and_period
    date = Date.new(2026, 3, 2)
    log_time(@template, 1.25, spent_on: date)
    log_time(@copy1, 2, spent_on: date + 1)
    log_time(@manual, 4, spent_on: date + 8)
    log_time(@copy2, 8, spent_on: date >> 1)
    log_time(@other, 16, spent_on: date)
    log_time(@other, 32, spent_on: date + 1)
    report = lambda do |criteria, columns|
      Redmine::Helpers::TimeReport.new(@template.project, criteria, columns,
                                       TimeEntryQuery.new(name: '_').base_scope)
    end
    rows = ->(r, *names) { r.hours.map { |row| row.values_at(*names, 'hours') }.sort_by(&:to_s) }

    r = report.call(%w[recurrence_of], 'month')
    assert_equal [[@template.id, '2026-3', 7.25], [@template.id, '2026-4', 8.0],
                  [nil, '2026-3', 48.0]].sort_by(&:to_s), rows.call(r, 'recurrence_of', 'month')
    assert_equal %w[2026-3 2026-4], r.periods
    assert_equal 63.25, r.total_hours

    r = report.call(%w[recurrence_of issue], 'week')
    assert_equal [[@template.id, @template.id, '2026-10', 1.25],
                  [@template.id, @copy1.id, '2026-10', 2.0], [@template.id, @manual.id, '2026-11', 4.0],
                  [@template.id, @copy2.id, '2026-14', 8.0], [nil, @other.id, '2026-10', 48.0]]
      .sort_by(&:to_s), rows.call(r, 'recurrence_of', 'issue', 'week')
  end

  def test_template_without_schedules_keeps_its_series
    @recurrence.destroy!
    ids = template_ids(@template, @copy2, @manual)
    assert_equal [@template.id] * 3, ids.values_at(@template.id, @copy2.id, @manual.id)
  end

  def test_reopened_template_belongs_to_its_own_series
    issue = issues(:issue_03)
    issue.update!(start_date: Date.current - 5, due_date: Date.current - 5)
    recurrence = schedule(issue, creation_mode: :reopen, anchor_mode: :last_issue_flexible)
    renew(recurrence)
    assert_equal issue.id, issue.reload.recurrence_of_id
    assert_equal({issue.id => issue.id}, template_ids(issue))

    series = IssueRecurrenceSeries.for_templates([issue])[issue.id]
    assert_equal 1, series.issues_count
  end

  def test_series_below_a_recurrence_is_its_own
    inner = add_subtask(@copy1)
    inner_copy, = renew(schedule(inner))
    assert_equal @copy1, inner_copy.parent

    ids = template_ids(inner, inner_copy)
    assert_equal [inner.id, inner.id], ids.values_at(inner.id, inner_copy.id)
    ids_by_template = IssueRecurrenceSeries.issue_ids_by_template([@template.id, inner.id])
    assert_equal [inner.id, inner_copy.id].sort, ids_by_template[inner.id].sort
    assert_not_includes ids_by_template[@template.id], inner.id
    assert_not_includes ids_by_template[@template.id], inner_copy.id
  end

  def test_issue_ids_by_template
    expected = [@template, @subtask, @copy1, @subtask_copy1, @manual, @copy2, @subtask_copy2]
    ids = IssueRecurrenceSeries.issue_ids_by_template([@template.id, @other.id])
    assert_equal [@template.id], ids.keys
    assert_equal expected.map(&:id).sort, ids[@template.id].sort
  end

  def test_for_templates_totals
    log_series_time
    series = IssueRecurrenceSeries.for_templates([@template])[@template.id]
    assert_equal 21.0, series.spent_hours
    assert_equal 9.0, series.estimated_hours
    assert_equal 3, series.issues_count
    assert series.single_project?
  end

  def test_for_issue_from_any_issue_of_the_series
    [@template, @copy2, @manual].each do |issue|
      assert_equal @template, IssueRecurrenceSeries.for_issue(issue).template
    end
    assert_nil IssueRecurrenceSeries.for_issue(@other)
  end

  def test_spent_hours_of_time_entries_the_user_can_see
    roles(:developer).update!(time_entries_visibility: 'own')
    log_time(@copy1, 1, user: users(:alice))
    log_time(@copy2, 2, user: users(:bob))

    # Fresh users: the fixture instances keep the roles they loaded before the update
    User.current = User.find(users(:alice).id)
    assert_equal 1.0, IssueRecurrenceSeries.for_issue(@copy1).spent_hours
    User.current = User.find(users(:bob).id)
    assert_equal 2.0, IssueRecurrenceSeries.for_issue(@copy1).spent_hours
  end

  def test_query_column_values_follow_template_sql
    inner = add_subtask(@copy1)
    inner_copy, = renew(schedule(inner))
    issues = [@template, @subtask, @copy1, @subtask_copy1, @manual, @copy2, @subtask_copy2,
              inner, inner_copy, @other]
    ids = template_ids(*issues)
    column = IssueRecurring::RecurrenceOfQueryColumn.new
    issues.each do |issue|
      template = column.value(Issue.find(issue.id))
      if ids[issue.id]
        assert_equal ids[issue.id], template.id, "##{issue.id}"
      else
        assert_nil template, "##{issue.id}"
      end
    end
    assert_equal @template, column.value(TimeEntry.new(issue: @manual))
    assert_nil column.value(TimeEntry.new)
  end

  def test_copy_last_recurrences_belong_to_the_template
    issue = issues(:issue_03)
    issue.update!(start_date: Date.current - 5, due_date: Date.current - 5)
    copies = renew(schedule(issue, creation_mode: :copy_last), 2)
    assert_equal [issue.id] * 3, template_ids(issue, *copies).values
  end

  def test_deleting_the_template_ends_the_series
    @template.reload.destroy
    assert_equal [nil, nil, nil], template_ids(@copy1, @subtask_copy1, @manual).values
    assert_nil IssueRecurrenceSeries.for_issue(@copy1)
  end

  # A recurrence given schedules of its own stays in the series it recurred in;
  # only its own recurrences form the new series.
  def test_template_that_is_a_recurrence_stays_in_its_series
    copy_of_copy, = renew(schedule(@copy2))
    ids = template_ids(@copy2, copy_of_copy)
    assert_equal [@template.id, @copy2.id], ids.values_at(@copy2.id, copy_of_copy.id)
    assert_equal [copy_of_copy.id],
      IssueRecurrenceSeries.issue_ids_by_template([@copy2.id])[@copy2.id]
  end

  def test_issue_ids_by_template_leaves_the_rest_of_the_tree_out
    umbrella = issues(:issue_03)
    umbrella.update!(start_date: Date.current - 5, due_date: Date.current - 5)
    template = add_subtask(umbrella, subject: 'Recurring below an umbrella')
    sibling = add_subtask(umbrella, subject: 'Unrelated sibling')
    copy, = renew(schedule(template))
    assert_equal umbrella, copy.parent
    assert_equal [template.id, copy.id].sort,
      IssueRecurrenceSeries.issue_ids_by_template([template.id])[template.id].sort
    assert_equal({umbrella.id => nil, sibling.id => nil}, template_ids(umbrella, sibling))
  end

  def test_merge_ranges
    assert_equal [[1, 10], [12, 13]],
      IssueRecurrenceSeries.merge_ranges([[12, 13], [2, 3], [1, 10], [4, 5]])
    assert IssueRecurrenceSeries.in_ranges?([[1, 10], [12, 13]], 12)
    assert_not IssueRecurrenceSeries.in_ranges?([[1, 10], [12, 13]], 11)
    assert_not IssueRecurrenceSeries.in_ranges?([[3, 10]], 2)
  end

  def test_query_column_hides_what_the_user_cannot_see
    column = IssueRecurring::RecurrenceOfQueryColumn.new
    @template.update_columns(is_private: true, assigned_to_id: users(:bob).id)
    @copy1.update_columns(is_private: true, assigned_to_id: users(:bob).id)
    User.current = User.find(users(:charlie).id)
    assert_equal "##{@template.id}", column.value(Issue.find(@copy2.id))
    assert_nil column.value(TimeEntry.new(issue: Issue.find(@copy1.id)))
  end

  def test_estimated_hours_nil_without_estimates
    Issue.where(id: IssueRecurrenceSeries.issue_ids_by_template([@template.id]).values.flatten)
      .update_all(estimated_hours: nil)
    assert_nil IssueRecurrenceSeries.for_issue(@template).estimated_hours
  end

  # A plugin that hides estimated time per project does so in the total of the
  # issue list; here the total has to follow it.
  def test_estimated_hours_are_those_of_the_issue_list_total
    [@template, @copy1, @copy2].each { |issue| issue.update_columns(estimated_hours: 0.335) }
    # The list rounds per issue, the series the sum
    IssueQuery.any_instance.stubs(:total_for_estimated_hours)
      .returns({@template.id => 0.34, @copy1.id => 0.34})
    assert_in_delta 0.67, IssueRecurrenceSeries.for_issue(@template).estimated_hours, 0.0001
    IssueQuery.any_instance.stubs(:total_for_estimated_hours).returns({})
    assert_nil IssueRecurrenceSeries.for_issue(@template).estimated_hours
  end

  def test_series_needs_view_issue_recurrences_in_the_project_of_the_template
    roles(:developer).remove_permission!(:view_issue_recurrences)
    User.current = User.find(users(:alice).id)
    assert_nil IssueRecurrenceSeries.for_issue(@copy1)
    assert_nil IssueRecurring::RecurrenceOfQueryColumn.new.value(Issue.find(@copy1.id))
    assert_empty IssueRecurrenceSeries.templates
    assert_equal [nil], Issue.joins(IssueRecurrenceSeries.grouping_joins)
      .distinct.pluck(Arel.sql(IssueRecurrenceSeries.grouping_sql))
  end
end
