# frozen_string_literal: true

module Oauth
  # Where an app trades a code for tokens, and an old refresh token for new
  # ones. No session and no client secret: the code, and the PKCE verifier that
  # goes with it, are the proof. See OauthGrant.
  class TokensController < ActionController::API
    rate_limit to: 60, within: 1.minute, by: -> { request.remote_ip }

    def create
      # Tokens must never sit in a cache between us and the app.
      response.headers["Cache-Control"] = "no-store"

      client = OauthClient.find_by(client_id: params[:client_id].to_s)
      return refuse("invalid_client", status: :unauthorized) if client.nil?
      return refuse("unsupported_grant_type") unless params[:grant_type].in?(%w[authorization_code refresh_token])

      tokens = issue(client)
      tokens ? render(json: tokens) : refuse("invalid_grant")
    end

    private

    def issue(client)
      if params[:grant_type] == "refresh_token"
        OauthGrant.refresh(token: params[:refresh_token], client: client)
      else
        OauthGrant.redeem(code: params[:code], client: client, redirect_uri: params[:redirect_uri], verifier: params[:code_verifier])
      end
    end

    def refuse(error, status: :bad_request) = render(json: { error: error }, status: status)
  end
end
