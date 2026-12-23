# frozen_string_literal: true

module Public
  class PagesController < BaseController
    # The home page is the one screen dressed like answer.cloud, with its own
    # navigation and footer. Terms and privacy stay in the app's layout.
    layout "marketing", only: :home

    def home
      redirect_to dashboard_path if user_signed_in?
    end

    def terms; end

    def privacy; end
  end
end
