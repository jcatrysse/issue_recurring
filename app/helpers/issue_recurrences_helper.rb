module IssueRecurrencesHelper
  def issue_link(r)
    recurrence_issue_link(r.issue)
  end

  def mode(r)
    s = 'issues.recurrences.form.mode_intervals'
    "#{r.multiplier} #{l("#{s}.#{r.mode}", count: r.multiplier)}"
  end

  def creation_mode(r)
    l("issue_recurrences.index.creation_modes.#{r.creation_mode}")
  end

  def anchor_mode(r)
    s = 'issues.recurrences.form'
    t = "#{l("issue_recurrences.index.anchor_modes.#{r.anchor_mode}")}" \
      " #{strip_tags(l("#{s}.anchor_to_start.#{r.anchor_to_start}"))}"
    t += r.delay_multiplier > 0 ? " + #{r.delay_multiplier}" \
      " #{l("#{s}.delay_intervals.#{r.delay_mode}", count: r.delay_multiplier)}" : ''
    t
  end

  # Spent time > Report: hours of exactly these series per month, over the last
  # year; across projects when a series is.
  def recurrence_series_report_path(project, series)
    filter = {'issue.recurrence_of' => series.map { |s| s.template.id }.join('|'),
              'spent_on' => '>t-365', criteria: ['recurrence_of'], columns: 'month'}
    if series.all?(&:single_project?)
      report_project_time_entries_path(project, filter)
    else
      report_time_entries_path(filter)
    end
  end

  def series_estimated_hours?(series)
    !series.template.disabled_core_fields.include?('estimated_hours')
  end

  # Totals over the series of the list, in core's query totals markup.
  def recurrence_series_totals_tag(series, estimated_time, spent_time)
    totals = []
    if estimated_time
      estimated = series.select { |s| series_estimated_hours?(s) }.filter_map(&:estimated_hours)
      totals << [l(:field_estimated_hours), 'estimated-hours', estimated.sum]
    end
    totals << [l(:label_spent_time), 'spent-hours', series.sum(&:spent_hours)] if spent_time
    tags = totals.map do |label, css, value|
      content_tag('span', safe_join([content_tag('span', "#{label}:"), ' ',
                                     content_tag('span', format_hours(value), class: 'value')]),
                  class: "total-for-#{css}")
    end
    # core pulls these totals up next to the options of a query, here that is the heading
    content_tag('p', safe_join(tags, ' '), class: 'query-totals', style: 'margin-block-start: 0;')
  end

  def limit_condition(r)
    return "-" if r.date_limit.nil? && r.count_limit.nil?

    s = 'issue_recurrences.index'
    return l("#{s}.date_limit", date: format_date(r.date_limit)) if r.date_limit.present?
    return l("#{s}.count_limit", count: r.count_limit) if r.count_limit.present?
  end
end
