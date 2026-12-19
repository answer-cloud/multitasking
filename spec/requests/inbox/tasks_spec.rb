# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Inbox: tasks pushed in by other tools" do
  include ActiveSupport::Testing::TimeHelpers

  let(:tenant) { create_tenant }
  let(:membership) { tenant.member.membership_for(tenant.team) }
  let(:headers) { { "Authorization" => "Bearer #{membership.inbox_token}" } }

  def push(params, with: headers)
    post inbox_tasks_path, params: params, headers: with, as: :json
  end

  describe "authentication" do
    it "refuses a request with no token" do
      push({ title: "Sneaky" }, with: {})

      expect(response).to have_http_status(:unauthorized)
      expect(Task.count).to eq(0)
    end

    it "refuses a wrong token" do
      push({ title: "Sneaky" }, with: { "Authorization" => "Bearer nope" })

      expect(response).to have_http_status(:unauthorized)
    end

    # The token alone picks the team. A team_id in the body is ignored, so a
    # token for one team can never write into another.
    it "writes only to the token's team, whatever the body says" do
      other = create_tenant

      push({ title: "Smuggled", team_id: other.team.id })

      expect(Task.find_by(title: "Smuggled").team).to eq(tenant.team)
    end
  end

  describe "creating" do
    it "adds a task for the team" do
      push({ title: "Review Claude: dark mode", source: "claude", url: "https://example.com/pr/1" })

      expect(response).to have_http_status(:created)
      task = tenant.team.tasks.last
      expect(task.title).to eq("Review Claude: dark mode")
      expect(task.source).to eq("claude")
      expect(task.url).to eq("https://example.com/pr/1")
    end

    it "keeps a link back to the conversation in the agent's app" do
      push({ title: "Review Codex: tests", source: "codex", url: "codex://threads/019a2b3c" })

      expect(tenant.team.tasks.last.link).to eq("codex://threads/019a2b3c")
    end

    it "takes tasks from the Antigravity hook as Antigravity's" do
      push({ title: "Review Antigravity: tests", source: "antigravity", external_id: "conversation-1" })

      expect(tenant.team.tasks.last.source_label).to eq("Antigravity")
    end

    it "does not let a hook pretend it was typed" do
      push({ title: "Disguised", source: "typed" })

      expect(tenant.team.tasks.last.source).to eq("claude")
    end

    it "explains a task it cannot save" do
      push({ title: "" })

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to include("Title can't be blank")
    end
  end

  describe "filing by folder" do
    it "makes a project for a repository the first time an agent works there" do
      push({ title: "Review Claude: tests", source: "claude", directory: "/Users/you/code/storefront" })

      task = tenant.team.tasks.last
      expect(task.project.name).to eq("storefront")
      expect(task.project.directory).to eq("/Users/you/code/storefront")
    end

    it "files later tasks from the same folder under the same project" do
      project = create(:project, team: tenant.team, directory: "/code/storefront")

      push({ title: "One", source: "claude", directory: "/code/storefront" })
      push({ title: "Two", source: "codex", directory: "/code/storefront/" })

      expect(tenant.team.tasks.map(&:project)).to all(eq(project))
      expect(tenant.team.projects.count).to eq(1)
    end

    it "leaves a task where somebody filed it by hand" do
      chosen = create(:project, team: tenant.team, name: "Chosen")
      task = create(:task, team: tenant.team, source: "claude", external_id: "session-1", project: chosen)

      push({ title: "Again", source: "claude", external_id: "session-1", directory: "/code/storefront" })

      expect(task.reload.project).to eq(chosen)
    end

    it "files nothing when no folder is sent" do
      push({ title: "From nowhere", source: "slack" })

      expect(tenant.team.tasks.last.project).to be_nil
      expect(tenant.team.projects.count).to eq(0)
    end

    # The token picks the team, and the project comes from that team only.
    it "never files a task under another team's project for the same folder" do
      theirs = create(:project, directory: "/code/storefront")

      push({ title: "Mine", source: "claude", directory: "/code/storefront" })

      expect(tenant.team.tasks.last.project).not_to eq(theirs)
      expect(tenant.team.tasks.last.project.team).to eq(tenant.team)
    end
  end

  describe "pinging the same thing again" do
    it "updates one task rather than adding a second" do
      push({ title: "Review Claude: first", source: "claude", external_id: "session-1" })
      push({ title: "Claude needs you: first", source: "claude", external_id: "session-1" })

      expect(response).to have_http_status(:ok)
      expect(tenant.team.tasks.count).to eq(1)
      expect(tenant.team.tasks.first.title).to eq("Claude needs you: first")
    end

    it "counts every ping after the first toward the day's tally" do
      3.times { push({ title: "Review Claude: first", source: "claude", external_id: "session-1" }) }

      expect(tenant.team.tasks.sole.pings.count).to eq(2)
      expect(tenant.team.tasks.assigned_to(tenant.member).done_tally).to eq(2)
    end

    # The ping has no browser to ask what "today" is. It counts the day the
    # person's own list counts, not the day since midnight UTC, or the number
    # on their screen drops each evening and jumps back on the next reload.
    it "sends the count for the person's own day, not the server's" do
      tenant.member.update!(time_zone: "America/Denver")
      create(:task, team: tenant.team, assignee: tenant.member, completed_at: Time.utc(2026, 12, 18, 22, 0))
      allow(Turbo::StreamsChannel).to receive(:broadcast_update_to).and_call_original

      travel_to(Time.utc(2026, 12, 19, 3, 0)) { push({ title: "Review Claude: first", source: "claude", external_id: "session-1" }) }

      expect(Turbo::StreamsChannel).to have_received(:broadcast_update_to)
        .with(tenant.team, tenant.member, :tasks, targets: %([data-done-count="#{tenant.member.id}"]), html: "1")
    end

    it "counts nothing for a task pushed without an id, which is never pinged again" do
      2.times { push({ title: "Read the RFC", source: "chrome" }) }

      expect(TaskPing.count).to eq(0)
    end

    it "reopens a task that was already ticked off, and marks it fresh" do
      task = create(:task, :done, :quiet, team: tenant.team, source: "codex", external_id: "thread-9")

      push({ title: "Review Codex: again", source: "codex", external_id: "thread-9" })

      task.reload
      expect(task).not_to be_done
      expect(task).not_to be_quiet
    end

    # The dashboard's stream prepends it, so a reload must agree.
    it "moves the task back to the top of the list, above anything dragged there" do
      task = create(:task, team: tenant.team, source: "claude", external_id: "session-2")
      dragged = create(:task, team: tenant.team)
      dragged.move_to(0)

      push({ title: "Claude needs you: again", source: "claude", external_id: "session-2" })

      expect(tenant.team.tasks.pending.in_order.first).to eq(task)
    end

    it "keeps a long title whole" do
      title = "Review Claude: #{"word " * 150}".strip

      push({ title: title, source: "claude", external_id: "session-3" })

      expect(tenant.team.tasks.find_by(external_id: "session-3").title).to eq(title)
    end

    it "keeps ids separate per team" do
      other = create_tenant
      theirs = create(:task, team: other.team, source: "claude", external_id: "shared-id", title: "Theirs")

      push({ title: "Mine", source: "claude", external_id: "shared-id" })

      expect(theirs.reload.title).to eq("Theirs")
      expect(tenant.team.tasks.find_by(external_id: "shared-id").title).to eq("Mine")
    end
  end

  describe "a task handed to an agent from its row" do
    let!(:task) { create(:task, team: tenant.team, title: "Fix the login bug", handed_to: "claude", handed_at: 5.minutes.ago) }

    it "is taken over by the session it started, rather than joined by a second task" do
      push({ title: "Review Claude: Fix the login bug Only on Safari.", source: "claude", external_id: "session-1",
             prompt: "Fix the login bug Only on Safari." })

      expect(tenant.team.tasks.count).to eq(1)
      expect(task.reload.external_id).to eq("session-1")
      expect(task.title).to eq("Review Claude: Fix the login bug Only on Safari.")
      expect(task.source).to eq("claude")
    end

    it "keeps the same task on the session's next ping" do
      2.times { push({ title: "Review Claude: Fix the login bug", source: "claude", external_id: "session-1", prompt: "Fix the login bug" }) }

      expect(tenant.team.tasks.count).to eq(1)
    end

    # Taking the task over is the session's first ping, not a second one.
    it "counts only the session's pings after it took the task over" do
      2.times { push({ title: "Review Claude: Fix the login bug", source: "claude", external_id: "session-1", prompt: "Fix the login bug" }) }

      expect(task.pings.count).to eq(1)
    end

    it "is not taken over by the other agent" do
      push({ title: "Review Codex: Fix the login bug", source: "codex", external_id: "thread-1", prompt: "Fix the login bug" })

      expect(tenant.team.tasks.count).to eq(2)
      expect(task.reload.external_id).to be_nil
    end

    it "is not taken over by a session that was asked something else" do
      push({ title: "Review Claude: Add dark mode", source: "claude", external_id: "session-2", prompt: "Add dark mode" })

      expect(tenant.team.tasks.count).to eq(2)
      expect(task.reload.external_id).to be_nil
    end

    it "is never matched to another team's handed-off task" do
      theirs = create(:task, team: create_tenant.team, title: "Fix the login bug", handed_to: "claude", handed_at: 1.minute.ago)

      push({ title: "Review Claude: Fix the login bug", source: "claude", external_id: "session-1", prompt: "Fix the login bug" })

      expect(theirs.reload.external_id).to be_nil
      expect(task.reload.external_id).to eq("session-1")
    end
  end

  describe "whose list it lands on" do
    it "puts a task on the list of whoever's token it was" do
      push({ title: "Review Claude: dark mode" })

      expect(tenant.team.tasks.last).to have_attributes(assignee: tenant.member, created_by: tenant.member)
    end

    it "puts it on a colleague's list when they are named" do
      tenant.owner.update!(first_name: "Sam", last_name: "Lee")

      push({ title: "Fix the navbar", assignee: "sam" })

      expect(response).to have_http_status(:created)
      expect(response.parsed_body["assignee"]).to eq("Sam Lee")
      expect(tenant.team.tasks.last).to have_attributes(assignee: tenant.owner, created_by: tenant.member)
    end

    it "finds a colleague by full name or by email, whatever the case" do
      tenant.owner.update!(first_name: "Sam", last_name: "Lee")

      push({ title: "By name", assignee: "SAM LEE" })
      push({ title: "By email", assignee: tenant.owner.email.upcase })

      expect(tenant.team.tasks.where(assignee: tenant.owner).pluck(:title)).to contain_exactly("By name", "By email")
    end

    it "refuses a name nobody on the team has, and says who is on it" do
      push({ title: "Lost", assignee: "Zebedee" })

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"].first).to include("Zebedee", tenant.owner.name, tenant.member.name)
      expect(Task.count).to eq(0)
    end

    # Guessing between two Sams would put somebody's task on the wrong list.
    it "refuses a first name two people share, rather than guessing" do
      tenant.owner.update!(first_name: "Sam", last_name: "Lee")
      tenant.member.update!(first_name: "Sam", last_name: "Okafor")

      push({ title: "Which Sam?", assignee: "Sam" })

      expect(response).to have_http_status(:unprocessable_content)
      expect(Task.count).to eq(0)
    end

    # The name is looked up through the token's team. Somebody on another
    # team is nobody here, even by their exact email.
    it "never assigns to somebody on another team" do
      other = create_tenant

      push({ title: "Smuggled", assignee: other.member.email })

      expect(response).to have_http_status(:unprocessable_content)
      expect(Task.count).to eq(0)
    end

    it "leaves a session's task on the list it is on when it pings again" do
      push({ title: "Review Claude: one", source: "claude", external_id: "sess_1" })
      task = tenant.team.tasks.last
      task.update!(assignee: tenant.owner)

      push({ title: "Review Claude: one", source: "claude", external_id: "sess_1" })

      expect(task.reload.assignee).to eq(tenant.owner)
    end

    it "files it under a project named in the request" do
      slater = create(:project, team: tenant.team, name: "Slater Suite")

      push({ title: "Fix the navbar", project: "slater-suite" })

      expect(tenant.team.tasks.last.project).to eq(slater)
    end
  end

  describe "projects kept to admins" do
    let!(:hiring) { create(:project, team: tenant.team, name: "Hiring", directory: "/code/hiring", admin_only: true) }

    it "does not file a member's task under one, by name or by folder" do
      push({ title: "By name", project: "Hiring" })
      push({ title: "By folder", directory: "/code/hiring" })

      expect(tenant.team.tasks.pluck(:project_id)).to eq([ nil, nil ])
      expect(tenant.team.projects.count).to eq(1)
    end

    it "files an owner's task under one" do
      owners = { "Authorization" => "Bearer #{tenant.owner.membership_for(tenant.team).inbox_token}" }

      push({ title: "By folder", directory: "/code/hiring" }, with: owners)

      expect(tenant.team.tasks.last.project).to eq(hiring)
    end
  end
end
