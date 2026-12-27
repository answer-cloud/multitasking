# frozen_string_literal: true

require "rails_helper"

RSpec.describe "A task's panel" do
  let(:tenant) { create_tenant }
  let!(:task) { create(:task, team: tenant.team, assignee: tenant.member, title: "Fix the login bug", notes: "Start with the session cookie.") }

  before { sign_in tenant.member }

  def panel_frame = ActionView::RecordIdentifier.dom_id(task, :panel)

  describe "on the list" do
    it "is a frame that waits to be opened, not the panel itself" do
      get dashboard_path

      frame = Nokogiri::HTML(response.body).at_css("turbo-frame##{panel_frame}")
      expect(frame["src"]).to eq(task_panel_path(task))
      expect(frame["loading"]).to eq("lazy")
      expect(response.body).not_to include("Start with the session cookie.")
    end

    # The fetch used to start at the click, and the open row sat empty while
    # it ran. The row now asks as the pointer, a finger or the keyboard lands.
    it "has the row fetch it early, before the click that opens it" do
      get dashboard_path

      row = Nokogiri::HTML(response.body).at_css("turbo-frame##{panel_frame}").parent
      expect(row["data-action"]).to include("pointerenter->checklist#warm", "pointerdown->checklist#warm", "focusin->checklist#warm")
    end

    # Edit and Delete answer with a redirect. Inside the frame, Turbo would
    # look for the frame in the page that comes back and find nothing.
    it "sends its links and buttons to the whole page, never into the frame" do
      get dashboard_path

      expect(Nokogiri::HTML(response.body).at_css("turbo-frame##{panel_frame}")["target"]).to eq("_top")
    end

    # Two at most, not one: the rows' projects and the hidden-projects list
    # each preload theirs. When both name the same projects in the same order
    # the query cache answers the second, so the count is one or two — never
    # one a project.
    it "asks for the projects' latest links in a query or two, however many projects there are" do
      counts = [ 2, 6 ].map do |projects|
        create_list(:project, projects, team: tenant.team).each do |project|
          create(:task, team: tenant.team, assignee: tenant.member, project: project, url: "https://example.com/#{project.id}")
        end

        queries = 0
        counter = ->(*, payload) { queries += 1 if payload[:sql].include?("DISTINCT ON") && !payload[:cached] }
        ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get dashboard_path }
        queries
      end

      expect(counts).to all(be_between(1, 2))
    end
  end

  describe "opened" do
    it "answers inside the frame the row holds open, with the notes and what can be done" do
      get task_panel_path(task)

      frame = Nokogiri::HTML(response.body).at_css("turbo-frame##{panel_frame}")
      expect(frame.text).to include("Start with the session cookie.")
      expect(frame.at_css(%(a[href="#{edit_task_path(task)}"])).text).to eq("Edit")
      expect(frame.css("button").map(&:text)).to include("Low priority", "Delete")
    end

    it "offers a member only the projects they can see" do
      create(:project, team: tenant.team, name: "Storefront")
      create(:project, team: tenant.team, name: "Hiring", admin_only: true)

      get task_panel_path(task)

      expect(response.body).to include("Storefront")
      expect(response.body).not_to include("Hiring")
    end
  end

  describe "isolation" do
    it "returns 404 for another team's task" do
      theirs = create(:task)

      get task_panel_path(theirs)

      expect(response).to have_http_status(:not_found)
    end

    it "returns 404 to a member for a task in a project kept to admins" do
      hidden = create(:task, team: tenant.team, assignee: tenant.member, title: "Call the candidate",
        project: create(:project, team: tenant.team, admin_only: true))

      get task_panel_path(hidden)

      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include("Call the candidate")
    end

    it "sends a signed-out visitor to sign in" do
      sign_out tenant.member

      get task_panel_path(task)

      expect(response).to redirect_to(new_user_session_path)
    end
  end
end
