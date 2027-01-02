# frozen_string_literal: true

module Push
  # Tells the phones of a task's owner that it has landed on their list: an
  # agent has finished a turn or needs them, or a colleague has given them
  # something. Task#news_to_owner? decides what is news; this sends it.
  #
  # Safe to run more than once. It reads the task as it now stands, so one
  # ticked off in the meantime is not announced, and every send for one arrival
  # carries the same collapse id, which a phone shows once.
  #
  # Quietly does nothing until the key is in credentials — see Push::Apns.
  class TaskArrivalJob < ApplicationJob
    queue_as :default

    retry_on Push::Apns::Unavailable, wait: :polynomially_longer, attempts: 5

    NOTES_LENGTH = 180

    # The way in for anything that puts a task on a list. Queued, so nothing
    # that calls it waits on Apple.
    def self.announce(task) = (perform_later(task) if task.news_to_owner?)

    def perform(task)
      return unless Push::Apns.configured?
      return if task.done? || task.assignee.nil?
      # Somebody who left the team hears no more about its work.
      return unless task.team.memberships.exists?(user: task.assignee)

      apns = Push::Apns.new
      task.assignee.push_devices.find_each do |device|
        apns.deliver(device, alert: alert(task), path: path, collapse_id: collapse_id(task))
      rescue Push::Apns::Gone
        device.destroy
      end
    end

    private

    # An agent's task is titled by its hook — "Claude needs you: …", "Review
    # Codex: …" — so the title already says who and what. Under it goes what
    # the hook put first in the notes: why it pinged. Anything else arrived
    # from a colleague, so it is headed by them.
    def alert(task)
      return { title: "#{task.created_by&.name || "A colleague"} gave you a task", body: task.headline } unless task.agent_session?

      reason = task.notes.to_s.lines.map(&:squish).find(&:present?)&.truncate(NOTES_LENGTH)

      { title: task.title, subtitle: task.project&.name, body: reason }
    end

    # The list and not the task: the task is at the top of it, and the list
    # opens whichever team the phone was last in.
    def path = Rails.application.routes.url_helpers.dashboard_path

    # One id for each time the task was heard from, so a second turn is a
    # second notification and a retry of the first is not.
    def collapse_id(task) = "task-#{task.id}-#{task.last_activity_at.to_i}"
  end
end
