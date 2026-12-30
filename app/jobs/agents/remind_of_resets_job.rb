# frozen_string_literal: true

module Agents
  # Emails each person a day before one of their weekly limits resets, with
  # how much of it is left: what they do not use by then is gone.
  #
  # Run hourly — see `bin/rails usage:reset_reminders` and README.md. Hourly
  # and not daily because every limit resets at its own time, and a missed
  # hour is caught up by the next one.
  #
  # A limit is claimed before its email is queued, in one statement, so two
  # runs at once cannot both send it. Claimed first means a queue that is down
  # loses the email and does not send it twice; for a reminder that is the
  # better way to fail.
  class RemindOfResetsJob < ApplicationJob
    queue_as :low

    def perform
      Team.find_each do |team|
        team.agent_limits.due_a_reminder.find_each do |limit|
          next unless claim(team, limit)

          UsageMailer.limit_resetting(limit).deliver_later
        end
      end
    end

    private

    def claim(team, limit)
      team.agent_limits.due_a_reminder.where(id: limit.id).update_all(reminded_at: Time.current) == 1
    end
  end
end
