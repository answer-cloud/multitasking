# frozen_string_literal: true

module Oauth
  # The page that asks "let this app read what you got done?", and the answer.
  #
  # An app sends the person's browser here. Signed out, Devise sends them to
  # sign in and back again. Allowed, they go back to the app with a one-time
  # code; refused, with an error. Not team-scoped: the grant is the person's
  # own, like their account. See OauthGrant.
  #
  # An address we do not know is never redirected to. A client we cannot find,
  # or a return address it did not register, gets an error page here — sending
  # the browser on would make this an open redirect with our name on it.
  class AuthorizationsController < ApplicationController
    skip_team_requirement!

    # Letting an app into somebody's account is not something support staff
    # do for them.
    before_action :block_while_impersonating!
    before_action :set_client
    before_action :require_pkce

    def new
      skip_authorization
    end

    def create
      skip_authorization
      return redirect_to(callback(error: "access_denied"), allow_other_host: true) unless params[:decision] == "allow"

      Current.user.oauth_grants.abandoned.delete_all
      grant = Current.user.oauth_grants.create!(oauth_client: @client, redirect_uri: @redirect_uri,
                                                code_challenge: params[:code_challenge].to_s)

      redirect_to callback(code: grant.issue_code), allow_other_host: true
    end

    private

    def set_client
      @client = OauthClient.find_by(client_id: params[:client_id].to_s)
      @redirect_uri = @client&.registered(params[:redirect_uri])
      return if @redirect_uri

      skip_authorization
      render :unknown, status: :bad_request
    end

    # Only the code flow, and only with a hashed PKCE challenge. Anything else
    # goes back to the app as its mistake to fix.
    def require_pkce
      return if params[:response_type] == "code" && params[:code_challenge].present? && params[:code_challenge_method] == "S256"

      skip_authorization
      redirect_to callback(error: "invalid_request"), allow_other_host: true
    end

    # The registered address, with our answer and the app's own `state` added.
    # The address comes from the client's record, never from the request.
    def callback(**answer)
      uri = URI.parse(@redirect_uri)
      query = Rack::Utils.parse_query(uri.query).merge(answer.stringify_keys)
      query["state"] = params[:state].to_s if params[:state].present?
      uri.query = query.to_query
      uri.to_s
    end
  end
end
