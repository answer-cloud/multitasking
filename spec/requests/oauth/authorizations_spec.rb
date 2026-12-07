# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Connecting an app" do
  include ActiveSupport::Testing::TimeHelpers

  let(:tenant) { create_tenant }
  let(:member) { tenant.member }
  let(:client) { create(:oauth_client, name: "Claude", redirect_uris: [ "https://claude.example/callback" ]) }
  let(:request_params) do
    { client_id: client.client_id, redirect_uri: "https://claude.example/callback", response_type: "code",
      code_challenge: OauthHelpers::CHALLENGE, code_challenge_method: "S256", state: "xyz" }
  end

  def answer = Rack::Utils.parse_query(URI(response.location).query)

  # Says yes on the consent page and returns the code the app is sent back with.
  def allow(params = request_params)
    post oauth_authorize_path, params: params.merge(decision: "allow")
    answer["code"]
  end

  # The test environment switches the form token check off. This puts it back
  # for the one example that is about it.
  def with_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  def trade(code, **overrides)
    post oauth_token_path, params: { grant_type: "authorization_code", code: code, client_id: client.client_id,
                                     redirect_uri: "https://claude.example/callback",
                                     code_verifier: OauthHelpers::VERIFIER }.merge(overrides)
    response.parsed_body
  end

  describe "discovery" do
    it "tells an app who vouches for the MCP address, and where to register, ask and trade" do
      get oauth_protected_resource_path
      expect(response.parsed_body).to include("resource" => mcp_url, "authorization_servers" => [ "http://www.example.com" ])

      get "/.well-known/oauth-protected-resource/mcp"
      expect(response.parsed_body["resource"]).to eq(mcp_url)

      get "/.well-known/oauth-authorization-server"
      expect(response.parsed_body).to include(
        "issuer" => "http://www.example.com", "authorization_endpoint" => oauth_authorize_url,
        "token_endpoint" => oauth_token_url, "registration_endpoint" => oauth_register_url,
        "code_challenge_methods_supported" => [ "S256" ]
      )
    end
  end

  describe "registering" do
    it "lets an app introduce itself, with no secret to keep" do
      post oauth_register_path, params: { client_name: "ChatGPT", redirect_uris: [ "https://chatgpt.example/cb" ] }, as: :json

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to include("client_name" => "ChatGPT", "token_endpoint_auth_method" => "none")
      expect(response.parsed_body).not_to have_key("client_secret")
      expect(OauthClient.find_by(client_id: response.parsed_body["client_id"]).redirect_uris).to eq([ "https://chatgpt.example/cb" ])
    end

    # The two addresses Antigravity's docs say it sends people back to: one
    # for the app on your machine, one for its remote agents.
    it "accepts Antigravity's own callbacks" do
      uris = [ "https://antigravity.google/oauth-callback", "https://antigravity.google.com/oauth/callback" ]
      post oauth_register_path, params: { client_name: "Google Antigravity", redirect_uris: uris }, as: :json

      expect(response).to have_http_status(:created)
    end

    it "lets a command-line app listen on this machine" do
      post oauth_register_path, params: { redirect_uris: [ "http://localhost:53124/callback" ] }, as: :json

      expect(response).to have_http_status(:created)
    end

    it "refuses a return address that is plain http elsewhere, a custom scheme, or missing" do
      [ [ "http://evil.example/cb" ], [ "myapp://callback" ], [ "javascript:alert(1)" ], [] ].each do |uris|
        post oauth_register_path, params: { client_name: "Nope", redirect_uris: uris }, as: :json

        expect(response).to have_http_status(:bad_request)
      end
      expect(OauthClient.count).to eq(0)
    end
  end

  describe "asking" do
    it "sends a signed-out person to sign in, and back to the question afterwards" do
      get oauth_authorize_path, params: request_params
      expect(response).to redirect_to(new_user_session_path)

      post user_session_path, params: { user: { email: member.email, password: member.password } }
      expect(URI(response.location).path).to eq(oauth_authorize_path)
    end

    it "shows who is asking and, above all, where the answer goes" do
      sign_in member

      get oauth_authorize_path, params: request_params

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Claude", "claude.example", member.email)
    end

    # Sending the browser on would make this an open redirect with our name on it.
    it "never redirects to an address the client did not register, even one that only adds to a registered one" do
      sign_in member

      [ "https://evil.example/callback", "https://claude.example/callback/../evil", "https://claude.example/callback?next=evil" ].each do |uri|
        get oauth_authorize_path, params: request_params.merge(redirect_uri: uri)

        expect(response).to have_http_status(:bad_request)
        expect(response.location).to be_nil
      end
    end

    it "does not redirect for a client it has never heard of" do
      sign_in member

      get oauth_authorize_path, params: request_params.merge(client_id: "made-up")

      expect(response).to have_http_status(:bad_request)
    end

    it "sends an app that skipped PKCE, or sent the challenge unhashed, back with its mistake" do
      sign_in member

      get oauth_authorize_path, params: request_params.except(:code_challenge)
      expect(answer).to include("error" => "invalid_request", "state" => "xyz")

      post oauth_authorize_path, params: request_params.merge(code_challenge_method: "plain", decision: "allow")
      expect(answer).to include("error" => "invalid_request")
      expect(OauthGrant.count).to eq(0)
    end
  end

  describe "answering" do
    before { sign_in member }

    it "sends the person back with a code and the app's own state, and keeps only a digest of the code" do
      code = allow

      expect(URI(response.location).host).to eq("claude.example")
      expect(answer["state"]).to eq("xyz")
      expect(OauthGrant.sole.code_digest).to eq(OauthGrant.digest(code))
      expect(OauthGrant.sole.attributes.values).not_to include(code)
    end

    it "sends them back with a refusal, and grants nothing, when they cancel" do
      post oauth_authorize_path, params: request_params.merge(decision: "deny")

      expect(answer).to include("error" => "access_denied", "state" => "xyz")
      expect(OauthGrant.count).to eq(0)
    end

    it "grants nothing when the answer is forged from another site, with no form token" do
      with_forgery_protection do
        expect { post oauth_authorize_path, params: request_params.merge(decision: "allow") }
          .to raise_error(ActionController::InvalidAuthenticityToken)
      end

      expect(OauthGrant.count).to eq(0)
    end
  end

  describe "trading the code in" do
    before { sign_in member }

    it "gives tokens that open the MCP server as that person" do
      create(:task, :done, title: "Shipped it", team: tenant.team, assignee: member)

      tokens = trade(allow)

      expect(response.headers["Cache-Control"]).to include("no-store")
      expect(tokens).to include("token_type" => "Bearer", "expires_in" => 3600)
      post mcp_path, params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "what_i_did" } },
                     headers: { "Authorization" => "Bearer #{tokens['access_token']}" }, as: :json
      expect(response.parsed_body.dig("result", "content", 0, "text")).to include("Shipped it")
    end

    it "keeps only digests of the tokens" do
      tokens = trade(allow)

      expect(OauthGrant.sole.attributes.values).not_to include(tokens["access_token"], tokens["refresh_token"])
    end

    it "takes a code once: a second try gets nothing" do
      code = allow
      trade(code)

      expect(trade(code)).to eq("error" => "invalid_grant")
    end

    # Whoever lifted only the code from a redirect does not have the verifier.
    # One wrong guess ends the grant, so they cannot keep guessing either.
    it "refuses a code without the verifier it was asked for with, and the code is spent" do
      code = allow

      expect(trade(code, code_verifier: "not-the-verifier")).to eq("error" => "invalid_grant")
      expect(trade(code)).to eq("error" => "invalid_grant")
      expect(OauthGrant.count).to eq(0)
    end

    it "refuses a code that has gone stale" do
      code = allow

      travel_to(11.minutes.from_now) { expect(trade(code)).to eq("error" => "invalid_grant") }
    end

    it "refuses a code presented by a different client" do
      code = allow
      other = create(:oauth_client)

      expect(trade(code, client_id: other.client_id)).to eq("error" => "invalid_grant")
    end

    it "refuses a client it has never heard of, and a grant type it does not do" do
      expect(trade("anything", client_id: "made-up")).to eq("error" => "invalid_client")
      expect(trade("anything", grant_type: "password")).to eq("error" => "unsupported_grant_type")
    end
  end

  describe "refreshing" do
    before { sign_in member }

    def refresh(token)
      post oauth_token_path, params: { grant_type: "refresh_token", refresh_token: token, client_id: client.client_id }
      response.parsed_body
    end

    it "gives a new pair and retires the old one, both halves" do
      old = trade(allow)

      fresh = refresh(old["refresh_token"])

      expect(fresh["access_token"]).to be_present
      expect(OauthGrant.with_access_token(old["access_token"])).to be_nil
      expect(OauthGrant.with_access_token(fresh["access_token"]).user).to eq(member)
      expect(refresh(old["refresh_token"])).to eq("error" => "invalid_grant")
    end
  end

  describe "disconnecting" do
    before { sign_in member }

    it "lists the apps a person has connected, and not ones still waiting on a code" do
      trade(allow)
      create(:oauth_grant, user: member, oauth_client: create(:oauth_client, name: "Never came back"))

      get connection_path

      expect(response.body).to include(mcp_url, "Claude")
      expect(response.body).not_to include("Never came back")
    end

    it "stops the app's tokens working at once" do
      tokens = trade(allow)

      delete oauth_grant_path(OauthGrant.sole)

      expect(response).to redirect_to(connection_path)
      expect(OauthGrant.with_access_token(tokens["access_token"])).to be_nil
    end

    it "does not find somebody else's connection, and leaves it alone" do
      theirs = create(:oauth_grant, user: tenant.owner)

      delete oauth_grant_path(theirs)

      expect(response).to have_http_status(:not_found)
      expect(OauthGrant.exists?(theirs.id)).to be(true)
    end
  end
end
