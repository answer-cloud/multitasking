# frozen_string_literal: true

# What one person finished on a day, or over a run of days, written out for an
# assistant to read back to them. See McpController.
#
# It goes through every team the person is on, and each team's tasks are read
# from that team and narrowed by that membership — the same two gates as a
# page. A day is the team's own day: its time zone decides where "Tuesday"
# starts, because there is no browser here to ask.
class WorkLog
  # A date that could not be read, or a stretch too long to list. The message
  # is written for the assistant to pass on.
  class Invalid < StandardError; end

  MAX_DAYS = 31
  # Per team. A stretch with more than this is cut, and says so.
  LIMIT = 200

  def initialize(user:, from: nil, to: nil)
    @user = user
    @from = from.to_s.strip.downcase.presence || "today"
    @to = to.to_s.strip.downcase.presence || @from

    first, last = days(Time.zone)
    raise Invalid, "The end date is before the start date." if last < first
    raise Invalid, "That is more than #{MAX_DAYS} days. Ask for a shorter stretch." if last - first >= MAX_DAYS
  end

  def to_s
    memberships = @user.memberships.includes(:team).order(:created_at)
    return "#{@user.name} is not on a team yet, so there is nothing to list." if memberships.empty?

    memberships.map { |membership| section(membership) }.join("\n\n")
  end

  private

  def section(membership)
    zone = membership.team.zone
    first, last = days(zone)
    tasks = finished(membership, first.in_time_zone(zone)...(last + 1).in_time_zone(zone)).to_a
    heading = "# #{membership.team.name} — #{span(first, last)} (#{zone.name} time)"
    return "#{heading}\nNothing ticked off." if tasks.empty?

    [ heading, *by_day(tasks, zone), (cut_note if tasks.size == LIMIT) ].compact.join("\n\n")
  end

  # The line that matters: from the team, what this membership may see, on this
  # person's own list.
  def finished(membership, period)
    membership.team.tasks.visible_to(membership).assigned_to(@user)
              .where(completed_at: period).order(:completed_at).includes(:project).limit(LIMIT)
  end

  def by_day(tasks, zone)
    tasks.group_by { |task| task.completed_at.in_time_zone(zone).to_date }.map do |day, done|
      [ "## #{day.to_fs(:long)}, #{day.strftime('%A')} — #{done.size} finished", *done.map { |task| line(task, zone) } ].join("\n")
    end
  end

  def line(task, zone)
    [
      "- #{task.completed_at.in_time_zone(zone).strftime('%H:%M')} [#{task.project&.name || Project::OTHER}] #{task.headline.squish.truncate(300)}",
      ("  From: #{task.source_label}" unless task.source.in?(Task::IN_APP_SOURCES)),
      ("  Link: #{task.link}" if task.link),
      ("  Notes: #{task.notes.squish.truncate(500)}" if task.notes.present?)
    ].compact.join("\n")
  end

  def span(first, last) = first == last ? first.to_fs(:long) : "#{first.to_fs(:long)} to #{last.to_fs(:long)}"

  def cut_note = "Only the first #{LIMIT} are listed. Ask for a shorter stretch to see the rest."

  # The first and last day asked for, where "today" is today in this zone.
  def days(zone) = [ day(@from, zone.today), day(@to, zone.today) ]

  def day(word, today)
    case word
    when "today" then today
    when "yesterday" then today - 1
    else Date.iso8601(word)
    end
  rescue Date::Error
    raise Invalid, "“#{word.first(40)}” is not a date. Use YYYY-MM-DD, “today” or “yesterday”."
  end
end
