module IssueRecurring
  module IssuePatch
    extend ActiveSupport::Concern

    included do
      include InstanceMethods

      has_many :recurrences, -> { order(:id) }, class_name: 'IssueRecurrence',
        inverse_of: :issue, dependent: :destroy

      belongs_to :recurrence_of, class_name: 'Issue', validate: true
      # Without the issue itself, its own recurrence once a schedule has reopened it:
      # clearing that while the issue is deleted makes it stale
      has_many :recurrence_copies, ->(issue) { where.not(id: issue.id) }, class_name: 'Issue',
        foreign_key: 'recurrence_of_id', dependent: :nullify

      after_destroy :substitute_if_last_issue
      before_validation :drop_recurrences_not_manageable, on: :create

      # Other plugins patch #copy_from too; prepend, as alias_method mixed with
      # their prepend recurses.
      prepend CopyFromWithRecurrences
    end

    module CopyFromWithRecurrences
      def copy_from(arg, options={})
        super

        self.recurrence_schedule_id = nil
        self.recurrence_schedule_up_to = nil
        unless options[:skip_recurrences]
          self.recurrence_of = nil

          if Setting.plugin_issue_recurring[:copy_recurrences]
            self.recurrences = @copied_from.recurrences.map(&:dup)
          end
        end

        self
      end
    end

    module InstanceMethods
      # Recurrences copied along (setting copy_recurrences) are created by the
      # user copying the issue; those the user may not create (the same check as
      # their validation) would make the whole copy invalid. Copy without them.
      def drop_recurrences_not_manageable
        return if recurrences.empty?

        self.recurrences = recurrences.select(&:editable?)
      end

      def substitute_if_last_issue
        # Whoever may delete the issue or its project need not be able to edit recurrences
        IssueRecurrence.where(last_issue_id: self.id).each do |r|
          r.update_columns(last_issue_id: r.latest_copy&.id)
        end
      end

      # Whether redmine_issue_field_visibility hides the start or due date (+label+
      # :start or :due) from the user, and with it the dates counted from it.
      def recurrence_date_hidden?(label)
        respond_to?(:hidden_core_field?) && hidden_core_field?("#{label}_date")
      end

      def recurrence_dates_hidden?
        [:start, :due].all? { |label| recurrence_date_hidden?(label) }
      end

      # The start and due date of a recurrence, without those hidden from the user
      def visible_recurrence_dates(dates)
        dates.slice(:start, :due).compact.reject { |label, _| recurrence_date_hidden?(label) }
      end

      def default_reassign
        self.assigned_to = nil
        default_assign
      end
    end
  end
end
