# frozen_string_literal: true

module Tasks
  # Checking a task off, and unchecking it.
  #
  # A singular resource under the task rather than a `done` flag on update, so
  # the request says what happened. Both actions set absolute state, so a
  # double-click or a retried request lands in the same place.
  #
  # The answer redraws the screen that asked. Every other open copy of the
  # list — the same person's phone, a colleague looking on — hears by
  # broadcast, the way it hears about an agent's ping (Task#broadcast_arrival).
  # The screen that asked hears it too, and nothing moves there: each of these
  # lands where the answer already put it.
  class CompletionsController < ApplicationController
    before_action :set_task

    def create
      authorize @task, :complete?
      unless @task.done?
        @task.complete!
        broadcast_done
      end

      respond_to do |format|
        format.turbo_stream { load_jar }
        format.html { redirect_to dashboard_path, status: :see_other }
      end
    end

    def destroy
      authorize @task, :complete?
      if @task.done?
        @task.reopen!
        broadcast_reopened
      end

      respond_to do |format|
        format.turbo_stream { load_jar }
        format.html { redirect_back fallback_location: dashboard_path, status: :see_other }
      end
    end

    private

    def set_task
      @task = policy_scope(current_team.tasks).find(params[:task_id])
    end

    # The stream redraws the whole done list, newest first, and its tally: the
    # ones on the list the task was ticked on, which is its assignee's.
    def load_jar
      list = policy_scope(current_team.tasks).assigned_to(@task.assignee)
      @done_today = list.done_today.recently_done.includes(project: :latest_linked_task)
      @tally = list.done_tally
    end

    # One row each way, not the whole done list the answer sends: a list is
    # drawn for whoever asked, and a broadcast has nobody to ask.
    def broadcast_done
      broadcast do |streams|
        streams.broadcast_remove_to(*@task.stream, target: @task)
        streams.broadcast_prepend_to(*@task.stream, target: "done_today", partial: "tasks/done_task", locals: { task: @task })
      end
    end

    def broadcast_reopened
      broadcast do |streams|
        streams.broadcast_remove_to(*@task.stream, target: helpers.dom_id(@task, :done))
        streams.broadcast_prepend_to(*@task.stream, target: helpers.task_list_id(@task), partial: "tasks/task", locals: { task: @task })
      end
    end

    # Nobody's task is on no list, so there is nobody to tell.
    def broadcast
      return if @task.assignee.nil?

      yield Turbo::StreamsChannel
      Turbo::StreamsChannel.broadcast_update_to(*@task.stream, targets: helpers.done_count_selector(@task.assignee),
                                                               html: @task.assignee_tally.to_s)
    end
  end
end
