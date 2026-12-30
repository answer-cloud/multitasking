# frozen_string_literal: true

namespace :usage do
  # Hatchbox runs this every hour, on the hour. It only queues the emails;
  # Sidekiq sends them. See Agents::RemindOfResetsJob.
  desc "Email each person a day before one of their weekly agent limits resets"
  task reset_reminders: :environment do
    Agents::RemindOfResetsJob.perform_now
  end
end
