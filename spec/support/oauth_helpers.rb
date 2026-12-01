# frozen_string_literal: true

module OauthHelpers
  # A PKCE pair: the app keeps the verifier and sends only its hash at first.
  VERIFIER = "a-verifier-only-the-app-knows-0123456789-abcdefghij"
  CHALLENGE = Base64.urlsafe_encode64(OpenSSL::Digest::SHA256.digest(VERIFIER), padding: false)

  # A connected app's bearer header, as if the person had already said yes.
  def connected_as(user, client: create(:oauth_client))
    tokens = create(:oauth_grant, user: user, oauth_client: client).issue_tokens
    { "Authorization" => "Bearer #{tokens[:access_token]}" }
  end
end

RSpec.configure do |config|
  config.include OauthHelpers, type: :request
end
