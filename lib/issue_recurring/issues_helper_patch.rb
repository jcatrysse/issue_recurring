module IssueRecurring
  module IssuesHelperPatch
    TRANSLATION_ROOT = 'issues.recurrences.form'

    # Don't use Redmine's #error_messages_for, which always displays attribute names.
    # Errors for a single attribute start with its label in the form. The plugin's
    # own messages are more complex: they depend on attributes of recurrence AND
    # issue or multiple recurrences. Displaying recurrence attribute names there
    # would only be misleading to users.
    # See error messages: 'activerecord.errors.models.issue_recurrence.attributes.*'.
    def recurrence_error_messages(recurrence)
      recurrence.errors.map do |error|
        type = error.options[:message] || error.type
        own_message = "activerecord.errors.models.issue_recurrence.attributes.#{error.attribute}.#{type}"
        I18n.exists?(own_message) ? error.message : error.full_message
      end.uniq
    end

    def creation_mode_options
      translations = t("#{TRANSLATION_ROOT}.creation_mode_options")
      IssueRecurrence.creation_modes.map do |k,v|
        [translations[k.to_sym], k.to_sym]
      end
    end

    def include_subtasks_options
      [true, false].map do |v|
        [strip_tags(t("#{TRANSLATION_ROOT}.include_subtasks.#{v}")), v]
      end
    end

    def mode_options(count=2)
      descriptions = t("#{TRANSLATION_ROOT}.mode_descriptions")
      IssueRecurrence.modes.map do |k,v|
        mode = t("#{TRANSLATION_ROOT}.mode_intervals.#{k}", count: count)
        mode += ", #{descriptions[k.to_sym]}" unless descriptions[k.to_sym].empty?
        [strip_tags(mode), k.to_sym]
      end
    end

    def anchor_mode_options
      IssueRecurrence.anchor_modes.map do |k,v|
        [t("#{TRANSLATION_ROOT}.anchor_mode_options.#{k}"), k.to_sym]
      end
    end

    # The same options in two groups: a fixed rhythm or waiting for the last issue
    def grouped_anchor_mode_options(recurrence)
      fixed, close_based = anchor_mode_options.partition { |_, k| k.end_with?('_issue_fixed') }
      groups = {t("#{TRANSLATION_ROOT}.anchor_mode_groups.fixed") => fixed,
                t("#{TRANSLATION_ROOT}.anchor_mode_groups.close_based") => close_based}
      grouped_options_for_select(groups, recurrence.anchor_mode)
    end

    def anchor_to_start_options
      [true, false].map do |v|
        [t(v ? :field_start_date : :field_due_date), v]
      end
    end

    def anchor_to_start_disabled
      disabled = []
      disabled << true if @issue.start_date.blank? && @issue.due_date.present?
      disabled << false if @issue.start_date.present? && @issue.due_date.blank?
      disabled
    end

    def delay_mode_options(count=2)
      IssueRecurrence.delay_modes.map do |k,v|
        [t("#{TRANSLATION_ROOT}.delay_intervals.#{k}", count: count), k.to_sym]
      end
    end

    def limit_mode_options
      t("#{TRANSLATION_ROOT}.limit_mode_options").map { |k,v| [v, k] }
    end

    # Core's link to an issue, that other plugins adapt; just the number of an issue
    # the user cannot see.
    def recurrence_issue_link(issue, subject: true)
      issue.visible? ? link_to_issue(issue, tracker: false, subject: subject) : "##{issue.id}"
    end

    def last_recurrence(r, intro=true)
      s = intro ? "#{t '.last_recurrence'} " : ""
      if r.last_issue.present?
        s += recurrence_issue_link(r.last_issue, subject: false)
      else
        s += "-"
      end
      s.html_safe
    end

    def format_dates(dates_list)
      dates_str = dates_list.map do |dates|
        [dates[:start], dates[:due]].compact.map { |date| format_date(date) }.join(' - ')
      end.join(", ")
      dates_str.empty? ? '-' : dates_str
    end

    # The dates without those hidden from the user
    def visible_dates(recurrence, dates_list)
      dates_list.map do |dates|
        dates.reject { |label, _| recurrence.issue.recurrence_date_hidden?(label) }
      end
    end

    def next_recurrences(dates_list, intro=true)
      "#{"#{t '.next_recurrence'} " if intro}#{format_dates(dates_list)}".html_safe
    end

    def predicted_recurrences(dates_list, intro=true)
      "#{"#{t '.predicted_recurrence'} " if intro}#{format_dates(dates_list)}".html_safe
    end

    # Day the predicted recurrence is going to be created, nil when the date it is
    # counted from is hidden from the user
    def predicted_creation_date(recurrence, dates_list)
      return if dates_list.empty? || creation_date_hidden?(recurrence, dates_list)

      format_date([recurrence.creation_date(dates_list.first), Date.current].max)
    end

    def creation_date_hidden?(recurrence, dates_list)
      recurrence.issue.recurrence_date_hidden?(dates_list.first[:start] ? :start : :due)
    end

    def edit_button(r)
      link_to sprite_icon('edit', l(:button_edit)), edit_issue_recurrence_path(r),
        remote: true, class: 'icon icon-edit'
    end

    def delete_button(r, **params)
      link_to sprite_icon('del', l(:button_delete)), issue_recurrence_path(r, params),
        method: :delete, remote: true, data: {confirm: l(:text_are_you_sure)},
        class: 'icon icon-del'
    end

    # Estimated and spent time of the series the issue belongs to, shown the way
    # the issue page shows the issue's own; nil when there is nothing to show.
    def recurrence_series_totals(issue)
      series = IssueRecurrenceSeries.for_issue(issue)
      return if series.nil?

      totals = []
      if series.estimated_hours &&
          !series.template.disabled_core_fields.include?('estimated_hours')
        totals << safe_join(["#{l(:field_estimated_hours)}: ",
                             link_to(l_hours_short(series.estimated_hours),
                                     recurrence_series_issues_path(series))])
      end
      if series.spent_hours > 0 && User.current.allowed_to?(:view_time_entries, issue.project)
        totals << safe_join(["#{l(:label_spent_time)}: ",
                             link_to(l_hours_short(series.spent_hours),
                                     recurrence_series_time_entries_path(series))])
      end
      return if totals.empty?

      safe_join(["#{l(:label_total)} (#{l(:label_x_issues, count: series.issues_count)}): ",
                 safe_join(totals, ', ')])
    end

    # Issues of the series with their estimated and spent time, the way the page of a
    # version links its estimated time; across projects when the series is.
    def recurrence_series_issues_path(series)
      _project_issues_path(
        (series.template.project if series.single_project?),
        set_filter: 1, status_id: '*', recurrence_of: series.template.id,
        c: [:status, :subject, :start_date, :due_date, :estimated_hours, :spent_hours],
        t: [:estimated_hours, :spent_hours]
      )
    end

    # Spent time filtered on the series; across projects when the series is.
    def recurrence_series_time_entries_path(series)
      filter = {'issue.recurrence_of' => series.template.id}
      if series.single_project?
        project_time_entries_path(series.template.project, filter)
      else
        time_entries_path(filter)
      end
    end
  end
end
