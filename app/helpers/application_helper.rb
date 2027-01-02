# frozen_string_literal: true

module ApplicationHelper
  # The product's display name. Set it once in config/application.rb (or with
  # the APP_NAME environment variable); never write it into a template.
  def app_name = Rails.configuration.x.app_name
  def app_description = Rails.configuration.x.app_description

  # Sign in with Google is on when a Google OAuth client is configured and off
  # otherwise; the button is the only thing that asks.
  #
  # Off in the iOS app whatever is configured. Google refuses to sign anybody
  # in from a web view inside an app, so the button there would lead to an
  # error page of Google's — do not take this out without giving the app a
  # way to sign in through the system browser first.
  def google_sign_in_enabled?
    Rails.configuration.x.google_client_id.present? && !hotwire_native_app?
  end

  # Maps a subscription status to a badge variant, so status colour is decided
  # in one place rather than in each view that happens to render one.
  def subscription_badge(subscription)
    return tag.span("No subscription", class: "badge badge--quiet") if subscription.nil?

    variant =
      case subscription.status
      when "active", "trialing" then "positive"
      when "past_due", "unpaid", "paused" then "caution"
      when "canceled", "incomplete_expired" then "critical"
      else "quiet"
      end

    tag.span(subscription.status_label, class: "badge badge--#{variant}")
  end

  def role_badge(membership)
    variant = membership.owner? ? "accent" : "quiet"
    tag.span(membership.role_label, class: "badge badge--#{variant}")
  end

  # Short, unambiguous timestamps. Absolute rather than "3 days ago", because
  # support and billing questions need the actual date.
  def short_date(time)
    return "—" if time.blank?

    tag.time(time.to_date.to_fs(:long), datetime: time.iso8601, title: time.iso8601)
  end

  def short_datetime(time)
    return "—" if time.blank?

    tag.time(time.strftime("%-d %b %Y, %H:%M"), datetime: time.iso8601)
  end

  # The record to ask a billing policy about, for a team that may not have a
  # subscription yet.
  #
  # Built with team_id rather than team: assigning the association would push
  # this unsaved placeholder into the team's has_one cache via inverse_of, and
  # a later read of team.subscription would return the blank record.
  def billing_subject_for(team)
    team.subscription || Subscription.new(team_id: team.id)
  end

  # Whether a page shows the way to billing. The policy says who may see it;
  # this adds where. Nothing is sold inside the iOS app — Apple lets an app go
  # with a service paid for on the web only while the app itself takes no
  # money — so there the link is left out for everybody.
  def billing_link?(team)
    policy(billing_subject_for(team)).show? && !hotwire_native_app?
  end

  # A rich text field, sanitised on the way out. The one way editor HTML reaches
  # a template — see RichText.
  def rich_text(html) = RichText.render(html)

  def page_title(title, description: nil, eyebrow: nil, &actions)
    render "shared/page_header", title: title, description: description, eyebrow: eyebrow, actions: actions
  end
end
