# frozen_string_literal: true

module Public
  class PagesController < BaseController
    # The home page is the one screen dressed like answer.cloud, with its own
    # navigation and footer. Terms and privacy stay in the app's layout.
    layout "marketing", only: :home

    # The iOS app has no use for a page that sells it: signed out, its front
    # door is the sign-in form.
    def home
      return redirect_to dashboard_path if user_signed_in?

      redirect_to new_user_session_path if hotwire_native_app?
    end

    def terms; end

    def privacy; end
  end
end
