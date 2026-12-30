# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::RemindOfResetsJob do
  include ActiveSupport::Testing::TimeHelpers

  let(:tenant) { create_tenant }
  let(:membership) { tenant.member.membership_for(tenant.team) }
  let(:noon) { Time.utc(2026, 12, 30, 12, 0) }

  around { |example| travel_to(noon) { example.run } }

  def emails_queued = have_enqueued_mail(UsageMailer, :limit_resetting)

  it "emails the person whose weekly limit resets within the day" do
    limit = create(:agent_limit, membership: membership, agent: "codex", resets_at: noon + 23.hours)

    expect { described_class.perform_now }.to have_enqueued_mail(UsageMailer, :limit_resetting).with(limit).once
    expect(limit.reload.reminded_at).to eq(noon)
  end

  it "leaves alone a limit that resets later than that" do
    create(:agent_limit, membership: membership, resets_at: noon + 25.hours)

    expect { described_class.perform_now }.not_to emails_queued
  end

  # The cron runs every hour for the whole of the last day.
  it "tells them once, however many times it runs before the reset" do
    create(:agent_limit, membership: membership, resets_at: noon + 23.hours)
    described_class.perform_now

    expect do
      travel 1.hour
      described_class.perform_now
      travel 10.hours
      described_class.perform_now
    end.not_to emails_queued
  end

  # Codex gives the reset as a time it works out afresh each turn, and it can
  # come out a few seconds either way.
  it "tells them once when the agent gives the same reset a little differently" do
    limit = create(:agent_limit, membership: membership, resets_at: noon + 23.hours)
    described_class.perform_now
    limit.update!(resets_at: noon + 23.hours + 40.seconds)

    expect { described_class.perform_now }.not_to emails_queued
  end

  it "tells them again the week after" do
    limit = create(:agent_limit, membership: membership, resets_at: noon + 23.hours)
    described_class.perform_now

    travel 7.days
    limit.update!(resets_at: Time.current + 20.hours, used_percent: 10, reported_at: Time.current)

    expect { described_class.perform_now }.to have_enqueued_mail(UsageMailer, :limit_resetting).with(limit).once
  end

  it "says nothing about a limit that has already reset" do
    create(:agent_limit, membership: membership, resets_at: noon - 1.hour)

    expect { described_class.perform_now }.not_to emails_queued
  end

  it "says nothing about the five-hour limit, which resets several times a day" do
    create(:agent_limit, membership: membership, window_minutes: 300, resets_at: noon + 2.hours)

    expect { described_class.perform_now }.not_to emails_queued
  end

  it "says nothing about a limit whose agent gave no reset" do
    create(:agent_limit, membership: membership, resets_at: nil)

    expect { described_class.perform_now }.not_to emails_queued
  end

  it "emails each person about their own limit, in every team" do
    other = create_tenant
    mine = create(:agent_limit, membership: membership, resets_at: noon + 20.hours)
    theirs = create(:agent_limit, membership: other.member.membership_for(other.team), resets_at: noon + 22.hours)

    expect { described_class.perform_now }
      .to have_enqueued_mail(UsageMailer, :limit_resetting).with(mine).once
      .and have_enqueued_mail(UsageMailer, :limit_resetting).with(theirs).once
  end
end
