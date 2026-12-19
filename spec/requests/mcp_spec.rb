# frozen_string_literal: true

require "rails_helper"

RSpec.describe "MCP: asking what you got done, and adding tasks" do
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

    it "lists its two tools, marking only the one that reads as read-only" do
      rpc("tools/list")

      tools = response.parsed_body.dig("result", "tools").index_by { |tool| tool["name"] }
      expect(tools.keys).to eq(%w[what_i_did add_task])
      expect(tools["what_i_did"].dig("annotations", "readOnlyHint")).to be(true)
      expect(tools["add_task"].dig("annotations", "readOnlyHint")).to be(false)
      expect(tools["add_task"].dig("inputSchema", "required")).to eq([ "title" ])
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

  describe "adding a task" do
    def add(arguments) = rpc("tools/call", { name: "add_task", arguments: arguments })

    def failed? = response.parsed_body.dig("result", "isError")

    it "puts it on the person's own list, marked with the app it came from" do
      chatgpt = connected_as(member, client: create(:oauth_client, name: "ChatGPT"))

      rpc("tools/call", { name: "add_task", arguments: { title: "Reply to Sam", notes: "About the invoice.", url: "https://example.com/1" } },
          with: chatgpt)

      task = tenant.team.tasks.last
      expect(task).to have_attributes(title: "Reply to Sam", notes: "About the invoice.", url: "https://example.com/1",
                                      assignee: member, created_by: member, source: "chatgpt", completed_at: nil)
      expect(failed?).to be(false)
      expect(said).to eq("Added “Reply to Sam” to your list in #{tenant.team.name}.")
    end

    it "labels a task from Claude as Claude's, and one from an app it does not know as an assistant's" do
      add(title: "From Claude")
      expect(tenant.team.tasks.last.source).to eq("claude")

      helper = connected_as(member, client: create(:oauth_client, name: "Some Helper"))
      rpc("tools/call", { name: "add_task", arguments: { title: "From a helper" } }, with: helper)
      expect(tenant.team.tasks.last.source).to eq("assistant")
    end

    it "puts it on a colleague's list, and files it under a project" do
      create(:project, team: tenant.team, name: "Storefront")

      add(title: "Check the navbar", assignee: tenant.owner.name, project: "storefront")

      task = tenant.team.tasks.last
      expect(task.assignee).to eq(tenant.owner)
      expect(task.project.name).to eq("Storefront")
      expect(said).to include("#{tenant.owner.name}’s list", "under Storefront")
    end

    it "refuses a name that picks out nobody, and says who there is" do
      expect { add(title: "Check the navbar", assignee: "Nobody Atall") }.not_to change(Task, :count)

      expect(failed?).to be(true)
      expect(said).to include("Nobody on #{tenant.team.name}", tenant.owner.name)
    end

    it "refuses a project it does not know, and a title that is blank" do
      expect { add(title: "Check the navbar", project: "Nope") }.not_to change(Task, :count)
      expect(failed?).to be(true)

      expect { add(title: "  ") }.not_to change(Task, :count)
      expect(failed?).to be(true)
    end

    it "refuses a link that is not a web link" do
      expect { add(title: "Click me", url: "javascript:alert(1)") }.not_to change(Task, :count)

      expect(failed?).to be(true)
    end

    it "goes to the team named, or else the one the person last had open" do
      other = create_tenant
      create(:membership, user: member, team: other.team, role: :member)
      member.update!(last_team: other.team)

      add(title: "To the last one")
      expect(other.team.tasks.last.title).to eq("To the last one")

      add(title: "To the named one", team: tenant.team.name.upcase)
      expect(tenant.team.tasks.last.title).to eq("To the named one")
    end

    it "never adds to a team the person is not on, or names one" do
      other = create_tenant

      expect { add(title: "Sneaky", team: other.team.name) }.not_to change(Task, :count)

      expect(failed?).to be(true)
      expect(said).to include("Their teams are: #{tenant.team.name}.")
    end

    it "never assigns to somebody on another team" do
      other = create_tenant

      expect { add(title: "Sneaky", assignee: other.member.email) }.not_to change(Task, :count)
    end

    it "never files under a project kept to admins, for a member" do
      create(:project, team: tenant.team, name: "Layoffs", admin_only: true)

      expect { add(title: "Draft it", project: "Layoffs") }.not_to change(Task, :count)

      expect(said).not_to include("Its projects are: Layoffs")
    end

    it "lets an admin give it to somebody invited who has not joined yet" do
      invitation = create(:team_invitation, team: tenant.team, email: "pat@example.com")

      rpc("tools/call", { name: "add_task", arguments: { title: "Welcome pack", assignee: "pat@example.com" } },
          with: connected_as(tenant.owner))

      expect(tenant.team.tasks.last.invitation).to eq(invitation)
      expect(said).to include("pat@example.com’s list", "It is theirs when they accept.")
    end

    it "does not let a member reach an invitation" do
      create(:team_invitation, team: tenant.team, email: "pat@example.com")

      expect { add(title: "Welcome pack", assignee: "pat@example.com") }.not_to change(Task, :count)
    end
  end
end
