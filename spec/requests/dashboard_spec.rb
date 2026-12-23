# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Dashboard" do
  include ActiveSupport::Testing::TimeHelpers

  it "requires authentication" do
    get dashboard_path
    expect(response).to redirect_to(new_user_session_path)
  end

  it "sends a user with no team to team creation" do
    sign_in create(:user)

    get dashboard_path
    expect(response).to redirect_to(new_team_path)
  end

  it "renders the active team" do
    tenant = create_tenant(name: "Northwind")
    sign_in tenant.owner

    get dashboard_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Northwind")
  end

  it "shows what is left to do and what went in the jar today" do
    tenant = create_tenant
    create(:task, team: tenant.team, assignee: tenant.owner, title: "Still to do")
    create(:task, :done, team: tenant.team, assignee: tenant.owner, title: "Finished today")
    create(:task, team: tenant.team, assignee: tenant.owner, completed_at: 2.days.ago, title: "Finished last week")
    sign_in tenant.owner

    get dashboard_path

    expect(response.body).to include("Still to do")
    expect(response.body).to include("Finished today")
    expect(response.body).not_to include("Finished last week")
  end

  it "greets inbox zero with a text face, and hands the page the rest to rotate" do
    tenant = create_tenant
    sign_in tenant.owner

    get dashboard_path

    face = Nokogiri::HTML(response.body).at_css(".checklist-empty__art").text
    faces = JSON.parse(Nokogiri::HTML(response.body).at_css("[data-checklist-faces-value]")["data-checklist-faces-value"])
    expect(TasksHelper::INBOX_ZERO_FACES).to include(face)
    expect(faces).to eq(TasksHelper::INBOX_ZERO_FACES)
  end

  it "shows one list you can drag, by task, unless asked otherwise" do
    tenant = create_tenant
    create(:task, team: tenant.team, assignee: tenant.owner, title: "Loose end")
    sign_in tenant.owner

    get dashboard_path

    page = Nokogiri::HTML(response.body)
    expect(page.at_css("ul#tasks[data-controller=sortable] .checklist__title").text).to eq("Loose end")
    expect(page.at_css(".today__views [aria-current=page]").text).to eq("By task")
    expect(page.at_css(".task-group")).to be_nil
  end

  it "groups what is left by project, A to Z, with Other last" do
    tenant = create_tenant
    zoo = create(:project, team: tenant.team, name: "Zoo")
    api = create(:project, team: tenant.team, name: "api")
    create(:task, team: tenant.team, assignee: tenant.owner, title: "Loose end")
    create(:task, team: tenant.team, assignee: tenant.owner, project: zoo, title: "Feed the lions")
    create(:task, team: tenant.team, assignee: tenant.owner, project: api, title: "Ship the endpoint")
    create(:task, team: tenant.team, assignee: tenant.owner, project: api, title: "Write the docs")
    sign_in tenant.owner

    get dashboard_path(view: "projects")

    page = Nokogiri::HTML(response.body)
    groups = page.css(".task-groups > .task-group")
    expect(groups.map { |group| group.at_css(".task-group__head h3").text.strip }).to eq(%w[api Zoo Other])
    expect(groups.map { |group| group["data-project-id"] }).to eq([ api.id.to_s, zoo.id.to_s, "" ])
    expect(groups.first.css(".checklist__title").map(&:text)).to eq([ "Write the docs", "Ship the endpoint" ])
    # New tasks stream into #tasks; grouped_controller.js files them from there.
    expect(page.at_css(".task-groups > ul#tasks[hidden]")).to be_present
    # The priority list still drags; a place in one project's list does not.
    expect(page.at_css(".task-groups [data-controller=sortable]")).to be_nil
  end

  it "remembers the view you picked, and ignores one it does not know" do
    tenant = create_tenant
    create(:task, team: tenant.team, assignee: tenant.owner)
    sign_in tenant.owner

    get dashboard_path(view: "projects")
    get dashboard_path
    expect(Nokogiri::HTML(response.body).at_css(".today__views [aria-current=page]").text).to eq("By project")

    get dashboard_path(view: "nonsense")
    expect(Nokogiri::HTML(response.body).at_css(".today__views [aria-current=page]").text).to eq("By project")

    get dashboard_path(view: "tasks")
    expect(Nokogiri::HTML(response.body).at_css(".today__views [aria-current=page]").text).to eq("By task")
  end

  it "only shows this team's tasks when grouped" do
    tenant = create_tenant
    other = create_tenant
    create(:task, team: other.team, title: "Someone else's", project: create(:project, team: other.team, name: "Theirs"))
    sign_in tenant.owner

    get dashboard_path(view: "projects")

    expect(response.body).not_to include("Someone else's")
    expect(response.body).not_to include("Theirs")
  end

  it "gives each row its project as a column, and says where it came from only inside the row" do
    tenant = create_tenant
    task = create(:task, team: tenant.team, assignee: tenant.owner, source: "slack",
      project: create(:project, team: tenant.team, name: "Storefront"))
    sign_in tenant.owner

    get dashboard_path

    page = Nokogiri::HTML(response.body)
    row = page.at_css("##{ActionView::RecordIdentifier.dom_id(task)}")
    expect(page.css(".today__section[aria-label='To do'] .checklist-columns span").map(&:text)).to eq(%w[Task Project Age])
    expect(row.at_css(".checklist__summary .checklist__project").text.strip).to eq("Storefront")
    expect(row.at_css(".checklist__summary .source")).to be_nil

    get task_panel_path(task)
    expect(Nokogiri::HTML(response.body).at_css(".checklist__panel .source").text).to eq("Slack")
  end

  it "leaves the project column unlabelled by project, where the heading already names it" do
    tenant = create_tenant
    create(:task, team: tenant.team, assignee: tenant.owner)
    sign_in tenant.owner

    get dashboard_path(view: "projects")

    labels = Nokogiri::HTML(response.body).css(".today__section[aria-label='To do'] .checklist-columns span").map(&:text)
    expect(labels).to eq([ "Task", "", "Age" ])
  end

  it "lists what got done today newest first, each beside its project" do
    # Midday, so two hours ago is still today.
    travel_to Time.utc(2026, 10, 29, 12, 0) do
      tenant = create_tenant
      create(:task, :done, team: tenant.team, assignee: tenant.owner, title: "Earlier", completed_at: 2.hours.ago,
        project: create(:project, team: tenant.team, name: "Zoo"))
      create(:task, :done, team: tenant.team, assignee: tenant.owner, title: "Later", completed_at: 1.hour.ago)
      sign_in tenant.owner

      get dashboard_path

      done = Nokogiri::HTML(response.body).css("#done_today .checklist__item")
      expect(done.map { |row| row.at_css(".checklist__title").text }).to eq(%w[Later Earlier])
      expect(done.map { |row| row.at_css(".checklist__project").text.strip }).to eq(%w[Other Zoo])
    end
  end

  it "links a pushed task back to its conversation in the agent's app" do
    tenant = create_tenant
    task = create(:task, team: tenant.team, assignee: tenant.owner, source: "claude", url: "claude://code/continue?session=local_abc-123")
    sign_in tenant.owner

    get task_panel_path(task)

    expect(response.body).to include('href="claude://code/continue?session=local_abc-123"')
    expect(response.body).to include("Open in Claude ↗")
  end

  it "sends a click on a project back to where its latest linked task came from" do
    tenant = create_tenant
    project = create(:project, team: tenant.team, name: "Api", directory: "/code/api")
    create(:task, team: tenant.team, assignee: tenant.owner, project: project, url: "https://github.com/acme/api/pull/1", last_activity_at: 1.day.ago)
    create(:task, team: tenant.team, assignee: tenant.owner, project: project, source: "claude",
      url: "claude://code/continue?session=local_latest", last_activity_at: 1.hour.ago)
    create(:task, team: tenant.team, assignee: tenant.owner, project: project, source: "voice", last_activity_at: 1.minute.ago)
    sign_in tenant.owner

    get dashboard_path

    # The spoken task is newest but has no link, so the Claude session wins.
    expect(response.body.scan(%r{<a class="project-tag[^"]*" title="Back to: [^"]*" href="claude://code/continue\?session=local_latest">Api</a>}).size).to eq(3)
  end

  it "opens a web link from a project in a new tab, like the task's own button" do
    tenant = create_tenant
    project = create(:project, team: tenant.team, name: "Site")
    create(:task, team: tenant.team, assignee: tenant.owner, project: project, url: "https://example.com/brief")
    sign_in tenant.owner

    get dashboard_path

    expect(response.body).to match(%r{<a class="project-tag[^"]*" target="_blank" rel="noopener noreferrer" title="Back to: [^"]*" href="https://example.com/brief">Site</a>})
  end

  it "leaves a project with no linked tasks as plain text" do
    tenant = create_tenant
    project = create(:project, team: tenant.team, name: "Api", directory: "/code/api")
    create(:task, team: tenant.team, assignee: tenant.owner, project: project)
    sign_in tenant.owner

    get dashboard_path

    expect(response.body).not_to include(">Api</a>")
    expect(response.body).not_to include("claude://code/new")
  end

  it "puts today's done count where the brand was" do
    tenant = create_tenant
    create(:task, :done, team: tenant.team, assignee: tenant.owner)
    create(:task, team: tenant.team, assignee: tenant.owner, completed_at: 2.days.ago)
    sign_in tenant.owner

    get dashboard_path

    expect(response.body).to include(%(Done <span class="tally numeric" data-done-count="#{tenant.owner.id}">1</span>))
  end

  it "adds each time an agent pinged about a task again to the brand and the jar" do
    tenant = create_tenant
    create(:task, :done, team: tenant.team, assignee: tenant.owner)
    session = create(:task, team: tenant.team, assignee: tenant.owner, source: "claude", external_id: "session-1")
    2.times { session.pings.create!(team: tenant.team) }
    sign_in tenant.owner

    get dashboard_path

    expect(response.body).to include(%(Done <span class="tally numeric" data-done-count="#{tenant.owner.id}">3</span>))
    expect(Nokogiri::HTML(response.body).at_css("#jar_count").text).to eq("3")
  end

  it "carries the brand and your own tally in the bar that sticks, never the tally of whose list it is" do
    tenant = create_tenant
    create(:task, :done, team: tenant.team, assignee: tenant.owner)
    create_list(:task, 2, :done, team: tenant.team, assignee: tenant.member)
    sign_in tenant.owner

    get person_path(tenant.team.memberships.find_by!(user: tenant.member))

    # The brand is yours wherever it is drawn. A colleague's count stays over
    # their own jar, so a stream about their list cannot move your number.
    bar = Nokogiri::HTML(response.body).at_css(".today__bar .today__brand")
    expect(bar.text.squish).to eq("Done 1")
    expect(bar.at_css(".tally")["data-done-count"]).to eq(tenant.owner.id.to_s)
  end

  it "names the talk shortcut the way the keyboard does" do
    tenant = create_tenant
    sign_in tenant.owner

    get dashboard_path, headers: { "User-Agent" => "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)" }
    expect(response.body).to include("<kbd>⌘⇧V</kbd>")

    get dashboard_path, headers: { "User-Agent" => "Mozilla/5.0 (Windows NT 10.0; Win64; x64)" }
    expect(response.body).to include("<kbd>Ctrl+Shift+V</kbd>")
  end

  it "tells the time in the browser's time zone, not the server's" do
    tenant = create_tenant
    create(:task, team: tenant.team, assignee: tenant.owner, title: "Early start", completed_at: Time.utc(2026, 10, 29, 19, 30))
    sign_in tenant.owner
    cookies[:time_zone] = "Pacific/Auckland"

    travel_to Time.utc(2026, 10, 29, 20, 0) do
      get dashboard_path
    end

    expect(response.body).to include("Good morning")
    expect(response.body).to include("Friday 30 October")
    expect(response.body).to include(">08:30</time>")
  end

  # So the counts pushed from outside a request, like an agent's ping, can
  # cut the day where this person's browser does.
  it "remembers the browser's time zone for the person" do
    tenant = create_tenant
    sign_in tenant.owner
    cookies[:time_zone] = "America/Denver"

    get dashboard_path

    expect(tenant.owner.reload.zone).to eq(ActiveSupport::TimeZone["America/Denver"])
  end

  it "falls back to UTC when the browser names a zone that does not exist" do
    tenant = create_tenant
    sign_in tenant.owner
    cookies[:time_zone] = "Mars/Olympus_Mons"

    travel_to Time.utc(2026, 10, 29, 20, 0) do
      get dashboard_path
    end

    expect(response.body).to include("Good evening")
  end

  it "shows tonight's summary over the done list once it has been written, and only this team's" do
    tenant = create_tenant
    create(:daily_summary, team: tenant.team, body: "A day of small wins.")
    create(:daily_summary, team: create_tenant.team, body: "Their secret day.")
    sign_in tenant.owner

    get dashboard_path

    expect(response.body).to include("A day of small wins.")
    expect(response.body).not_to include("Their secret day.")
  end
end
