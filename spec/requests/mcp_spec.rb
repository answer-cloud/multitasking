# frozen_string_literal: true

require "rails_helper"

RSpec.describe "MCP: asking what you got done" do
  include ActiveSupport::Testing::TimeHelpers

  let(:tenant) { create_tenant }
  let(:member) { tenant.member }
  let(:headers) { connected_as(member) }

  def rpc(method, params = nil, with: headers, id: 1)
    post mcp_path, params: { jsonrpc: "2.0", id: id, method: method, params: params }.compact, headers: with, as: :json
  end

  def ask(arguments = {}) = rpc("tools/call", { name: "what_i_did", arguments: arguments })

  def said = response.parsed_body.dig("result", "content", 0, "text")

  def finish(title, at: Time.current, **attributes)
    create(:task, title: title, team: tenant.team, assignee: member, completed_at: at, **attributes)
  end

  describe "authentication" do
    it "refuses a caller with no token, and says where to send the person to sign in" do
      rpc("tools/list", with: {})

      expect(response).to have_http_status(:unauthorized)
      expect(response.headers["WWW-Authenticate"]).to include(%(resource_metadata="#{oauth_protected_resource_url}"))
    end

    it "refuses a token that has run out" do
      headers

      travel_to(2.hours.from_now) { rpc("tools/list") }

      expect(response).to have_http_status(:unauthorized)
    end

    # The inbox token is a different kind of secret: it sits in hook config
    # files and is promised to do nothing but add tasks.
    it "refuses an inbox token, which may only add tasks" do
      rpc("tools/list", with: { "Authorization" => "Bearer #{member.membership_for(tenant.team).inbox_token}" })

      expect(response).to have_http_status(:unauthorized)
    end

    it "stops answering the moment the app is disconnected" do
      headers
      member.oauth_grants.destroy_all

      ask

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "the protocol" do
    it "shakes hands in the version the client asked for, offering tools" do
      rpc("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "spec", version: "1" } })

      result = response.parsed_body["result"]
      expect(response.parsed_body["id"]).to eq(1)
      expect(result["protocolVersion"]).to eq("2025-06-18")
      expect(result["capabilities"]).to have_key("tools")
    end

    it "offers its newest version to a client asking for one it does not know" do
      rpc("initialize", { protocolVersion: "1999-01-01" })

      expect(response.parsed_body.dig("result", "protocolVersion")).to eq(McpController::VERSIONS.first)
    end

    it "accepts a notification and says nothing back" do
      post mcp_path, params: { jsonrpc: "2.0", method: "notifications/initialized" }, headers: headers, as: :json

      expect(response).to have_http_status(:accepted)
      expect(response.body).to be_empty
    end

    it "lists one tool, marked as read-only so an assistant need not ask before using it" do
      rpc("tools/list")

      tools = response.parsed_body.dig("result", "tools")
      expect(tools.pluck("name")).to eq([ "what_i_did" ])
      expect(tools.first.dig("annotations", "readOnlyHint")).to be(true)
    end

    it "says so when asked for a method or a tool it does not have" do
      rpc("resources/list")
      expect(response.parsed_body.dig("error", "code")).to eq(-32_601)

      rpc("tools/call", { name: "delete_everything" })
      expect(response.parsed_body.dig("error", "code")).to eq(-32_602)
    end

    it "offers no stream to a GET" do
      get mcp_path, headers: headers

      expect(response).to have_http_status(:method_not_allowed)
    end
  end

  describe "what I did" do
    it "lists what the person ticked off today, with its project, link and notes" do
      project = create(:project, team: tenant.team, name: "Storefront")
      finish("Review Claude: fix the navbar", project: project, source: "claude", url: "https://example.com/pr/1", notes: "Merged.")

      ask

      expect(said).to include(tenant.team.name, "[Storefront] fix the navbar", "From: Claude", "Link: https://example.com/pr/1", "Notes: Merged.")
      expect(response.parsed_body.dig("result", "isError")).to be(false)
    end

    it "lists only that day, and nothing still to do" do
      finish("Done on the day", at: Time.utc(2026, 11, 24, 15))
      finish("Done the day after", at: Time.utc(2026, 11, 25, 15))
      create(:task, title: "Still to do", team: tenant.team, assignee: member)

      ask(date: "2026-11-24")

      expect(said).to include("Done on the day")
      expect(said).not_to include("Done the day after", "Still to do")
    end

    it "lists a run of days under each day" do
      finish("Monday's", at: Time.utc(2026, 11, 23, 15))
      finish("Wednesday's", at: Time.utc(2026, 11, 25, 15))

      ask(date: "2026-11-23", end_date: "2026-11-25")

      expect(said).to match(/November 23, 2026, Monday.*Monday's.*November 25, 2026, Wednesday.*Wednesday's/m)
    end

    it "understands yesterday" do
      finish("Yesterday's", at: 1.day.ago)
      finish("Today's")

      ask(date: "yesterday")

      expect(said).to include("Yesterday's")
      expect(said).not_to include("Today's")
    end

    # There is no browser to ask, so the team's own zone decides where a day
    # starts. 03:00 UTC on the 25th is still the evening of the 24th in Chicago.
    it "cuts the day in the team's time zone, not the server's" do
      tenant.team.update!(time_zone: "Central Time (US & Canada)")
      finish("Late on the 24th in Chicago", at: Time.utc(2026, 11, 25, 3))

      ask(date: "2026-11-24")
      expect(said).to include("21:00", "Late on the 24th in Chicago")

      ask(date: "2026-11-25")
      expect(said).not_to include("Late on the 24th in Chicago")
    end

    it "says so plainly when nothing was ticked off" do
      ask(date: "2026-11-24")

      expect(said).to include("Nothing ticked off.")
    end

    it "explains a date it cannot read as the tool's answer, so the assistant can try again" do
      ask(date: "last Tuesday")

      expect(response.parsed_body.dig("result", "isError")).to be(true)
      expect(said).to include("is not a date")
    end

    it "refuses a stretch longer than a month" do
      ask(date: "2026-01-01", end_date: "2026-03-01")

      expect(response.parsed_body.dig("result", "isError")).to be(true)
    end
  end

  describe "isolation" do
    it "never lists a colleague's work, or a task on nobody's list" do
      create(:task, :done, title: "The owner's", team: tenant.team, assignee: tenant.owner)
      create(:task, :done, title: "Nobody's", team: tenant.team)

      ask

      expect(said).not_to include("The owner's", "Nobody's")
    end

    it "never lists another team's work" do
      other = create_tenant
      create(:task, :done, title: "Another team's", team: other.team, assignee: other.member)

      ask

      expect(said).not_to include("Another team's", other.team.name)
    end

    it "lists every team the person is on, each under its own name" do
      other = create_tenant
      create(:membership, user: member, team: other.team, role: :member)
      finish("Here")
      create(:task, :done, title: "There", team: other.team, assignee: member)

      ask

      expect(said).to match(/#{Regexp.escape(tenant.team.name)}.*Here.*#{Regexp.escape(other.team.name)}.*There/m)
    end

    # The grant is the person's, and unlocks nothing by itself: each team is
    # read through their membership of it, so leaving ends the app's view.
    it "stops listing a team's work once the person has left it" do
      finish("From my old team")
      member.membership_for(tenant.team).destroy!

      ask

      expect(said).not_to include("From my old team")
    end

    it "does not list a member's task once its project is kept to admins" do
      secret = create(:project, team: tenant.team, name: "Layoffs", admin_only: true)
      finish("Draft the announcement", project: secret)

      ask

      expect(said).not_to include("Draft the announcement", "Layoffs")
    end
  end
end
