# frozen_string_literal: true

# Runs each request in the browser's own time zone, so "today", the greeting
# and the time a task went in the jar match the clock on the wall. The layout
# writes the zone into a cookie; an unknown or missing one falls back to UTC.
#
# The zone is also kept on the person, for the counts pushed to their screen
# from outside a request, like an agent's ping (Task#broadcast_arrival). Not
# while an admin is impersonating: that is the admin's clock, not theirs.
module SetsTimeZone
  extend ActiveSupport::Concern

  included do
    around_action :use_browser_time_zone
  end

  private

  def use_browser_time_zone(&)
    zone = ActiveSupport::TimeZone[cookies[:time_zone].to_s]
    Time.use_zone(zone || Time.zone_default, &)
    remember_time_zone(zone)
  end

  # After the action, once Current.user is known. A write only when it moved.
  def remember_time_zone(zone)
    user = Current.user
    return if zone.nil? || user.nil? || Current.impersonating? || user.time_zone == zone.name

    user.update_column(:time_zone, zone.name)
  end
end
