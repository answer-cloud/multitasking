# frozen_string_literal: true

module UsageHelper
  # 1.23M, 278K, 950: a count of tokens short enough to compare down a column.
  def token_count(tokens)
    return "—" if tokens.to_i.zero?

    number_to_human(tokens, units: { thousand: "K", million: "M", billion: "B" }, precision: 3, format: "%n%u")
  end

  # A bar as full as the allowance is used, with the number beside it so the
  # colour is never the only thing saying it is nearly gone.
  def usage_meter(limit)
    used = limit.used.round
    state = "meter--critical" if used >= 95
    state ||= "meter--caution" if used >= 80

    safe_join([
      tag.span(class: [ "meter", state ], style: "--used: #{used}", "aria-hidden": true),
      tag.span("#{used}% used", class: "numeric")
    ], " ")
  end

  # "5 hours", "7 days": a window as its agent counts it.
  def window_name(limit)
    hours = limit.window_minutes / 60

    (hours % 24).zero? ? pluralize(hours / 24, "day") : pluralize(hours, "hour")
  end

  # How long ago the agent last said anything: about its limits, or, for one
  # that reports none, the last time its token count moved.
  def reported(limits, counted)
    latest = limits.map(&:reported_at).max || counted
    return "—" if latest.nil?

    tag.time("#{time_ago_in_words(latest)} ago", datetime: latest.iso8601, title: latest.iso8601)
  end

  # When the window starts again, or that it already has.
  def resets(limit)
    return "—" if limit.resets_at.blank?
    return tag.span("Reset #{time_ago_in_words(limit.resets_at)} ago", class: "quiet") if limit.lapsed?

    safe_join([ "in #{distance_of_time_in_words_to_now(limit.resets_at)}", tag.span(short_datetime(limit.resets_at), class: "table__secondary") ])
  end
end
