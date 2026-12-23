# frozen_string_literal: true

module Tasks
  # The inside of a task's row: its notes, its project picker, and what you
  # can do with it. The row asks for it the first time it is opened.
  #
  # Kept out of the list on purpose. A panel carries a picker naming every
  # project and half a dozen forms, and a list of three hundred rows that each
  # carried one was two megabytes — to show panels almost nobody opens.
  class PanelsController < ApplicationController
    before_action :set_task

    def show
      authorize @task
    end

    private

    def set_task
      @task = policy_scope(current_team.tasks).find(params[:task_id])
    end
  end
end
