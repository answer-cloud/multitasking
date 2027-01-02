# frozen_string_literal: true

# The task list. The dashboard shows what is still to do; this index is your
# own done pile, searchable, paged and grouped by day, so finished work is
# never truly gone. The month's chart and each day's summary sit on top of it.
class TasksController < ApplicationController
  before_action :set_task, only: %i[show edit update destroy]

  def index
    found = policy_scope(scoped_tasks).assigned_to(Current.user).search(params[:q])
    done = found.done
    @days = tallies_of_days_done(found)
    @day = day
    @page = paginate(done.done_on(@day).recently_done.includes(project: :latest_linked_task))
    @summaries = summaries_for(@page.map { |task| task.completed_at.to_date }.uniq)
    set_month_chart
  end

  def show
    authorize @task
  end

  # Where the save-this-tab bookmarklet lands, with the page's title and
  # address in the query string. It only fills the form in: a GET must never
  # add a task, or any page could add one by linking here.
  #
  # The team page's "Add a task" on an invited person's card lands here too,
  # with their invitation picked.
  def new
    @task = scoped_tasks.new(
      title: (params[:title].presence || params[:url]).to_s.squish.first(Task::TITLE_LIMIT),
      url: params[:url].to_s.first(2_000).presence,
      **new_task_owner
    )
    authorize @task
  end

  # Quick add, from the box at the top of a list. Typed or spoken, it lands
  # here; the `source` says which. On a colleague's list the form names them,
  # and the task is theirs; otherwise it is yours. A pasted Slack link brings in the
  # message it points at — see #add_from_slack.
  def create
    @task = build_quick_add_task
    authorize @task
    @task = add_from_slack(@task) || @task

    if @task.persisted? || save_and_tell(@task)
      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to list_path, notice: "Added." }
      end
    else
      respond_to do |format|
        format.turbo_stream { render :create_failed, status: :unprocessable_content }
        format.html { redirect_to dashboard_path, alert: @task.errors.full_messages.to_sentence }
      end
    end
  end

  def edit
    authorize @task
  end

  def update
    authorize @task

    if @task.update(task_params.merge(last_activity_at: Time.current))
      redirect_to list_path, notice: "Task updated."
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize @task
    @task.destroy!

    redirect_to dashboard_path, notice: "Task deleted.", status: :see_other
  end

  private

  # The one line that matters.
  def scoped_tasks = current_team.tasks

  def set_task
    @task = policy_scope(scoped_tasks).find(params[:id])
  end

  # Back to the list the task is on: yours, a colleague's, or — for one with
  # nobody on it — the team page, where those wait.
  def list_path
    return dashboard_path if @task.assignee == Current.user

    membership = current_team.memberships.find_by(user: @task.assignee) if @task.assignee
    membership ? person_path(membership) : people_path
  end

  # The day picked on the done pile, or nil for every day. A day that is not a
  # date is treated as no day rather than an error.
  def day
    Date.iso8601(params[:day].to_s)
  rescue Date::Error
    nil
  end

  # { Date => tally } for each day with a finished task to show under it. The
  # tally counts pings too, as the masthead's does (Task.done_tally). A day
  # with only pings has no rows, so it is left out.
  def tallies_of_days_done(tasks) = tasks.days_tallied.slice(*tasks.days_done.keys)

  def summaries_for(days)
    policy_scope(current_team.daily_summaries).where(day: days).index_by(&:day)
  end

  # Every task finished this month, by day, first finished first — the order
  # its blocks stack in — and the best day ever, which tops the scale. The
  # chart ignores the search: it is the whole month.
  def set_month_chart
    mine = policy_scope(scoped_tasks).assigned_to(Current.user)
    @month = Date.current.all_month
    @month_days = counted_by_day(mine, @month.first.beginning_of_day..@month.last.end_of_day)
    @best_day_ever = mine.days_tallied.values.max.to_i
  end

  # { Date => [task, …] }, a task once for each time it counted: on the day it
  # was finished, and on each day an agent pinged about it once more
  # (Task.done_tally). So a task can show up more than once.
  def counted_by_day(tasks, during)
    finished = tasks.done.where(completed_at: during).includes(project: :latest_linked_task).map { |task| [ task.completed_at, task ] }
    pinged = tasks.pinged_in(during).includes(task: { project: :latest_linked_task }).map { |ping| [ ping.created_at, ping.task ] }

    (finished + pinged).sort_by(&:first).group_by { |at, _| at.to_date }.transform_values { |counted| counted.map(&:last) }
  end

  # A task put on a colleague's list is news to their phone. One that came in
  # from Slack is saved already, and was announced on its way in
  # (Task#broadcast_arrival).
  def save_and_tell(task)
    return false unless task.save

    Push::TaskArrivalJob.announce(task)
    true
  end

  def build_quick_add_task
    task = scoped_tasks.new(task_params)
    task.created_by = Current.user
    task.assignee ||= Current.user unless task.invitation
    task.source = "typed" unless task.source.in?(Task::IN_APP_SOURCES)
    file_under_leading_name(task)
    task
  end

  # Quick add's shorthand: "Acme send the invoice", typed or said, files the
  # task under Acme and drops the name from the title. Only for a task nobody
  # has filed already, and never a saved tab — its title is the page's, not
  # something you wrote.
  def file_under_leading_name(task)
    return if task.project || task.source == "tab"

    project, rest = visible_projects.leading(task.title)
    return if project.nil?

    task.project = project
    task.title = rest
  end

  # A Slack message link, pasted on its own or after a project's name
  # ("WCH <link>"), becomes that message, filed under the project. Read
  # through the person's own Slack connection, it is the same task a 📌 makes,
  # and pasting it again changes nothing. With no connection, or if Slack
  # will not hand the message over, it is added as a link to the message.
  # Never while impersonating: support staff do not read somebody's Slack.
  def add_from_slack(task)
    link = SlackConnection.message_in(task.title)
    return if link.nil?

    message = slack_message(link, project: task.project)
    return message if message

    task.url = task.title
    task.title = "Slack message"
    nil
  end

  # The project comes from quick add's leading name or its picker. The picker's
  # id is only a claim until it is found through the team, because this task
  # skips the save that would have checked it.
  def slack_message(link, project:)
    connection = current_team.slack_connections.find_by(user: Current.user) unless impersonating?
    return if connection.nil?

    project = visible_projects.find_by(id: project&.id)
    result = Slack::AddMessage.call(connection: connection, project: project, **link)
    result.value if result.success?
  rescue Slack::Api::Unavailable
    nil # Slack is busy. The link is still worth keeping.
  end

  # A saved tab is yours. A task started from an invited person's card is
  # typed, and waits on their invitation.
  def new_task_owner
    return { source: "tab", assignee: Current.user } if params[:owner].blank?

    { source: "typed", **owner_attributes(params[:owner]) }
  end

  # `owner` is the form's "On whose list": a person or an invitation, in one
  # picker. Quick add sends a plain `assignee_id`.
  def task_params
    permitted = params.expect(task: %i[title notes url source project_id assignee_id owner])
    owner = permitted.delete(:owner)
    owner.nil? ? permitted : permitted.merge(owner_attributes(owner))
  end

  # A person's id is only a claim, and the task checks it. An invitation is
  # found through the team and the policy scope, so one from another team, or
  # one this person may not see, is a 404.
  def owner_attributes(owner)
    id = owner.to_s[/\Ainvitation_(\d+)\z/, 1]
    return { assignee_id: owner.presence, invitation: nil } if id.nil?

    { assignee_id: nil, invitation: policy_scope(current_team.invitations).unaccepted.find(id) }
  end
end
