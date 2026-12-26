module IssueRecurring
  # Column "Recurrence of" of the issue and time entry lists: the template of the
  # series the issue (of the time entry) belongs to. Values are looked up once per
  # issue and template.
  class RecurrenceOfQueryColumn < QueryColumn
    def initialize
      super(:recurrence_of, sortable: IssueRecurrenceSeries.grouping_sql, groupable: true,
                            caption: :field_recurrence_of)
      @template_ids = {}
      @templates = {}
    end

    def group_by_statement
      IssueRecurrenceSeries.grouping_sql
    end

    def value_object(object)
      issue = object.is_a?(Issue) ? object : object.issue
      # A time entry's issue is joined only when visible; the SQL then sees none
      return if issue.nil? || (!object.is_a?(Issue) && !issue.visible?)

      template(template_id(issue.id, issue.recurrence_of_id, issue.parent_id))
    end

    def value(object)
      value_object(object)
    end

    # Grouped queries count and total by template id; the groups are templates.
    def group_values(result)
      load_templates(result.keys.compact.map(&:to_i))
      result.transform_keys { |id| template(id) }
    end

    private

    # Same rule as IssueRecurrenceSeries.template_sql: walks up the parents,
    # one small query per ancestor not seen yet in this list.
    def template_id(id, recurrence_of_id, parent_id)
      @template_ids.fetch(id) do
        @template_ids[id] = recurrence_of_id ||
          (id if all_template_ids.include?(id)) ||
          (parent_template_id(parent_id) if parent_id)
      end
    end

    def parent_template_id(parent_id)
      @template_ids.fetch(parent_id) do
        recurrence_of_id, grandparent_id = Issue.where(id: parent_id).pick(:recurrence_of_id, :parent_id)
        template_id(parent_id, recurrence_of_id, grandparent_id)
      end
    end

    def all_template_ids
      @all_template_ids ||=
        (IssueRecurrence.distinct.pluck(:issue_id) +
         Issue.where.not(recurrence_of_id: nil).distinct.pluck(:recurrence_of_id)).to_set
    end

    # The template, or "#id" when the user cannot see it, as core shows an issue it
    # cannot link to; nil when the user may not view the recurrences of its project.
    def template(id)
      return if id.nil?

      load_templates([id.to_i]) unless @templates.key?(id.to_i)
      @templates[id.to_i]
    end

    def load_templates(ids)
      issues = Issue.where(id: ids).preload(:project, :status, :tracker).index_by(&:id)
      ids.each do |id|
        issue = issues[id]
        issue = nil unless issue && User.current.allowed_to?(:view_issue_recurrences, issue.project)
        @templates[id] = issue.nil? || issue.visible? ? issue : "##{id}"
      end
    end
  end
end
