# frozen_string_literal: true

require "rails_helper"

RSpec.describe "A name the app used to live at" do
  let(:current) { Rails.configuration.x.app_host }

  before do
    allow(Rails.configuration.x).to receive(:former_hosts).and_return([ "old.example.com" ])
    host! "old.example.com"
  end

  describe "a page" do
    it "is sent to the same page under the current name, query and all" do
      get terms_path(ref: "email")

      expect(response).to have_http_status(:moved_permanently)
      expect(response.location).to eq("http://#{current}/terms?ref=email")
    end

    # Before the sign-in check: a session cookie belongs to one host, so
    # signing in under the old name would leave them signed out under the new.
    it "is sent on before anybody is asked to sign in" do
      get dashboard_path

      expect(response.location).to eq("http://#{current}/dashboard")
    end

    it "is served as usual under the current name" do
      host! "www.example.com"

      get terms_path

      expect(response).to have_http_status(:ok)
    end

    it "is served as usual under a name that was never ours" do
      host! "stranger.example.com"

      get terms_path

      expect(response).to have_http_status(:ok)
    end
  end

  describe "a form sent from a page that was open during the move" do
    # A redirect would drop what they typed. They are answered here instead.
    it "is answered in place, never redirected" do
      post user_session_path, params: { user: { email: "nobody@example.com", password: "wrong" } }

      expect(response).not_to have_http_status(:moved_permanently)
    end
  end

  describe "a hook installed under the old name" do
    let(:tenant) { create_tenant }
    let(:membership) { tenant.member.membership_for(tenant.team) }

    # The hook does not follow redirects. Moving it would silently stop tasks
    # arriving from every machine it is installed on.
    it "still puts a task on the list" do
      post inbox_tasks_path, params: { title: "From an old hook" },
                             headers: { "Authorization" => "Bearer #{membership.inbox_token}" }, as: :json

      expect(response).to have_http_status(:created)
      expect(tenant.team.tasks.pluck(:title)).to eq([ "From an old hook" ])
    end
  end

  describe "a connector added under the old name" do
    # It checks that the address it was given is the one these documents name,
    # so they must describe the old name when asked there, not send it away.
    it "still finds the documents that describe that address" do
      get oauth_protected_resource_path

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["resource"]).to eq("http://old.example.com/mcp")
    end

    it "is still told where to sign in, at the address it knows" do
      post mcp_path, params: { jsonrpc: "2.0", id: 1, method: "tools/list" }, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(response.headers["WWW-Authenticate"]).to include("http://old.example.com/")
    end
  end
end
