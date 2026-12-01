# frozen_string_literal: true

module Oauth
  # The two documents an app reads to work out how to sign somebody in, given
  # only the address of McpController: who vouches for that address (RFC 9728),
  # and where that authority's doors are (RFC 8414). Both are us.
  #
  # Built from the request, so they are right behind a tunnel in development
  # and on the real host in production with nothing to configure.
  class MetadataController < ActionController::API
    def protected_resource
      render json: { resource: mcp_url, authorization_servers: [ request.base_url ], bearer_methods_supported: [ "header" ] }
    end

    # S256 only, and no client secrets: every app here is a public client,
    # and PKCE is what stands in for the secret.
    def authorization_server
      render json: {
        issuer: request.base_url,
        authorization_endpoint: oauth_authorize_url,
        token_endpoint: oauth_token_url,
        registration_endpoint: oauth_register_url,
        response_types_supported: [ "code" ],
        grant_types_supported: %w[authorization_code refresh_token],
        code_challenge_methods_supported: [ "S256" ],
        token_endpoint_auth_methods_supported: [ "none" ]
      }
    end
  end
end
