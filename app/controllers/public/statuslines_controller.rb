# frozen_string_literal: true

module Public
  # The status line script that tells the hook how much of a Claude plan is
  # used, for the connection page's install command to curl. Public for the
  # same reason as the hook: curl has no session, and the file holds no
  # secrets.
  class StatuslinesController < BaseController
    def show
      send_file Rails.root.join("script/agent-statusline"), type: "text/plain; charset=utf-8", disposition: "inline"
    end
  end
end
