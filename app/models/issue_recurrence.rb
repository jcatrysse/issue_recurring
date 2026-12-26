class IssueRecurrence < ActiveRecord::Base
  include Redmine::I18n
  include Redmine::Utils::DateCalculation

  belongs_to :issue, validate: true
  belongs_to :last_issue, class_name: 'Issue', validate: true
  # Recurrences made by this schedule, without the subtasks copied along
  has_many :copies, class_name: 'Issue', foreign_key: 'recurrence_schedule_id',
    dependent: :nullify

  enum :creation_mode, {
    copy_first: 0,
    copy_last: 1,
    reopen: 2
  }, validate: true

  enum :anchor_mode, {
    first_issue_fixed: 0,
    last_issue_fixed: 1,
    last_issue_flexible: 2,
    last_issue_flexible_on_delay: 3, # TODO: rename to _flexible_if_late ?
    last_issue_fixed_after_close: 4,
    date_fixed_after_close: 5,
  }, validate: true
  FLEXIBLE_ANCHORS = anchor_modes.keys.select { |m| m.include?('_flexible') }

  enum :mode, {
    daily: 0,
    daily_wday: 1,
    weekly: 100,
    monthly_day_from_first: 202,
    monthly_day_to_last: 212,
    monthly_dow_from_first: 222,
    monthly_dow_to_last: 232,
    monthly_wday_from_first: 242,
    monthly_wday_to_last: 252,
    yearly: 300
  }, validate: true
  WDAY_MODES = modes.keys.select { |m| m.include?('_wday') }
  MONTHLY_MODES = modes.keys.select { |m| m.include?('monthly_') }
  # Modes that keep to a day of the month or year; the others count on from any day
  CALENDAR_MODES = [*MONTHLY_MODES, 'yearly']

  enum :delay_mode, {
    days: 0,
    weeks: 1,
    months: 2
  }, validate: true

  JOURNAL_MODES = [:never, :always, :on_reopen]
  AHEAD_MODES = [:days, :weeks, :months, :years]
  MAX_LEAD_DAYS = 3660
  MAX_NUMBER = 9999
  FORM_LABELS = {
    creation_mode: :label_action, include_subtasks: :label_action,
    multiplier: :label_every, mode: :label_every,
    anchor_mode: :label_schedule, anchor_date: :label_schedule,
    anchor_to_start: :label_date,
    delay_multiplier: :label_delay, delay_mode: :label_delay,
    date_limit: :label_end, count_limit: :label_end,
    lead_days: :label_lead_days
  }.freeze

  # Error messages name an attribute after its label in the form
  def self.human_attribute_name(attribute, options = {})
    label = FORM_LABELS[attribute.to_sym]
    label ? ::I18n.t("issues.recurrences.form.#{label}") : super
  end

  # Don't check privileges on renewal
  validate on: [:create, :update], unless: :renewing do
    errors.add(:issue, :insufficient_privileges) unless editable?
  end
  validates :count, numericality: {greater_than_or_equal: 0, only_integer: true}
  # Locking inside validator is an app level solution to ensuring partial
  # uniqueness of creation_mode. Partial indexes are currently not
  # supported by MySQL, so uniqueness cannot be assured by adding
  # unique index:
  #   add_index :issue_recurrences, [:issue_id, :creation_mode], unique: true,
  #     where: "creation_mode = 2"
  # Should work as long as validation and saving is in one transaction.
  validates :creation_mode, uniqueness: {
    scope: :issue_id,
    conditions: -> { lock.reopen.where.not(anchor_mode: :date_fixed_after_close) },
    if: -> {
      ['last_issue_flexible',
       'last_issue_flexible_on_delay',
       'last_issue_fixed_after_close'].include?(anchor_mode)
    },
    message: :only_one_reopen
  }
  # A reopened issue has new dates, that schedules copying it would count from. Those
  # combined before, and copied along with their issue, stay until they are edited.
  validate on: [:create, :update], unless: -> { renewing || @duplicate } do
    others = self.issue.recurrences.where.not(id: self.id)
    others = self.reopen? ? others.not_reopen : others.reopen
    errors.add(:creation_mode, :either_reopen_or_copy) if others.exists?
  end
  validates :anchor_mode, exclusion: {
    in: FLEXIBLE_ANCHORS,
    if: -> { delay_multiplier.to_i > 0 },
    message: :delay_requires_fixed_anchor
  }
  # reopen only allowed for schemes that disallow multiple open recurrences
  validates :anchor_mode, inclusion: {
    in: ['last_issue_flexible', 'last_issue_flexible_on_delay',
         'last_issue_fixed_after_close', 'date_fixed_after_close'],
    if: -> { creation_mode == 'reopen' },
    message: :reopen_requires_close_date_based
  }
  validates :anchor_to_start, inclusion: [true, false]
  validates :anchor_date, absence: {unless: -> { anchor_mode == 'date_fixed_after_close' }},
    presence: {if: -> { anchor_mode == 'date_fixed_after_close' }}
  validates :anchor_date, :date_limit, date: true
  # Validates Issue attributes that may become invalid during IssueRecurrence lifetime.
  # Besides being checked on IssueRecurrence validation, they should be checked
  # every time new recurrence has to be provided.
  validate :validate_base_dates, if: -> { IssueRecurrence.anchor_modes.key?(anchor_mode) }
  def validate_base_dates
    issue, base = self.base_dates
    date_required = ['last_issue_flexible',
                     'last_issue_flexible_on_delay',
                     'date_fixed_after_close'].exclude?(anchor_mode)
    if date_required && (base[:start] || base[:due]).blank?
      errors.add(:anchor_mode, :blank_issue_dates_require_reopen)
    end
    if anchor_to_start && base[:start].blank? && base[:due].present?
      errors.add(:anchor_to_start, :start_mode_requires_date)
    end
    if !anchor_to_start && base[:start].present? && base[:due].blank?
      errors.add(:anchor_to_start, :due_mode_requires_date)
    end
    if (creation_mode == 'reopen') && !include_subtasks && issue.dates_derived?
      errors.add(:creation_mode, :derived_dates_reopen_requires_subtasks)
    end
  end
  validates :multiplier, numericality: {greater_than: 0, only_integer: true}
  validates :delay_multiplier, numericality: {greater_than_or_equal_to: 0, only_integer: true}
  # Not on renewal: a number saved before there was a maximum does not stop a schedule
  validates :multiplier, :delay_multiplier, :count_limit,
    numericality: {less_than_or_equal_to: MAX_NUMBER, allow_nil: true},
    on: [:create, :update], unless: :renewing
  validates :lead_days, numericality: {only_integer: true, in: 0..MAX_LEAD_DAYS},
    on: [:create, :update], unless: :renewing
  validates :include_subtasks, inclusion: [true, false]
  validates :date_limit, absence: {if: -> { count_limit.present? } }
  validate if: -> { date_limit.present? && date_fixed_after_close? } do
    errors.add(:date_limit, :not_after_anchor_date) unless anchor_date < date_limit
  end
  validate on: :create, if: -> { date_limit.present? } do
    errors.add(:date_limit, :not_in_future) unless Date.current < date_limit
  end
  validates :count_limit, absence: {if: -> { date_limit.present? } },
    numericality: {allow_nil: true, only_integer: true, greater_than_or_equal_to: 0}

  after_initialize do
    if new_record?
      self.count = 0
      self.creation_mode ||= :copy_first
      self.anchor_mode ||= :first_issue_fixed
      self.anchor_to_start = false if self.anchor_to_start.nil?
      self.mode ||= :monthly_day_from_first
      self.multiplier ||= 1
      self.delay_mode ||= :days
      self.delay_multiplier ||= 0
      self.include_subtasks = false if self.include_subtasks.nil?
    end

    @journal_notes = +''
  end

  attr_reader :journal_notes, :renewing

  # Most recent copy left of the ones this schedule made. Copies from before that was
  # stored can be from any schedule of that time: then of the ones no other schedule has
  # as its last issue.
  def latest_copy
    others = self.issue.recurrences.where.not(id: self.id).where.not(last_issue_id: nil)
    self.copies.last || self.issue.recurrence_copies.where(recurrence_schedule_up_to: self.id..)
      .where.not(id: others.select(:last_issue_id)).last
  end

  def visible?
    self.issue.visible? &&
      User.current.allowed_to?(:view_issue_recurrences, self.issue.project)
  end

  def editable?
    self.visible? && 
      self.issue.attributes_editable?(User.current) &&
      User.current.allowed_to?(:manage_issue_recurrences, self.issue.project)
  end

  def to_s
    s = 'issues.recurrences.form'

    *, ref_dates = self.reference_dates(assume_closed_at = Date.current)
    ref_description = ''
    label = self.anchor_to_start ? :start : :due
    if ref_dates.nil? || FLEXIBLE_ANCHORS.include?(self.anchor_mode) ||
        self.issue.recurrence_date_hidden?(label)
      ref_description = " #{l("#{s}.mode_descriptions.#{self.mode}")}"
    elsif MONTHLY_MODES.include?(self.mode)
      date = ref_dates[label]
      unless date.nil?
        days_to_eom = (date.end_of_month.mday - date.mday + 1).to_i
        values = {
          days_from_bom: ordinal(date.mday),
          days_to_eom: ordinal(days_to_eom),
          day_of_week: day_name(date.cwday),
          dows_from_bom: ordinal((date.mday - 1) / 7 + 1),
          dows_to_eom: ordinal((days_to_eom - 1) / 7 + 1),
          wdays_from_bom: ordinal(working_days(date.beginning_of_month, date) + 1),
          wdays_to_eom: ordinal(working_days(date, date.end_of_month) + 1)
        }
        ref_description = " #{l("#{s}.mode_modifiers.#{self.mode}", values)}"
      end
    end

    delay_info = self.delay_multiplier > 0 ?
      "#{l("#{s}.delayed_by")} <b>#{self.delay_multiplier}" \
      " #{l("#{s}.delay_intervals.#{self.delay_mode}", count: self.delay_multiplier)}" \
      "</b>" : ''

    count_limit_info = self.count_limit.present? ? " #{"<b>#{self.count_limit}" \
        " #{l("#{s}.recurrence", count: self.count_limit)}</b>."}" : ''
    # Follows the limit, that ends the sentence
    count_limit_info += " #{l("#{s}.created_ahead", count: self.lead_days)}" if self.lead_days > 0

    "#{l("#{s}.creation_modes.#{self.creation_mode}")}" \
      " #{l("#{s}.issue")}" \
      " <b>#{l("#{s}.include_subtasks.true") if self.include_subtasks}</b>" \
      " #{l("#{s}.every")}" \
      " <b>#{self.multiplier}" \
      " #{l("#{s}.mode_intervals.#{self.mode}", count: self.multiplier)}</b>," \
      "#{ref_description}" \
      " #{l("#{s}.based_on")}" \
      " #{l("#{s}.anchor_to_start.#{self.anchor_to_start}")}" \
      " #{l("#{s}.anchor_modes.#{self.anchor_mode}", ref_dates)}" \
      "#{" <b>#{format_date(self.anchor_date)}</b>" if self.anchor_date.present?}" \
      "#{delay_info}" \
      "#{"." if self.date_limit.nil? && self.count_limit.nil?}" \
      " #{l("#{s}.until") if self.date_limit.present? || self.count_limit.present?}" \
      " #{"<b>#{format_date(self.date_limit)}</b>." if self.date_limit.present?}" \
      "#{count_limit_info}".html_safe
  end

  def limit_mode
    return case
      when self.date_limit.present?
        :date_limit
      when self.count_limit.present?
        :count_limit
      else
        :no_limit
      end
  end

  # Attributes are shared with 'other' until super has copied them.
  def initialize_dup(other)
    super
    self.last_issue = nil
    self.count = 0
    @duplicate = true
  end

  # TODO: make methods private as appropriate

  # Advance 'dates' according to recurrence mode and adjustment (+/- # of periods).
  # Return advanced 'dates' or nil if recurrence limit reached.
  # TODO: change internals so that adj == -1 is never used and [adj -1 -> adj 0].
  # Current choice is not intuitive.
  def advance(adj=0, **dates)
    adj_count = self.count + adj
    adj_count = [self.count, adj_count].min if self.date_fixed_after_close?
    return nil if self.count_limit.present? && adj_count >= self.count_limit

    shift = if self.first_issue_fixed? || self.date_fixed_after_close?
              self.multiplier*(self.count + 1 + adj)
            else
              self.multiplier
            end

    dates = self.shift_periods(shift, **dates)

    case self.anchor_mode.to_sym
    when :first_issue_fixed, :date_fixed_after_close
      dates = self.delay(dates) if self.count + 1 + adj > 0
    when :last_issue_fixed, :last_issue_fixed_after_close
      dates = self.delay(dates) if CALENDAR_MODES.include?(self.mode) ||
        (self.last_issue.nil? && adj == 0)
    end

    return nil if self.date_limit.present? && (dates[:start] || dates[:due]) > self.date_limit

    dates
  end

  # Move 'dates' by given number of days, weeks, months or years according to
  # recurrence mode.
  def shift_periods(shift, **dates)
    case self.mode.to_sym
    when :daily
      dates.each do |label, date|
        dates[label] = date + shift.days if date.present?
      end
    when :daily_wday
      dates.each do |label, date|
        dates[label] = add_working_days(date, shift) if date.present?
      end
    when :weekly
      dates.each do |label, date|
        dates[label] = date + shift.weeks if date.present?
      end
    when :monthly_day_from_first
      label = self.anchor_to_start ? :start : :due
      date = dates[label]
      target_date = date + shift.months
      dates = self.offset(target_date, label, dates)
    when :monthly_day_to_last
      label = self.anchor_to_start ? :start : :due
      date = dates[label]
      days_to_last = date.end_of_month - date
      target_eom = (date + shift.months).end_of_month
      target_date = target_eom - [days_to_last, target_eom.mday-1].min
      dates = self.offset(target_date, label, dates)
    when :monthly_dow_from_first
      label = self.anchor_to_start ? :start : :due
      date = dates[label]
      source_dow = date.days_to_week_start
      target_bom = (date + shift.months).beginning_of_month
      target_bom_dow = target_bom.days_to_week_start
      week = ((date.mday - 1) / 7) + (source_dow >= target_bom_dow ? 0 : 1)
      target_bom_shift = week.weeks + (source_dow - target_bom_dow).days
      overflow = target_bom_shift > (target_bom.end_of_month.mday-1).days ? 1.week : 0
      target_date = target_bom + target_bom_shift - overflow
      dates = self.offset(target_date, label, dates)
    when :monthly_dow_to_last
      label = self.anchor_to_start ? :start : :due
      date = dates[label]
      source_dow = date.days_to_week_start
      target_eom = (date + shift.months).end_of_month
      target_eom_dow = target_eom.days_to_week_start
      week = ((date.end_of_month - date).to_i / 7) + (source_dow > target_eom_dow ? 1 : 0)
      target_eom_shift = week.weeks + (target_eom_dow - source_dow).days
      overflow = target_eom_shift > (target_eom.mday-1).days ? 1.week : 0
      target_date = target_eom - target_eom_shift + overflow
      dates = self.offset(target_date, label, dates)
    when :monthly_wday_from_first
      label = self.anchor_to_start ? :start : :due
      date = dates[label]
      source_wdays = date.beginning_of_month.step(date.end_of_month).reject do |d|
        non_working_week_days.include?(d.cwday)
      end
      wday = source_wdays.bsearch_index { |d| d >= date } || source_wdays.length-1
      target_date = date + shift.months
      target_wdays = target_date.beginning_of_month
        .step(target_date.end_of_month).reject do |d|
        non_working_week_days.include?(d.cwday)
      end
      target_wdate = target_wdays[wday] || target_wdays.last
      dates = self.offset(target_wdate, label, dates)
    when :monthly_wday_to_last
      label = self.anchor_to_start ? :start : :due
      date = dates[label]
      source_wdays = date.beginning_of_month.step(date.end_of_month).reject do |d|
        non_working_week_days.include?(d.cwday)
      end
      wday = source_wdays.reverse.bsearch_index { |d| d <= date } || 0
      target_date = date + shift.months
      target_wdays = target_date.beginning_of_month
        .step(target_date.end_of_month).reject do |d|
        non_working_week_days.include?(d.cwday)
      end
      target_wdate = target_wdays.reverse[wday] || target_wdays.first
      dates = self.offset(target_wdate, label, dates)
    when :yearly
      label = self.anchor_to_start ? :start : :due
      date = dates[label]
      target_date = date + shift.years
      dates = self.offset(target_date, label, dates)
    end
    dates
  end

  # Offset 'dates' so date with 'label' is equal 'target'.
  # Return offset 'dates' or nil if 'dates' does not include 'label'.
  def offset(target_date, target_label, dates)
    nil if dates[target_label].nil?
    dates.each do |label, date|
      next if (label == target_label) || date.nil?
      if WDAY_MODES.include?(self.mode)
        if date >= dates[target_label]
          timespan = working_days(dates[target_label], date)
          dates[label] = add_working_days(target_date, timespan)
        else
          timespan = working_days(date, dates[target_label])
          dates[label] = subtract_working_days(target_date, timespan)
        end
      else
        timespan = date - dates[target_label]
        dates[label] = target_date + timespan
      end
    end
    dates[target_label] = target_date
    dates
  end

  # Based on Redmine's add_working_days.
  def subtract_working_days(date, working_days)
    if working_days > 0
      weeks = working_days / (7 - non_working_week_days.size)
      result = weeks * 7
      days_left = working_days - weeks * (7 - non_working_week_days.size)
      cwday = date.cwday
      while days_left > 0
        cwday -= 1
        unless non_working_week_days.include?(((cwday - 1) % 7) + 1)
          days_left -= 1
        end
        result += 1
      end
      next_working_date(date - result)
    else
      date
    end
  end

  # Delay 'dates' according to delay mode.
  def delay(dates)
    return dates if self.delay_multiplier == 0
    delay = self.delay_multiplier.send(self.delay_mode)
    dates.map { |label, date| [label, date ? date + delay : date] }.to_h
  end

  # Dates of the last recurrence as planned, before it was delayed, for modes that keep to
  # a day of the month or year. Without a recurrence these are the dates of the first
  # issue, that have no delay. A delay of months can move several dates to the same day
  # (30 and 31 January to 28 February), then follow the schedule from its first issue to
  # find the right one; an issue that is reopened has lost those dates, take the earliest.
  def undelay(dates)
    return dates if self.last_issue.nil? || self.delay_multiplier == 0 ||
      CALENDAR_MODES.exclude?(self.mode)

    delay = self.delay_multiplier.send(self.delay_mode)
    planned = {start: self.issue.start_date, due: self.issue.due_date}
    label = self.anchor_to_start ? :start : :due
    if self.months? && planned[label].present?
      planned = self.shift_periods(self.multiplier, **planned) while
        self.delay(planned)[label] < dates[label]
    end
    delayed = self.delay(planned)
    dates.to_h do |l, date|
      [l, date && delayed[l] == date ? planned[l] : date && date - delay]
    end
  end

  # Create next recurrence issue at given dates.
  def create(dates)
    notes = @journal_notes.dup
    ref_issue = self.last_issue if self.copy_last?
    ref_issue ||= self.issue
    prev_dates = {start: ref_issue.start_date, due: ref_issue.due_date}

    prev_user = User.current
    author_login = Setting.plugin_issue_recurring[:author_login]
    author = User.find_by(login: author_login)
    User.current = author || ref_issue.author

    IssueRecurrence.transaction do
      if Setting.plugin_issue_recurring[:journal_mode] == :always ||
          (Setting.plugin_issue_recurring[:journal_mode] == :on_reopen && self.reopen?)
        # Setting journal on self.issue won't record copy if :copy_last is used
        ref_issue.init_journal(User.current)
      end

      new_issue = self.reopen? ? ref_issue :
        ref_issue.copy(nil, subtasks: self.include_subtasks, skip_recurrences: true)

      new_issue.start_date = dates[:start]
      new_issue.due_date = dates[:due]
      new_issue.parent = ref_issue.parent
      new_issue.done_ratio = 0
      new_issue.status = new_issue.tracker.default_status
      new_issue.recurrence_of = self.issue
      new_issue.recurrence_schedule_id = self.id unless self.reopen?
      assignee = new_issue.assigned_to
      is_assignee_valid = assignee.blank? || new_issue.assignable_users.include?(assignee)
      keep_assignee = Setting.plugin_issue_recurring[:keep_assignee]
      unless keep_assignee && is_assignee_valid
        new_issue.default_reassign
      end
      new_issue.save!

      # Errors containing issue ID reported only after #save
      if keep_assignee && !is_assignee_valid
        log(:warning_keep_assignee, id: new_issue.id, login: assignee.login)
      end
      if author_login && !author
        log(:warning_author, id: new_issue.id, login: author_login)
      end

      # A reopened issue keeps its own relations, there is no copy to relate
      unless self.reopen?
        relation_types = Array(Setting.plugin_issue_recurring[:copy_relation_types])
        copy_issue_relations(ref_issue, new_issue, relation_types)
      end

      if self.include_subtasks
        target_label = self.anchor_to_start ? :start : :due
        new_issue.children.each do |child|
          child_dates = self.offset(dates[target_label], :parent, 
            {parent: prev_dates[target_label], start: child.start_date, due: child.due_date})
          child.start_date = child_dates[:start] 
          child.due_date = child_dates[:due]
          child.done_ratio = 0
          child.status = child.tracker.default_status
          child.recurrence_of = self.issue
          assignee = child.assigned_to
          is_assignee_valid = assignee.blank? || child.assignable_users.include?(assignee)
          unless keep_assignee && is_assignee_valid
            child.default_reassign
          end
          child.save!

          # Errors containing issue ID reported only after #save
          if keep_assignee && !is_assignee_valid
            log(:warning_keep_assignee, id: child.id, login: assignee.login)
          end
        end
      end

      # Renewal should happen irrespective of author's (= User.current) privileges.
      # No user-assignable attribues are/should be changed.
      # Not a validation context: Rails would validate all schedules of the issue in it,
      # and one that has become invalid would stop the others.
      self.last_issue = new_issue
      self.count += 1
      @renewing = true
      self.save!
    end

    User.current = prev_user
  rescue StandardError
    # Not about an issue that has not been created after all
    @journal_notes = notes
    raise
  ensure
    @renewing = false
  end

  # Return reference issue and base dates used for calculation of reference dates.
  # Base dates are validated for start/due date availability according to anchor_to_start.
  def base_dates
    case self.anchor_mode.to_sym
    when :first_issue_fixed
      ref_issue = self.issue
      base_dates = {start: ref_issue.start_date, due: ref_issue.due_date}
    when :last_issue_fixed, :last_issue_flexible, :last_issue_flexible_on_delay,
         :last_issue_fixed_after_close
      ref_issue = self.last_issue || self.issue
      base_dates = {start: ref_issue.start_date, due: ref_issue.due_date}
    when :date_fixed_after_close
      ref_issue = self.last_issue || self.issue
      base_dates = {start: self.issue.start_date, due: self.issue.due_date}
    end
    [ref_issue, base_dates]
  end

  # Return reference dates for next recurrence or nil if no suitable dates found.
  # Used by 'to_s' to display recurrence characteristics.
  # assume_closed_at gives you predicted reference_dates assuming issue has been
  # closed at given date.
  def reference_dates(assume_closed_at=nil)
    ref_issue, base_dates = self.base_dates
    ref_dates = nil

    self.validate_base_dates
    unless self.errors.empty?
      # Problems are always logged to master issue, so no need to refer to self.issue
      # Linking ref_issue though, as source of problems (lack of dates etc.) lies in it
      log(:warning_renew, id: ref_issue.id, errors: errors.messages.values.flatten.to_sentence)
      return nil
    end

    case self.anchor_mode.to_sym
    when :first_issue_fixed
      ref_dates = base_dates
    when :last_issue_fixed
      ref_dates = self.undelay(base_dates)
    when :last_issue_flexible
      if ref_issue.closed? || assume_closed_at
        closed_date = assume_closed_at || ref_issue.closed_on.to_date
        ref_label = self.anchor_to_start ? :start : :due
        if (base_dates[:start] || base_dates[:due]).present?
          ref_dates = self.offset(closed_date, ref_label, base_dates)
        else
          ref_dates = base_dates.update(ref_label => closed_date)
        end
      end
    when :last_issue_flexible_on_delay
      if ref_issue.closed? || assume_closed_at
        closed_date = assume_closed_at || ref_issue.closed_on.to_date
        boundary_date = base_dates[:due] || base_dates[:start]
        ref_label = self.anchor_to_start ? :start : :due
        if boundary_date.present?
          if boundary_date < closed_date
            ref_dates = self.offset(closed_date, ref_label, base_dates)
          else
            ref_dates = base_dates
          end
        else
          ref_dates = base_dates.update(ref_label => closed_date)
        end
      end
    when :last_issue_fixed_after_close
      if ref_issue.closed? || assume_closed_at
        ref_dates = self.undelay(base_dates)
      end
    when :date_fixed_after_close
      if ref_issue.closed? || assume_closed_at
        ref_label = self.anchor_to_start ? :start : :due
        if (base_dates[:start] || base_dates[:due]).present?
          ref_dates = self.offset(self.anchor_date, ref_label, base_dates)
        else
          ref_dates = base_dates.update(ref_label => self.anchor_date)
        end
      end
    end

    [ref_issue, ref_dates]
  end

  # First day on which 'renew_all' creates the recurrence with given dates: lead_days
  # before its start (or due) date, or earlier if the plugin settings say so.
  def creation_date(dates)
    date = dates[:start] || dates[:due]
    settings = Setting.plugin_issue_recurring
    [date - self.lead_days,
     date - settings[:ahead_multiplier].send(settings[:ahead_mode])].min
  end

  # Return next recurrences, at most 'limit', as they are going to be created: dates
  # with the day of creation as :created. The future of close based schedules depends
  # on when issues are closed; assume today for an open one and the last day of each
  # recurrence that follows.
  def upcoming(limit=5)
    schedule = self.dup
    schedule.issue = self.issue
    schedule.last_issue = self.last_issue
    schedule.count = self.count

    ref_issue, = schedule.base_dates
    closed_date = Date.current
    closed_date = ref_issue.closed_on.to_date if self.close_based? && ref_issue.closed?
    result = []
    while result.length < limit
      ref_issue, ref_dates = schedule.reference_dates(closed_date)
      break if ref_dates.nil?

      dates = if schedule.close_based?
                schedule.dates_after_close(ref_issue, ref_dates, closed_date)
              else
                schedule.advance(**ref_dates)
              end
      break if dates.nil?

      created = [schedule.creation_date(dates), Date.current]
      created << closed_date if schedule.close_based?
      result << dates.merge(created: created.max)

      schedule.count += 1
      schedule.last_issue = Issue.new(start_date: dates[:start], due_date: dates[:due])
      closed_date = [dates[:due] || dates[:start], created.max].max
    end
    result
  end

  def close_based?
    !self.first_issue_fixed? && !self.last_issue_fixed?
  end

  # Yield next recurrence dates (can yield multiple times for fixed schedules).
  # Does not yield nil.
  # Computing dates must assume that yield does not result in a call to 'create',
  # i.e. IssueRecurrence fields are unchanged after yield.
  # Dates can only be modified here by the 'advance' method. All other
  # delays/offsets have to be incorporated in 'reference_dates'.
  # Only dates that are due for creation are yielded, see 'creation_date'.
  # If 'predict', return at most one date: the first that is not due yet. For close
  # based recurrences assume issue closed today if open.
  def next_dates(predict)
    ref_issue, = self.base_dates
    closed_date = ref_issue.closed_on.to_date if self.close_based? && ref_issue.closed?
    assume_closed_at = predict && closed_date.nil? ? Date.current : nil
    ref_issue, ref_dates = self.reference_dates(assume_closed_at)
    return if ref_dates.nil?

    if self.close_based?
      new_dates = self.dates_after_close(ref_issue, ref_dates, closed_date || assume_closed_at)
      return if new_dates.nil?
      due = self.creation_date(new_dates) <= Date.current
      yield(new_dates) if predict ? (assume_closed_at || !due) : due
    else
      adj = 0
      while (new_dates = self.advance(adj, **ref_dates)) &&
          self.creation_date(new_dates) <= Date.current
        yield(new_dates) unless predict
        if self.last_issue_fixed?
          ref_dates = if CALENDAR_MODES.include?(self.mode)
                        self.shift_periods(self.multiplier, **ref_dates)
                      else
                        new_dates
                      end
        end
        adj += 1
      end
      yield(new_dates) if predict && new_dates
    end
  end

  # Return dates of the recurrence that follows 'ref_issue' closed at 'closed_date' or
  # nil if recurrence limit reached. For close based schedules.
  def dates_after_close(ref_issue, ref_dates, closed_date)
    case self.anchor_mode.to_sym
    when :last_issue_flexible, :last_issue_flexible_on_delay
      self.advance(**ref_dates)
    when :last_issue_fixed_after_close
      barrier_date = [closed_date, ref_dates[:start] || ref_dates[:due]].max
      loop do
        new_dates = self.advance(**ref_dates)
        break new_dates if new_dates.nil? || (new_dates[:start] || new_dates[:due]) > barrier_date

        ref_dates = self.shift_periods(self.multiplier, **ref_dates)
      end
    when :date_fixed_after_close
      barrier_date = [
        closed_date,
        ref_issue.start_date || ref_issue.due_date || ref_dates[:start] || ref_dates[:due]
      ].max
      adj = -1
      begin
        new_dates = self.advance(adj, **ref_dates)
        adj += 1
      end until new_dates.nil? || ((new_dates[:start] || new_dates[:due]) > barrier_date)
      new_dates
    end
  end

  # Depending on 'predict':
  #  = false: give next recurrence dates for all issue schedules, where renewal is due NOW,
  #  = true: predict 1 recurrence that is not due yet, assuming issue closed today for
  #    non-closed close based schedules.
  # Return hash: {r1 => dates_array1, r2 => dates_array2, ...}
  # With a block, a schedule that fails is left out and its error is yielded.
  def self.issue_dates(issue, predict=false)
    reopen = nil
    result = Hash.new { |h,k| h[k] = [] }

    issue.recurrences.each do |r|
      r.next_dates(predict) do |dates|
        if r.reopen?
          current_date = dates[:start] || dates[:due]
          earliest_date = reopen[:dates][:start] || reopen[:dates][:due] if reopen
          reopen = {r: r, dates: dates} if reopen.nil? || (current_date < earliest_date)
        else
          result[r] << dates
        end
      end
    rescue StandardError => e
      raise unless block_given?

      yield(e)
    end

    # The issue can be reopened once: nothing to predict when that is due already
    reopen = nil if reopen && predict && self.issue_dates(issue).keys.any?(&:reopen?)
    result[reopen[:r]] << reopen[:dates] if reopen
    result
  end

  def self.recurrences_dates(rs, predict=false)
    issues = rs.map { |r| r.issue }.uniq
    issues.map! { |issue| self.issue_dates(issue, predict) }.reduce(:merge)
  end

  # A schedule that fails is left for the next run and does not stop the others, not
  # those of the same issue either.
  # The first failure is raised at the end, so the cron task still reports it.
  def self.renew_all(quiet=false)
    user = User.current
    failure = nil
    failed = lambda do |issue_id, e|
      User.current = user
      failure ||= e
      message = "issue ##{issue_id} not renewed: #{e.class}: #{e.message}"
      Rails.logger.error("issue_recurring: #{message}")
      puts "...#{message}"
    end
    IssueRecurrence.select(:issue_id).distinct.includes(:issue).each do |r|
      due = self.issue_dates(r.issue) { |e| failed.call(r.issue_id, e) }
      due.each do |recurrence, dates_list|
        puts "Recurring issue #{r.issue}" unless quiet
        dates_list.each do |dates|
          puts " - creating recurrence at #{dates}" unless quiet
          recurrence.create(dates)
        end
        puts "...done" unless quiet
      rescue StandardError => e
        failed.call(r.issue_id, e)
      end

      # Problems are always logged to master issue, not recurrences (as opposed
      # to normal journal entries, which go to the ref_issues)
      journal_notes = r.issue.recurrences.map(&:journal_notes).join
      if journal_notes.present?
        prev_user = User.current
        author_login = Setting.plugin_issue_recurring[:author_login]
        User.current = User.find_by(login: author_login) || r.issue.author
        journal = r.issue.init_journal(User.current)
        journal.notes << journal_notes
        journal.save
        User.current = prev_user
      end
    rescue StandardError => e
      failed.call(r.issue_id, e)
    end
    raise failure if failure
  rescue Exception
    puts "...exception raised. Check output for errors. Either there is bug you may want" \
      " to report or your db is corrupted."
    raise
  end

  private

  def ordinal(number)
    l('issues.recurrences.form.ordinal', count: number, default: number.ordinalize)
  end

  def copy_issue_relations(ref_issue, new_issue, relation_types)
    relation_types = Array(relation_types).map(&:to_s)

    (new_issue.relations_from.to_a + new_issue.relations_to.to_a).uniq.each do |relation|
      type_for_issue = relation_type_for_issue(relation, new_issue)
      next if relation_types.include?(type_for_issue)

      relation.destroy
    end

    return if relation_types.blank?

    ref_issue.relations.each do |relation|
      type_for_issue = relation_type_for_issue(relation, ref_issue)
      next unless relation_types.include?(type_for_issue)

      issue_from = relation.issue_from == ref_issue ? new_issue : relation.issue_from
      issue_to = relation.issue_to == ref_issue ? new_issue : relation.issue_to

      next if issue_from == issue_to

      existing = IssueRelation
                  .where(relation_type: relation.relation_type)
                  .where(
                    "(issue_from_id = :from_id AND issue_to_id = :to_id) OR " \
                    "(issue_from_id = :to_id AND issue_to_id = :from_id)",
                    from_id: issue_from.id,
                    to_id: issue_to.id
                  )
                  .exists?
      next if existing

      new_relation = IssueRelation.new(relation_type: relation.relation_type,
                                       delay: relation.delay)
      new_relation.issue_from = issue_from
      new_relation.issue_to = issue_to

      next if new_relation.save

      log(:warning_copy_relation,
          id: new_issue.id,
          relation: relation.relation_type,
          errors: new_relation.errors.full_messages.to_sentence)
    end
  end

  def log(label, **args)
    @journal_notes << "#{l(label, args)}\r\n"
  end

  INVERSE_RELATION_TYPES = {
    'relates' => 'relates',
    'duplicates' => 'duplicated',
    'duplicated' => 'duplicates',
    'blocks' => 'blocked',
    'blocked' => 'blocks',
    'precedes' => 'follows',
    'follows' => 'precedes',
    'copied_to' => 'copied_from',
    'copied_from' => 'copied_to'
  }.freeze

  def relation_type_for_issue(relation, issue)
    return relation.relation_type if relation.issue_from_id == issue.id

    INVERSE_RELATION_TYPES.fetch(relation.relation_type, relation.relation_type)
  end

  class Date < ::Date
    def self.today
      # Due to its nature, Date.today may sometimes be equal to Date.yesterday/tomorrow.
      # https://rails.lighthouseapp.com/projects/8994-ruby-on-rails/tickets
      # /6410-dateyesterday-datetoday
      # For this reason WE SHOULD NOT USE Date.today anywhere in the code and use
      # Date.current instead.
      raise "Date.today should not be called!"
    end
  end
end
