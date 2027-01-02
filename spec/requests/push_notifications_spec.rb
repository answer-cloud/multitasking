# frozen_string_literal: true

require "rails_helper"

# When somebody's phone is told a task has landed. The sending is
# Push::TaskArrivalJob's; this is only the deciding.
RSpec.describe "Push notifications" do
  let(:tenant) { create_tenant }
  let(:membership) { tenant.member.membership_for(tenant.team) }
  let(:inbox) { { "Authorization" => "Bearer #{membership.inbox_token}" } }

  def ping(params) = post(inbox_tasks_path, params: params, headers: inbox, as: :json)

  describe "an agent reporting in" do
    it "tells its owner's phone" do
      ping(title: "Review Claude: Fix the navbar", source: "claude", external_id: "session-1")

      expect(Push::TaskArrivalJob).to have_been_enqueued.with(Task.find_by!(external_id: "session-1"))
    end

    it "tells it again each time the session pings, because each turn is news" do
      ping(title: "Review Claude: Fix the navbar", source: "claude", external_id: "session-1")

      expect { ping(title: "Claude needs you: Fix the navbar", source: "claude", external_id: "session-1") }
        .to have_enqueued_job(Push::TaskArrivalJob).once
    end

    it "tells the colleague it was assigned to, not the person whose agent sent it" do
      ping(title: "Check the pricing page", source: "claude", assignee: tenant.owner.email)

      expect(Push::TaskArrivalJob).to have_been_enqueued.with(Task.find_by!(title: "Check the pricing page"))
      expect(Task.find_by!(title: "Check the pricing page").assignee).to eq(tenant.owner)
    end

    # "Add that to my list", said to an agent. They were there when they said it.
    it "does not tell somebody about a task they asked for themself" do
      expect { ping(title: "Renew the domain", source: "claude") }.not_to have_enqueued_job(Push::TaskArrivalJob)
    end
  end

  describe "a task added on the web" do
    before { sign_in tenant.owner }

    it "tells the colleague whose list it was put on" do
      expect { post tasks_path, params: { task: { title: "Send the invoice", assignee_id: tenant.member.id } } }
        .to have_enqueued_job(Push::TaskArrivalJob)

      expect(Task.find_by!(title: "Send the invoice").assignee).to eq(tenant.member)
    end

    it "does not tell somebody about a task they typed onto their own list" do
      expect { post tasks_path, params: { task: { title: "Water the plant" } } }.not_to have_enqueued_job(Push::TaskArrivalJob)
    end

    it "does not tell anybody about a task that failed to save" do
      expect { post tasks_path, params: { task: { title: "", assignee_id: tenant.member.id } } }
        .not_to have_enqueued_job(Push::TaskArrivalJob)
    end
  end
end
