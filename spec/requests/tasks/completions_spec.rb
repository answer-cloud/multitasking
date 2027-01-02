# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Task completions" do
  include ActiveSupport::Testing::TimeHelpers

  let(:tenant) { create_tenant }
  let!(:task) { create(:task, team: tenant.team, assignee: tenant.member) }

  before { sign_in tenant.member }

  # The name Action Cable knows a list's stream by, and what went down it.
  def stream_for(*parts) = Turbo::StreamsChannel.verified_stream_name(Turbo::StreamsChannel.signed_stream_name(parts))
  def heard_on(stream) = ActionCable.server.pubsub.broadcasts(stream).map { |message| JSON.parse(message) }.join

  describe "ticking off" do
    it "marks the task done and moves it into the jar" do
      post task_completion_path(task), as: :turbo_stream

      expect(task.reload).to be_done
      expect(response.body).to include(%(action="remove" target="task_#{task.id}"))
      expect(response.body).to include(%(action="replace" target="done_today"))
    end

    it "files it in the jar under its project, or Other" do
      task.update!(project: create(:project, team: tenant.team, name: "Storefront"))
      create(:task, :done, team: tenant.team, assignee: tenant.member, title: "Unfiled")

      post task_completion_path(task), as: :turbo_stream

      projects = Nokogiri::HTML(response.body).css(".checklist__project").map { |headline| headline.text.strip }
      expect(projects).to contain_exactly("Storefront", "Other")
    end

    it "is safe to send twice — the first finish time stands" do
      post task_completion_path(task), as: :turbo_stream
      first = task.reload.completed_at

      travel 1.minute do
        post task_completion_path(task), as: :turbo_stream
      end

      expect(task.reload.completed_at).to eq(first)
    end

    it "works without JavaScript" do
      post task_completion_path(task)

      expect(response).to redirect_to(dashboard_path)
      expect(task.reload).to be_done
    end
  end

  describe "unticking" do
    before { task.complete! }

    it "puts the task back on the list" do
      delete task_completion_path(task), as: :turbo_stream

      expect(task.reload).not_to be_done
      expect(response.body).to include(%(action="prepend" target="tasks"))
      expect(response.body).to include(%(action="replace" target="done_today"))
    end
  end

  # The answer only redraws the screen that asked. A phone, a second window or
  # a colleague looking on has the same list open and no request in flight.
  describe "every other open copy of the list" do
    let(:stream) { stream_for(tenant.team, tenant.member, :tasks) }

    before { ActionCable.server.pubsub.clear }

    def heard = heard_on(stream)

    it "loses the row and gains it in the jar when the task is ticked off" do
      post task_completion_path(task), as: :turbo_stream

      expect(heard).to include(%(action="remove" target="task_#{task.id}"), %(action="prepend" target="done_today"), "done_task_#{task.id}")
    end

    it "gets the row back, and loses it from the jar, when the tick is undone" do
      task.complete!

      delete task_completion_path(task), as: :turbo_stream

      expect(heard).to include(%(action="remove" target="done_task_#{task.id}"), %(action="prepend" target="tasks"), %(id="task_#{task.id}"))
    end

    it "is told the new count, for that person's number and nobody else's" do
      create(:task, :done, team: tenant.team, assignee: tenant.member)

      post task_completion_path(task), as: :turbo_stream

      expect(heard).to match(%r{action="update" targets="\[data-done-count=&quot;#{tenant.member.id}&quot;\]"><template>2</template>})
    end

    it "hears of a tick made without JavaScript too" do
      post task_completion_path(task)

      expect(heard).to include(%(action="remove" target="task_#{task.id}"))
    end

    # A retried request must not put a second row in anybody's jar, nor one
    # for a task finished last week.
    it "hears nothing when the task was already ticked off" do
      task.complete!

      expect { post task_completion_path(task), as: :turbo_stream }.not_to have_broadcasted_to(stream)
    end

    it "hears nothing about a task on somebody else's list" do
      theirs = create(:task, team: tenant.team, assignee: tenant.owner)

      expect { post task_completion_path(theirs), as: :turbo_stream }.not_to have_broadcasted_to(stream)
    end

    it "is nobody, for a task on nobody's list" do
      nobodys = create(:task, team: tenant.team, assignee: nil)

      expect { post task_completion_path(nobodys), as: :turbo_stream }.not_to raise_error
      expect(nobodys.reload).to be_done
    end
  end

  # A broadcast reaches whoever is listening, and nothing scopes it. So a task
  # the whole team may not see is never sent down the stream the whole team
  # may listen to.
  describe "a task in a project kept to admins" do
    let(:secret) { create(:project, team: tenant.team, name: "Payroll", admin_only: true) }
    let!(:hidden) { create(:task, team: tenant.team, assignee: tenant.owner, project: secret, title: "Cut the bonus pool") }
    let(:everyone) { stream_for(tenant.team, tenant.owner, :tasks) }
    let(:admins) { stream_for(tenant.team, tenant.owner, :tasks, :admins) }

    before { ActionCable.server.pubsub.clear }

    def streams_on_page = Nokogiri::HTML(response.body).css("turbo-cable-stream-source").map { |source| Turbo::StreamsChannel.verified_stream_name(source["signed-stream-name"]) }

    it "is ticked off on the admins' stream, and not a word on the one a colleague has open" do
      sign_out tenant.member
      sign_in tenant.owner

      post task_completion_path(hidden), as: :turbo_stream

      expect(heard_on(admins)).to include("done_task_#{hidden.id}", "Cut the bonus pool")
      expect(heard_on(everyone)).to be_empty
    end

    it "gives an admin both streams on the list" do
      sign_out tenant.member
      sign_in tenant.owner

      get dashboard_path

      expect(streams_on_page).to include(everyone, admins)
    end

    it "gives anybody else only the one for everyone, on an admin's list as on their own" do
      get person_path(tenant.owner.membership_for(tenant.team))
      theirs = streams_on_page
      get dashboard_path

      expect(theirs).to eq([ everyone ])
      expect(streams_on_page).not_to include(a_string_ending_with(":admins"))
    end
  end

  it "returns 404 for another team's task, rather than 403" do
    theirs = create(:task, team: create_tenant.team)

    post task_completion_path(theirs)

    expect(response).to have_http_status(:not_found)
    expect(theirs.reload).not_to be_done
  end
end
