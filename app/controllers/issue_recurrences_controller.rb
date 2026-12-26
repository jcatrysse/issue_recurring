class IssueRecurrencesController < ApplicationController
  include LoadIssueRecurrences

  before_action :find_project, only: [:index]
  before_action :find_issue, only: [:new, :create, :preview]
  before_action :find_recurrence, only: [:edit, :update, :destroy]
  before_action :authorize

  helper :issues

  def index
    load_project_recurrences
  end

  def new
    @recurrence = IssueRecurrence.new(anchor_to_start:
      @issue.start_date.present? && @issue.due_date.blank?)
  end

  def create
    @recurrence = IssueRecurrence.new(recurrence_params)
    @recurrence.issue = @issue
    @recurrence.save
    raise Unauthorized if @recurrence.errors.added?(:issue, :insufficient_privileges)
    load_issue_recurrences(reload: true)
    flash.now[:notice] = t('.success')
  end

  # Next recurrences of the form as filled in, nothing is saved
  def preview
    @recurrence = if params[:recurrence_id].present?
                    @issue.recurrences.find(params[:recurrence_id])
                  else
                    IssueRecurrence.new(issue: @issue)
                  end
    @recurrence.assign_attributes(recurrence_params)
    valid = @recurrence.valid?
    raise Unauthorized if @recurrence.errors.added?(:issue, :insufficient_privileges)

    @upcoming = @recurrence.upcoming if valid
    return head(:ok) if @upcoming.present? && @issue.visible_recurrence_dates(@upcoming.first).empty?

    render partial: 'issues/recurrences/preview'
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  def edit
    render :new
  end

  def update
    @recurrence.update(recurrence_params)
    raise Unauthorized if @recurrence.errors.added?(:issue, :insufficient_privileges)
    load_issue_recurrences(reload: true)
    flash.now[:notice] = t('.success')
    render :create
  end

  def destroy
    raise Unauthorized unless @recurrence.editable?
    @recurrence.destroy
    # The totals change with the schedule, on the list as on the issue page
    params[:project_list] ? load_project_recurrences : load_issue_recurrences(reload: true)
    flash.now[:notice] = t('.success')
  end

  private

  def load_project_recurrences
    shown = [:project, :tracker, :status, :priority]
    @recurrences = @project.recurrences.preload(issue: shown, last_issue: shown)
      .select {|r| r.visible?}.sort_by {|r| [r.issue_id, r.id]}
    @next_dates = IssueRecurrence.recurrences_dates(@recurrences)
    @predicted_dates = IssueRecurrence.recurrences_dates(@recurrences, true)
    # Series totals on the first row of each issue only, by recurrence id
    series = IssueRecurrenceSeries.for_templates(@recurrences.map(&:issue).uniq)
    @series = @recurrences.uniq(&:issue_id).to_h { |r| [r.id, series[r.issue_id]] }
  end

  def recurrence_params
    # In order of appearance on the form
    params.require(:recurrence).permit(
      :creation_mode,
      :include_subtasks,
      :multiplier,
      :mode,
      :anchor_to_start,
      :anchor_mode,
      :anchor_date,
      :delay_multiplier,
      :delay_mode,
      :lead_days,
      :date_limit,
      :count_limit
    )
  end

  # :find_* methods are called before :authorize,
  # @project is required for :authorize to succeed
  def find_project
    @project = Project.find(params[:project_id])
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  def find_issue
    @issue = Issue.find(params[:issue_id])
    @project = @issue.project
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  def find_recurrence
    @recurrence = IssueRecurrence.find(params[:id])
    @issue = @recurrence.issue
    @project = @issue.project
  rescue ActiveRecord::RecordNotFound
    render_404
  end
end
