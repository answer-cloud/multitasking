# frozen_string_literal: true

# What happens when somebody who is not signed in asks for a page.
#
# A browser is sent to the sign-in form, as Devise has always done. The iOS
# app is told 401 instead, and puts its own sign-in screen up in answer.
#
# The app cannot be sent there. The first page each of its tabs loads is an
# ordinary web view load, and a web view follows a redirect without telling
# anybody: the sign-in form would simply appear under the tab bar, as if it
# were the To do list. A 401 is something the app hears.
#
# Only for a page, so only for a GET. A form sent after the session ran out
# is redirected like a browser's, because Turbo follows that one itself and
# tells the app where it landed.
class AuthenticationFailure < Devise::FailureApp
  def respond
    return http_auth if native_app? && request.get? && !warden_options[:recall]

    super
  end

  private

  # The same test as turbo-rails' `hotwire_native_app?`, which lives in a
  # controller concern this Metal endpoint does not have.
  def native_app? = request.user_agent.to_s.match?(/(Turbo|Hotwire) Native/)
end
