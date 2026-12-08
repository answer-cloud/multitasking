# frozen_string_literal: true

module Oauth
  # Where an app introduces itself before it sends anybody to sign in (dynamic
  # client registration, RFC 7591). Claude, ChatGPT, Codex and Antigravity all
  # do this by themselves, which is why connecting takes nothing but one
  # address.
  #
  # Open to anybody, so registering earns nothing: a client can only ask a
  # signed-in person for permission, on a page that says where the answer goes.
  class ClientsController < ActionController::API
    rate_limit to: 20, within: 1.minute, by: -> { request.remote_ip }

    def create
      client = OauthClient.new(name: params[:client_name].presence || "An app", redirect_uris: redirect_uris)

      if client.save
        render json: registration(client), status: :created
      else
        render json: { error: "invalid_redirect_uri", error_description: client.errors.full_messages.to_sentence },
               status: :bad_request
      end
    end

    private

    # One more than the model allows, so too many is refused rather than trimmed.
    def redirect_uris
      uris = params[:redirect_uris]
      uris.is_a?(Array) ? uris.first(11).map(&:to_s) : []
    end

    def registration(client)
      {
        client_id: client.client_id,
        client_id_issued_at: client.created_at.to_i,
        client_name: client.name,
        redirect_uris: client.redirect_uris,
        grant_types: %w[authorization_code refresh_token],
        response_types: [ "code" ],
        token_endpoint_auth_method: "none"
      }
    end
  end
end
