# frozen_string_literal: true

module Inbox
  # What every door into the inbox shares: no session and no CSRF, and a
  # caller that proves who it is with a person's inbox token, sent as a
  # bearer token — never in the URL, where it would end up in server logs and
  # browser history. The token is a membership's, so it says both which team
  # is written to and whose the thing written is.
  class BaseController < ActionController::API
    include ActionController::HttpAuthentication::Token::ControllerMethods

    before_action :set_membership

    private

    # The one lookup here that does not start from a team: the token is what
    # says which team this is.
    def set_membership
      @membership = authenticate_with_http_token { |token, _| Membership.find_by(inbox_token: token) if token.present? }
      return head :unauthorized if @membership.nil?

      @team = @membership.team
    end
  end
end
