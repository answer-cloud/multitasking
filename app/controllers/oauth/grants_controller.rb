# frozen_string_literal: true

module Oauth
  # Disconnecting an app, from the connections page. Its tokens stop working
  # at once, because the row they are checked against is gone.
  class GrantsController < ApplicationController
    skip_team_requirement!

    before_action :block_while_impersonating!

    def destroy
      skip_authorization
      scoped_grants.find(params[:id]).destroy!

      redirect_to connection_path, notice: "App disconnected.", status: :see_other
    end

    private

    # The one line that matters: your own, so anybody else's is not found.
    def scoped_grants = Current.user.oauth_grants
  end
end
