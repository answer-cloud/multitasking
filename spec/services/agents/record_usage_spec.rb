# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::RecordUsage do
  include ActiveSupport::Testing::TimeHelpers

  let(:tenant) { create_tenant }
  let(:membership) { tenant.member.membership_for(tenant.team) }
  let(:noon) { Time.utc(2026, 12, 30, 12, 0) }

  around { |example| travel_to(noon) { example.run } }

  def record(**report)
    described_class.call(membership: membership, agent: "claude", external_id: "session-1", **report)
  end

  def day(date, input: 100, cached: 2_000, output: 30)
    { day: date, input_tokens: input, cached_tokens: cached, output_tokens: output }
  end

  def week(used, resets_at: noon + 3.days)
    { window_minutes: 10_080, used_percent: used, resets_at: resets_at.to_i }
  end

  describe "idempotency" do
    # The hook sends each day's total so far, after every turn. The second
    # report of a day is the newer total, not more tokens on top.
    it "replaces a day's tokens with the later total, and never adds to them" do
      record(days: [ day("2026-12-30", input: 100) ])
      record(days: [ day("2026-12-30", input: 250) ])

      expect(membership.agent_usages.sole).to have_attributes(input_tokens: 250, cached_tokens: 2_000, output_tokens: 30)
    end

    it "keeps one limit a window, however many times it is told" do
      2.times { record(limits: [ week(40) ]) }

      expect(membership.agent_limits.count).to eq(1)
    end

    it "keeps two sessions on the same day apart" do
      record(days: [ day("2026-12-30") ])
      described_class.call(membership: membership, agent: "claude", external_id: "session-2", days: [ day("2026-12-30") ])

      expect(membership.agent_usages.count).to eq(2)
    end
  end

  describe "limits" do
    it "keeps each window the agent counts in, with when it starts again" do
      record(plan: "max", limits: [ week(40), { window_minutes: 300, used_percent: 12.4, resets_at: (noon + 2.hours).iso8601 } ])

      expect(membership.agent_limits.order(:window_minutes).pluck(:window_minutes, :used_percent, :resets_at, :plan)).to eq([
        [ 300, 12.4, noon + 2.hours, "max" ],
        [ 10_080, 40, noon + 3.days, "max" ]
      ])
    end

    # Two machines, one plan. The laptop that was shut an hour ago must not
    # overwrite what the desktop said a minute ago.
    it "lets a later reading win, whichever arrives last" do
      record(limits: [ week(60) ], seen_at: (noon - 1.minute).to_i)
      record(limits: [ week(35) ], seen_at: (noon - 1.hour).to_i)

      expect(membership.agent_limits.sole).to have_attributes(used_percent: 60, reported_at: noon - 1.minute)
    end

    it "does not believe a reading from the future" do
      record(limits: [ week(60) ], seen_at: (noon + 1.year).to_i)

      expect(membership.agent_limits.sole.reported_at).to eq(noon)
    end

    it "keeps a percentage a percentage" do
      record(limits: [ week(412) ])

      expect(membership.agent_limits.sole.used_percent).to eq(100)
    end
  end

  describe "what it will not take" do
    it "refuses an agent it has never heard of, and writes nothing" do
      result = described_class.call(membership: membership, agent: "skynet", external_id: "x", days: [ day("2026-12-30") ])

      expect(result).to be_failure
      expect(AgentUsage.count).to eq(0)
    end

    # It is all a stranger's machine's word. A bad line is dropped; the good
    # ones beside it are kept.
    it "drops what is not a day or a number, and keeps the rest" do
      record(
        days: [ day("yesterday"), day("2031-01-01"), day("2026-12-30", input: -5, cached: "lots", output: 30) ],
        limits: [ { window_minutes: 0, used_percent: 10 }, { window_minutes: 300, used_percent: "plenty" }, week(40) ]
      )

      expect(membership.agent_usages.sole).to have_attributes(day: Date.new(2026, 12, 30), input_tokens: 0, cached_tokens: 0, output_tokens: 30)
      expect(membership.agent_limits.sole.window_minutes).to eq(10_080)
    end

    it "takes no more days than a month" do
      record(days: (1..40).map { |n| day((Date.new(2026, 12, 30) - n).iso8601) })

      expect(membership.agent_usages.count).to eq(described_class::MAX_DAYS)
    end

    it "writes to the membership's own team and nobody else's" do
      other = create_tenant

      record(days: [ day("2026-12-30") ], limits: [ week(40) ])

      expect(other.team.agent_usages).to be_empty
      expect(other.team.agent_limits).to be_empty
      expect(tenant.team.agent_usages.sole.membership).to eq(membership)
    end
  end
end
