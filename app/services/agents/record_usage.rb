# frozen_string_literal: true

module Agents
  # Keeps what an agent's hook says a session used: the tokens, day by day, and
  # how much of the person's plan is gone. See Inbox::UsagesController.
  #
  # A reconciliation, like Billing::SyncSeats. The hook sends totals, not
  # additions — each day's tokens so far, the limit as it stands — so the same
  # report sent twice, or a retried one, lands in the same place.
  #
  # Everything in it is the hook's word about a machine we cannot see, so it is
  # all cut to size here: a number is a number, a day is a day, and anything
  # that is neither is dropped without failing the rest.
  class RecordUsage < ApplicationService
    # A session that has run longer than this sends its most recent days.
    MAX_DAYS = 31
    # Nobody counts in more windows than a few. Claude Code has two.
    MAX_LIMITS = 4
    # Far more than a day could hold, and well inside a bigint.
    MOST_TOKENS = 10**15

    def initialize(membership:, agent:, external_id: nil, days: nil, limits: nil, plan: nil, seen_at: nil)
      @membership = membership
      @agent = agent.to_s
      @external_id = external_id.to_s.first(255)
      @days = Array(days).first(MAX_DAYS)
      @limits = Array(limits).first(MAX_LIMITS)
      @plan = plan.presence&.to_s&.first(60)
      @seen_at = [ time(seen_at) || Time.current, Time.current ].min
    end

    def call
      return failure("Unknown agent. It is one of: #{Task::AGENTS.to_sentence}.") unless @agent.in?(Task::AGENTS)

      record_days
      record_limits
      success
    end

    private

    # One statement, and the unique index decides between a new row and the
    # one already there.
    def record_days
      rows = @days.filter_map { |day| usage(day) }.uniq { |row| row[:day] }
      return if rows.empty? || @external_id.empty?

      @membership.agent_usages.upsert_all(rows, unique_by: %i[membership_id agent external_id day])
    end

    def usage(day)
      date = date(day[:day])
      # A day ahead is a machine east of us. Further than that is not a day.
      return if date.nil? || date > Date.current + 1

      { team_id: @membership.team_id, agent: @agent, external_id: @external_id, day: date,
        input_tokens: tokens(day[:input_tokens]), cached_tokens: tokens(day[:cached_tokens]),
        output_tokens: tokens(day[:output_tokens]) }
    end

    def record_limits
      @limits.each do |limit|
        window = limit[:window_minutes].to_i
        used = Float(limit[:used_percent], exception: false)
        next unless window.positive? && used

        keep(window, used_percent: used.clamp(0, 100), resets_at: time(limit[:resets_at]), plan: @plan, reported_at: @seen_at)
      end
    end

    # Somebody with two machines has two hooks reporting on the one plan. The
    # later reading wins, whichever arrives last.
    def keep(window, attributes)
      limit = @membership.agent_limits.create_or_find_by!(agent: @agent, window_minutes: window) do |fresh|
        fresh.assign_attributes(team: @membership.team, **attributes)
      end

      limit.update!(attributes) unless limit.reported_at > @seen_at
    end

    def tokens(value) = value.to_i.clamp(0, MOST_TOKENS)

    def date(value)
      Date.iso8601(value.to_s)
    rescue Date::Error
      nil
    end

    # Seconds since 1970, as Codex gives a reset, or a written time. A count
    # too big to be seconds is milliseconds.
    def time(value)
      return if value.blank?
      return Time.zone.iso8601(value.to_s) unless value.to_s.match?(/\A\d+(\.\d+)?\z/)

      seconds = value.to_f
      Time.zone.at(seconds > 100_000_000_000 ? seconds / 1000 : seconds)
    rescue ArgumentError
      nil
    end
  end
end
