# frozen_string_literal: true

require "rails_helper"

RSpec.describe AgentUsage do
  include ActiveSupport::Testing::TimeHelpers

  let(:tenant) { create_tenant }
  let(:membership) { tenant.member.membership_for(tenant.team) }

  around { |example| travel_to(Time.utc(2026, 12, 30, 12, 0)) { example.run } }

  describe "this week" do
    it "is today and the six days before it, and nothing older" do
      inside = create(:agent_usage, membership: membership, day: Date.new(2026, 12, 24))
      create(:agent_usage, membership: membership, day: Date.new(2026, 12, 23))

      expect(described_class.this_week).to contain_exactly(inside)
    end
  end

  describe "tokens by agent" do
    # Cached reads run to tens of millions and say nothing about how much
    # work was asked for.
    it "adds what each person's agent read and wrote new, and leaves the cache out" do
      create(:agent_usage, membership: membership, agent: "claude", input_tokens: 1_000, cached_tokens: 9_000_000, output_tokens: 200)
      create(:agent_usage, membership: membership, agent: "claude", input_tokens: 500, cached_tokens: 9_000_000, output_tokens: 100)
      create(:agent_usage, membership: membership, agent: "codex", input_tokens: 70, cached_tokens: 0, output_tokens: 7)

      expect(tenant.team.agent_usages.tokens_by_agent).to eq(
        [ membership.id, "claude" ] => 1_800, [ membership.id, "codex" ] => 77
      )
    end
  end

  it "goes when the person leaves the team" do
    create(:agent_usage, membership: membership)
    create(:agent_limit, membership: membership)

    membership.destroy!

    expect(described_class.count).to eq(0)
    expect(AgentLimit.count).to eq(0)
  end
end
