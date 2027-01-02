# frozen_string_literal: true

require "rails_helper"

RSpec.describe Push::TaskArrivalJob do
  let(:tenant) { create_tenant }
  let(:project) { create(:project, team: tenant.team, name: "storefront") }
  let(:task) do
    create(:task, team: tenant.team, assignee: tenant.member, created_by: tenant.member, project: project,
                  title: "Claude needs you: Fix the navbar", source: "claude", external_id: "session-1",
                  notes: "Claude needs your permission to use Bash\n\nProject: ~/code/storefront")
  end
  let!(:device) { create(:push_device, user: tenant.member) }

  def sent = a_request(:post, PushHelpers::APNS)
  def alert_sent = JSON.parse(WebMock::RequestRegistry.instance.requested_signatures.hash.keys.last.body).dig("aps", "alert")

  context "with the key in credentials" do
    before do
      configure_apns
      apns_answers
    end

    it "tells every phone the task's owner is signed in on" do
      create(:push_device, user: tenant.member)

      described_class.perform_now(task)

      expect(sent).to have_been_made.twice
    end

    it "tells nobody else's phone" do
      create(:push_device, user: tenant.owner)

      described_class.perform_now(task)

      expect(sent).to have_been_made.once
      expect(a_request(:post, %r{/3/device/#{device.token}\z})).to have_been_made
    end

    it "says which agent and why it pinged, under the project it was working in" do
      described_class.perform_now(task)

      expect(alert_sent).to eq("title" => "Claude needs you: Fix the navbar", "subtitle" => "storefront",
                               "body" => "Claude needs your permission to use Bash")
    end

    it "says who it is from when a colleague put it there" do
      given = create(:task, team: tenant.team, assignee: tenant.member, created_by: tenant.owner, title: "Check the pricing page")

      described_class.perform_now(given)

      expect(alert_sent).to eq("title" => "#{tenant.owner.name} gave you a task", "body" => "Check the pricing page")
    end

    it "opens the list when tapped" do
      described_class.perform_now(task)

      expect(sent.with { |request| JSON.parse(request.body)["path"] == "/dashboard" }).to have_been_made
    end

    # Running twice is expected (SKILL.md §8). The phone shows two sends with
    # one collapse id as one notification.
    it "sends the same arrival under the same id however often it runs" do
      2.times { described_class.perform_now(task) }

      expect(sent.with(headers: { "apns-collapse-id" => "task-#{task.id}-#{task.last_activity_at.to_i}" })).to have_been_made.twice
    end

    it "gives a later ping its own id, because a second turn is news again" do
      described_class.perform_now(task)
      task.update!(last_activity_at: 1.hour.from_now)

      described_class.perform_now(task)

      expect(sent.with(headers: { "apns-collapse-id" => "task-#{task.id}-#{task.last_activity_at.to_i}" })).to have_been_made.once
    end

    it "says nothing about a task ticked off before the job ran" do
      task.complete!

      described_class.perform_now(task)

      expect(sent).not_to have_been_made
    end

    it "says nothing to somebody who has left the team" do
      task
      tenant.member.memberships.find_by(team: tenant.team).destroy!

      described_class.perform_now(task)

      expect(sent).not_to have_been_made
    end

    it "forgets a phone Apple says is gone, and still tells the others" do
      other = create(:push_device, user: tenant.member)
      stub_request(:post, %r{/3/device/#{device.token}\z}).to_return(status: 410, body: { reason: "Unregistered" }.to_json)

      described_class.perform_now(task)

      expect(PushDevice.all).to contain_exactly(other)
      expect(a_request(:post, %r{/3/device/#{other.token}\z})).to have_been_made
    end

    it "keeps the phone and tries again later when Apple is busy" do
      apns_answers(503)

      expect { described_class.perform_now(task) }.to have_enqueued_job(described_class).with(task)
      expect(PushDevice.count).to eq(1)
    end
  end

  it "sends nothing until the key is in credentials" do
    described_class.perform_now(task)

    expect(sent).not_to have_been_made
  end
end
