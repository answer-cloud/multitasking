# frozen_string_literal: true

class UsageMailer < ApplicationMailer
  # Sent a day before a weekly limit resets. The number is the agent's own,
  # from the last turn it finished, so the email says when that was.
  def limit_resetting(limit)
    @limit = limit
    @team = limit.team
    @agent = Task::SOURCES.fetch(limit.agent)
    @left = limit.left.round
    # The team's zone: there is no browser here to ask for the person's own.
    @resets_at = limit.resets_at.in_time_zone(@team.zone)

    mail to: limit.membership.user.email,
         subject: "#{@left}% of your #{@agent} week is left. It resets #{@resets_at.strftime("%A at %-l:%M%P %Z")}"
  end
end
