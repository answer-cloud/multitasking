# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Tasks" do
  include ActiveSupport::Testing::TimeHelpers

  describe "cross-team isolation" do
    it_behaves_like "a tenant-isolated resource" do
      let(:factory) { :task }
      let(:member_path) { ->(record) { task_path(record) } }
      let(:collection_path) { tasks_path }
      let(:update_params) { { task: { title: "Hijacked" } } }
    end

    # The shared example only checks listing for records with a `name`. Tasks
    # have a title, so both lists are checked here by hand.
    it "never shows another team's tasks on the dashboard or in the done pile" do
      mine = create_tenant
      theirs = create_tenant
      create(:task, team: theirs.team, title: "Their open secret")
      create(:task, :done, team: theirs.team, title: "Their finished secret")

      sign_in mine.owner

      get dashboard_path
      expect(response.body).not_to include("Their open secret")
      expect(response.body).not_to include("Their finished secret")

      get tasks_path
      expect(response.body).not_to include("Their finished secret")
    end
  end

  describe "saving a browser tab" do
    let(:tenant) { create_tenant }

    before { sign_in tenant.member }

    it "fills the form in from the bookmarklet without adding anything" do
      expect {
        get new_task_path, params: { title: "  Pricing \n page ", url: "https://example.com/pricing" }
      }.not_to change(Task, :count)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(%(value="Pricing page"))
      expect(response.body).to include(%(value="https://example.com/pricing"))
      expect(response.body).to include(%(value="tab"))
    end

    it "uses the address as the title when the page has none" do
      get new_task_path, params: { url: "https://example.com/untitled" }

      title = Nokogiri::HTML(response.body).at_css("#task_title")
      expect(title["value"]).to eq("https://example.com/untitled")
    end

    it "sends a signed-out person to sign in first" do
      sign_out tenant.member

      get new_task_path, params: { title: "Later" }

      expect(response).to redirect_to(new_user_session_path)
    end

    it "saves the tab as a task and goes to the list" do
      post tasks_path(format: :html),
        params: { task: { title: "Pricing page", url: "https://example.com/pricing", source: "tab" } }

      task = tenant.team.tasks.find_by!(title: "Pricing page")
      expect(task.source).to eq("tab")
      expect(task.url).to eq("https://example.com/pricing")
      expect(response).to redirect_to(dashboard_path)
    end
  end

  describe "quick add" do
    let(:tenant) { create_tenant }

    before { sign_in tenant.member }

    it "assigns the task to the active team, never to a team from params" do
      other = create_tenant

      # Even if a team_id is smuggled in, the task belongs to the active team:
      # it is built from current_team.tasks and team_id is not permitted.
      post tasks_path, params: { task: { title: "Smuggled", team_id: other.team.id } }

      expect(Task.find_by(title: "Smuggled").team).to eq(tenant.team)
    end

    it "records who added it" do
      post tasks_path, params: { task: { title: "Attributed" } }

      expect(Task.find_by(title: "Attributed").created_by).to eq(tenant.member)
    end

    it "keeps a spoken task marked as spoken" do
      post tasks_path, params: { task: { title: "Said aloud", source: "voice" } }

      expect(Task.find_by(title: "Said aloud").source).to eq("voice")
    end

    # Only hooks with the inbox token may claim to be Claude or Codex; a form
    # post that says so is just someone typing.
    it "refuses to let the form claim an agent as the source" do
      post tasks_path, params: { task: { title: "Pretend agent", source: "claude" } }

      expect(Task.find_by(title: "Pretend agent").source).to eq("typed")
    end

    describe "starting with a project's name" do
      let!(:project) { create(:project, team: tenant.team, name: "Acme") }

      it "files the task under that project and drops the name from the title" do
        post tasks_path, params: { task: { title: "acme: send the invoice" } }

        task = Task.find_by(title: "send the invoice")
        expect(task.project).to eq(project)
      end

      it "works for a spoken task too" do
        post tasks_path, params: { task: { title: "Acme call Sam", source: "voice" } }

        expect(Task.find_by(title: "call Sam").project).to eq(project)
      end

      it "matches a hyphenated word to a name with spaces" do
        suite = create(:project, team: tenant.team, name: "Slater Suite")
        post tasks_path, params: { task: { title: "slater-suite fix the search" } }

        expect(Task.find_by(title: "fix the search").project).to eq(suite)
      end

      it "matches a name spoken as separate words" do
        suite = create(:project, team: tenant.team, name: "slater-suite")
        post tasks_path, params: { task: { title: "Slater Suite fix the search", source: "voice" } }

        expect(Task.find_by(title: "fix the search").project).to eq(suite)
      end

      it "prefers the longest name that fits" do
        create(:project, team: tenant.team, name: "Slater")
        suite = create(:project, team: tenant.team, name: "Slater Suite")
        post tasks_path, params: { task: { title: "slater suite, ship it" } }

        expect(Task.find_by(title: "ship it").project).to eq(suite)
      end

      it "matches any of a project's other names" do
        suite = create(:project, team: tenant.team, name: "slater-suite", aliases: [ "Slater", "Slater Sweet" ])
        post tasks_path, params: { task: { title: "Slater Sweet fix the search", source: "voice" } }
        post tasks_path, params: { task: { title: "slater: ship it" } }

        expect(Task.find_by(title: "fix the search").project).to eq(suite)
        expect(Task.find_by(title: "ship it").project).to eq(suite)
      end

      it "matches a project named after a folder" do
        app = create(:project, team: tenant.team, name: "rails_app")
        post tasks_path, params: { task: { title: "rails-app bump gems" } }

        expect(Task.find_by(title: "bump gems").project).to eq(app)
      end

      it "leaves a title that is only the project's name alone" do
        post tasks_path, params: { task: { title: "Acme" } }

        expect(Task.find_by(title: "Acme").project).to be_nil
      end

      it "leaves a saved tab's title alone" do
        post tasks_path, params: { task: { title: "Acme pricing page", source: "tab" } }

        expect(Task.find_by(title: "Acme pricing page").project).to be_nil
      end

      it "keeps a project chosen by hand" do
        other = create(:project, team: tenant.team, name: "Beta")
        post tasks_path, params: { task: { title: "Acme handover", project_id: other.id } }

        expect(Task.find_by(title: "Acme handover").project).to eq(other)
      end

      it "never matches another team's project" do
        create(:project, team: create_tenant.team, name: "Globex")
        post tasks_path, params: { task: { title: "Globex merger" } }

        expect(Task.find_by(title: "Globex merger").project).to be_nil
      end
    end

    it "prepends the new task to the list as a Turbo Stream" do
      post tasks_path, params: { task: { title: "Streamed" } }, as: :turbo_stream

      expect(response.media_type).to eq(Mime[:turbo_stream])
      expect(response.body).to include(%(action="prepend" target="tasks"))
      expect(response.body).to include("Streamed")
    end

    describe "pasting a Slack message link" do
      let(:link) { "https://acme.slack.com/archives/C1/p1712000100000200?thread_ts=1712000000.000100&cid=C1" }

      def message_says(text)
        slack_answers("conversations.history", messages: [])
        replies = slack_answers("conversations.replies", messages: [ { ts: "1712000000.000100", text: "Parent" },
                                                                    { ts: "1712000100.000200", text: text } ])
        slack_answers("chat.getPermalink", permalink: link)
        replies
      end

      it "adds the message itself, read through the person's own Slack" do
        create(:slack_connection, team: tenant.team, user: tenant.member)
        replies = message_says("Send Sam the contract")

        post tasks_path, params: { task: { title: link } }, as: :turbo_stream

        task = tenant.team.tasks.sole
        expect(task).to have_attributes(title: "Send Sam the contract", source: "slack", external_id: "C1-1712000100.000200",
                                        url: link, created_by: tenant.member)
        expect(replies.with(body: hash_including("ts" => "1712000000.000100"))).to have_been_requested
        expect(response.body).to include("Send Sam the contract")
      end

      it "changes nothing when the same link is pasted twice" do
        create(:slack_connection, team: tenant.team, user: tenant.member)
        message_says("Send Sam the contract")

        2.times { post tasks_path, params: { task: { title: link } }, as: :turbo_stream }

        expect(tenant.team.tasks.count).to eq(1)
      end

      it "files the message under a project named before the link" do
        create(:slack_connection, team: tenant.team, user: tenant.member)
        project = create(:project, team: tenant.team, name: "WCH")
        message_says("Send Sam the contract")

        post tasks_path, params: { task: { title: "WCH #{link}" } }, as: :turbo_stream

        expect(tenant.team.tasks.sole).to have_attributes(title: "Send Sam the contract", source: "slack", project: project)
      end

      it "files a message already on the list when it is pasted again with a project" do
        create(:slack_connection, team: tenant.team, user: tenant.member)
        project = create(:project, team: tenant.team, name: "WCH")
        message_says("Send Sam the contract")
        post tasks_path, params: { task: { title: link } }, as: :turbo_stream

        post tasks_path, params: { task: { title: "WCH #{link}" } }, as: :turbo_stream

        expect(tenant.team.tasks.sole.project).to eq(project)
      end

      it "never files the message under another team's project" do
        create(:slack_connection, team: tenant.team, user: tenant.member)
        theirs = create(:project, team: create_tenant.team)
        message_says("Send Sam the contract")

        post tasks_path, params: { task: { title: link, project_id: theirs.id } }, as: :turbo_stream

        expect(tenant.team.tasks.sole.project).to be_nil
      end

      it "keeps the link when this person has not connected Slack" do
        create(:slack_connection, team: tenant.team, user: tenant.owner)

        post tasks_path, params: { task: { title: link } }

        expect(tenant.team.tasks.sole).to have_attributes(title: "Slack message", url: link, source: "typed")
        expect(a_request(:post, %r{slack\.com})).not_to have_been_made
      end

      it "keeps the link when Slack will not hand the message over" do
        create(:slack_connection, team: tenant.team, user: tenant.member)
        slack_answers("conversations.history", ok: false, error: "channel_not_found")

        post tasks_path, params: { task: { title: link } }

        expect(tenant.team.tasks.sole).to have_attributes(title: "Slack message", url: link)
      end

      it "treats a link inside a sentence as ordinary text" do
        post tasks_path, params: { task: { title: "Reply to #{link}" } }

        expect(tenant.team.tasks.sole.title).to eq("Reply to #{link}")
      end
    end

    it "says what went wrong without leaving the page when the title is blank" do
      post tasks_path, params: { task: { title: "" } }, as: :turbo_stream

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Title can&#39;t be blank")
    end
  end

  describe "editing" do
    let(:tenant) { create_tenant }
    let!(:task) { create(:task, team: tenant.team, assignee: tenant.member, last_activity_at: 3.days.ago) }

    before { sign_in tenant.member }

    it "counts an edit as activity, so the task is no longer quiet" do
      patch task_path(task), params: { task: { title: "Renamed" } }

      expect(task.reload.title).to eq("Renamed")
      expect(task).not_to be_quiet
    end

    it "goes back to the list after saving, where the edit was started" do
      patch task_path(task), params: { task: { title: "Renamed" } }

      expect(response).to redirect_to(dashboard_path)
    end

    it "refuses a link that is not http or https" do
      patch task_path(task), params: { task: { url: "javascript:alert(1)" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(task.reload.url).to be_nil
    end
  end

  describe "deleting" do
    let(:tenant) { create_tenant }
    let!(:task) { create(:task, team: tenant.team, assignee: tenant.member) }

    it "lets any member delete a task" do
      sign_in tenant.member

      delete task_path(task)

      expect(Task.exists?(task.id)).to be(false)
    end
  end

  describe "the done pile" do
    let(:tenant) { create_tenant }

    before { sign_in tenant.member }

    it "lists finished tasks and leaves open ones on the dashboard" do
      create(:task, :done, team: tenant.team, assignee: tenant.member, title: "Shipped it")
      create(:task, team: tenant.team, assignee: tenant.member, title: "Still going")

      get tasks_path

      expect(response.body).to include("Shipped it")
      expect(response.body).not_to include("Still going")
    end

    it "names each finished task's project, or Other" do
      create(:task, :done, team: tenant.team, assignee: tenant.member, title: "Filed",
        project: create(:project, team: tenant.team, name: "Storefront"))
      create(:task, :done, team: tenant.team, assignee: tenant.member, title: "Unfiled")

      get tasks_path

      rows = Nokogiri::HTML(response.body).css("tbody tr")
      expect(rows.to_h { |row| [ row.at_css(".table__primary").text, row.at_css(".project-tag").text ] })
        .to eq("Filed" => "Storefront", "Unfiled" => "Other")
    end

    it "searches within the team only" do
      theirs = create_tenant
      create(:task, :done, team: tenant.team, assignee: tenant.member, title: "Alpha report")
      create(:task, :done, team: theirs.team, title: "Alpha secret")

      get tasks_path, params: { q: "Alpha" }

      expect(response.body).to include("Alpha report")
      expect(response.body).not_to include("Alpha secret")
    end

    describe "by day" do
      around { |example| travel_to(Time.utc(2026, 10, 29, 12, 0)) { example.run } }

      before do
        create(:task, :done, team: tenant.team, assignee: tenant.member, title: "Done this morning", completed_at: 2.hours.ago)
        create(:task, :done, team: tenant.team, assignee: tenant.member, title: "Done yesterday", completed_at: 1.day.ago)
        create(:task, :done, team: tenant.team, assignee: tenant.member, title: "Done last week", completed_at: Time.utc(2026, 10, 22, 9, 0))
      end

      it "puts each finished task under the day it was finished" do
        get tasks_path

        headings = Nokogiri::HTML(response.body).css(".day-group__head").map { |h| h.text.squish }
        expect(headings).to eq([ "Today 1", "Yesterday 1", "Thursday 22 October 1" ])
      end

      it "shows only the day you pick" do
        get tasks_path, params: { day: "2026-10-28" }

        # The pile only: the month chart above it shows the whole month.
        pile = Nokogiri::HTML(response.body).css(".day-group").text
        expect(pile).to include("Done yesterday")
        expect(pile).not_to include("Done this morning")
        expect(pile).not_to include("Done last week")
      end

      it "offers every day with something finished in the picker, with its count" do
        get tasks_path

        options = Nokogiri::HTML(response.body).css("select#day option").map(&:text)
        expect(options).to eq([ "Every day", "Today · 1", "Yesterday · 1", "Thursday 22 October · 1" ])
      end

      it "counts agents' pings in a day, so today agrees with the masthead" do
        session = create(:task, team: tenant.team, assignee: tenant.member, source: "claude", external_id: "session-1")
        2.times { session.pings.create!(team: tenant.team) }

        get tasks_path

        page = Nokogiri::HTML(response.body)
        expect(page.at_css(".day-group__head .tally").text).to eq("3")
        expect(page.at_css(".masthead__brand .tally").text).to eq("3")
        expect(page.css("select#day option").map(&:text)).to include("Today · 3")
      end

      it "leaves a task in a project kept to admins out of both counts" do
        hidden = create(:project, team: tenant.team, admin_only: true)
        create(:task, :done, team: tenant.team, assignee: tenant.member, project: hidden, completed_at: 1.hour.ago)

        get tasks_path

        page = Nokogiri::HTML(response.body)
        expect(page.at_css(".day-group__head .tally").text).to eq("1")
        expect(page.at_css(".masthead__brand .tally").text).to eq("1")
      end

      it "says so when the picked day has nothing in it" do
        get tasks_path, params: { day: "2026-10-01" }

        expect(response.body).to include("Nothing that day")
      end

      it "shows every day when the day is not a date, rather than failing" do
        get tasks_path, params: { day: "yesterday'; drop table tasks" }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Done this morning", "Done last week")
      end

      it "never counts another team's work in a day" do
        create(:task, :done, team: create_tenant.team, completed_at: 1.day.ago)

        get tasks_path

        expect(Nokogiri::HTML(response.body).css("select#day option").map(&:text)).to include("Yesterday · 1")
      end
    end

    describe "the month chart" do
      let(:tenant) { create_tenant }
      let(:storefront) { create(:project, team: tenant.team, name: "Storefront", color: "sky") }

      around { |example| travel_to(Time.utc(2026, 11, 20, 12, 0)) { example.run } }

      before do
        sign_in tenant.owner
        create(:task, :done, team: tenant.team, assignee: tenant.owner, project: storefront, title: "Ship it", completed_at: Time.utc(2026, 11, 3, 9))
        create(:task, :done, team: tenant.team, assignee: tenant.owner, title: "Book the dentist", completed_at: Time.utc(2026, 11, 3, 10))
        create(:task, :done, team: tenant.team, assignee: tenant.owner, completed_at: Time.utc(2026, 11, 18, 10))
        # A better day, but last month: it sets the all-time best only.
        3.times { create(:task, :done, team: tenant.team, assignee: tenant.owner, completed_at: Time.utc(2026, 10, 9, 10)) }
      end

      def chart = Nokogiri::HTML(response.body).at_css(".month-chart")

      it "has a bar for every day of the month, and a block in its project's colour for every task" do
        get tasks_path

        expect(chart.css(".month-chart__day").size).to eq(30)
        blocks = chart.css("a[href='#{tasks_path(day: "2026-11-03")}'] .month-chart__block")
        expect(blocks.map { |block| block["class"] }).to contain_exactly(
          "month-chart__block month-chart__block--sky",
          "month-chart__block month-chart__block--other"
        )
      end

      it "stacks a day by project, the month's biggest first, whatever order they were finished in" do
        get tasks_path

        # Ship it was finished first, but Other did more this month.
        blocks = chart.css("a[href='#{tasks_path(day: "2026-11-03")}'] .month-chart__block")
        expect(blocks.map { |block| block["title"] }).to eq([ "Book the dentist", "Ship it" ])
      end

      it "tells the month by project, biggest first, each with its share of everything done" do
        get tasks_path

        rows = chart.css(".month-chart__share")
        expect(rows.map { |row| row.at_css(".project-tag").text }).to eq(%w[Other Storefront])
        expect(rows.map { |row| row.at_css(".month-chart__share-percent").text }).to eq(%w[67% 33%])
        expect(rows.last.at_css(".month-chart__share-bar")["class"]).to include("month-chart__share-bar--sky")
      end

      it "leaves the projects out of a month with nothing done" do
        travel_to Time.utc(2026, 12, 2, 12, 0)

        get tasks_path

        expect(chart.css(".month-chart__share")).to be_empty
      end

      it "shows the month's best day and the best day ever, each as a line" do
        get tasks_path

        expect(chart.css(".month-chart__stats dd").map(&:text)).to eq(%w[3 2 3])
        expect(chart.css(".month-chart__line-label").map(&:text)).to eq([ "All-time best · 3", "Month best · 2" ])
      end

      it "draws one line when this month holds the record" do
        create(:task, :done, team: tenant.team, assignee: tenant.owner, completed_at: Time.utc(2026, 11, 3, 11))
        create(:task, :done, team: tenant.team, assignee: tenant.owner, completed_at: Time.utc(2026, 11, 3, 12))

        get tasks_path

        expect(chart.css(".month-chart__line-label").map(&:text)).to eq([ "Month and all-time best · 4" ])
      end

      it "charts the whole month whatever the search, and never another team's work" do
        5.times { create(:task, :done, team: create_tenant.team, completed_at: Time.utc(2026, 11, 3, 9)) }

        get tasks_path, params: { q: "dentist" }

        expect(chart.css(".month-chart__stats dd").map(&:text)).to eq(%w[3 2 3])
      end
    end

    describe "the day's summary" do
      let(:tenant) { create_tenant }

      before { sign_in tenant.owner }

      it "shows a day's summary under the day it belongs to" do
        create(:task, :done, team: tenant.team, assignee: tenant.owner, completed_at: 1.day.ago)
        create(:daily_summary, team: tenant.team, day: 1.day.ago.to_date, body: "Yesterday was all invoices.")

        get tasks_path

        group = Nokogiri::HTML(response.body).at_css("#day_#{1.day.ago.to_date.iso8601}").parent
        expect(group.at_css(".day-summary__body").text).to eq("Yesterday was all invoices.")
      end

      it "never shows another team's summary" do
        create(:task, :done, team: tenant.team, assignee: tenant.member)
        create(:daily_summary, team: create_tenant.team, body: "Their secret day.")

        get tasks_path

        expect(response.body).not_to include("Their secret day.")
      end
    end
  end
end
