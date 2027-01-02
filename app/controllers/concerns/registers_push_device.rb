# frozen_string_literal: true

# Keeps the phone somebody is signed in on ready for a notification. The iOS
# app leaves its push token in a cookie — see PushDevice for why a cookie — and
# this claims it for whoever is signed in.
#
# It runs on every request the app makes and writes on almost none of them:
# the session remembers the cookie it last claimed, so the table is touched
# when somebody signs in or Apple issues a new token, and not otherwise.
module RegistersPushDevice
  extend ActiveSupport::Concern

  included do
    before_action :register_push_device
  end

  private

  # Never while impersonating: the phone is the admin's, and the notifications
  # would be the other person's.
  def register_push_device
    return unless hotwire_native_app? && Current.user && !Current.impersonating?

    cookie = cookies[PushDevice::COOKIE].to_s
    return if cookie.empty? || session[:push_device] == cookie

    session[:push_device] = cookie if PushDevice.claim(cookie, user: Current.user)
  end
end
