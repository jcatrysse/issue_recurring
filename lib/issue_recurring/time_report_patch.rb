module IssueRecurring
  module TimeReportPatch
    # Core sums hours per day whatever the period and goes through all those rows
    # for each row of the report: too slow for a year of hundreds of series.
    DAY_COLUMNS = %w[hours tyear tmonth tweek spent_on].freeze

    private

    def run
      super
      return unless @criteria.include?('recurrence_of')

      @hours = @hours.group_by { |row| row.except(*DAY_COLUMNS) }
        .map { |row, days| row.merge('hours' => days.inject(0) { |sum, day| sum + day['hours'].to_f }) }
    end

    # Criterion "Recurrence of": one row per series, the template as its label.
    def load_available_criteria
      super
      if IssueRecurrenceSeries.visible_in?(@project)
        @available_criteria['recurrence_of'] = {
          sql: IssueRecurrenceSeries.grouping_sql,
          joins: IssueRecurrenceSeries.grouping_joins,
          klass: Issue,
          label: :field_recurrence_of
        }
      end
      @available_criteria
    end
  end
end
