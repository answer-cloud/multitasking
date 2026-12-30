# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Inbox: what an agent's session used" do
  include ActiveSupport::Testing::TimeHelpers

  let(:tenant) { create_tenant }
  let(:membership) { tenant.member.membership_for(tenant.team) }
  let(:headers) { { "Authorization" => "Bearer #{membership.inbox_token}" } }
  let(:noon) { Time.utc(2026, 12, 30, 12, 0) }
  let(:report) do
    {
      agent: "codex", external_id: "thread-1", plan: "pro", seen_at: noon.to_i,
      days: [ { day: "2026-12-29", input_tokens: 900, cached_tokens: 40_000, output_tokens: 120 },
              { day: "2026-12-30", input_tokens: 300, cached_tokens: 9_000, output_tokens: 80 } ],
      limits: [ { window_minutes: 10_080, used_percent: 41.5, resets_at: (noon + 2.days).to_i } ]
    }
  end

  around { |example| travel_to(noon) { example.run } }

  def send_usage(params, with: headers)
    post inbox_usage_path, params: params, headers: with, as: :json
  end

  describe "authentication" do
    it "refuses a request with no token" do
      send_usage(report, with: {})

      expect(response).to have_http_status(:unauthorized)
      expect(AgentUsage.count).to eq(0)
    end

    it "refuses a wrong token" do
      send_usage(report, with: { "Authorization" => "Bearer nope" })

      expect(response).to have_http_status(:unauthorized)
      expect(AgentLimit.count).to eq(0)
    end

    # The token alone says whose it is. A team or a person named in the body
    # is ignored, so a hook can never report into another team, or pin its
    # usage on a colleague.
    it "records only for the token's owner, whatever the body says" do
      other = create_tenant
      colleague = tenant.owner.membership_for(tenant.team)

      send_usage(report.merge(team_id: other.team.id, membership_id: colleague.id))

      expect(AgentUsage.pluck(:team_id, :membership_id).uniq).to eq([ [ tenant.team.id, membership.id ] ])
      expect(AgentLimit.pluck(:team_id, :membership_id)).to eq([ [ tenant.team.id, membership.id ] ])
    end
  end

  describe "recording" do
    it "keeps each day's tokens and the weekly limit as the agent gave them" do
      send_usage(report)

      expect(response).to have_http_status(:no_content)
      expect(membership.agent_usages.order(:day).pluck(:day, :input_tokens, :cached_tokens, :output_tokens)).to eq([
        [ Date.new(2026, 12, 29), 900, 40_000, 120 ],
        [ Date.new(2026, 12, 30), 300, 9_000, 80 ]
      ])
      expect(membership.agent_limits.sole).to have_attributes(
        agent: "codex", window_minutes: 10_080, used_percent: 41.5, plan: "pro", resets_at: noon + 2.days, reported_at: noon
      )
    end

    it "refuses an agent it has never heard of" do
      send_usage(report.merge(agent: "skynet"))

      expect(response).to have_http_status(:unprocessable_content)
      expect(AgentUsage.count).to eq(0)
    end
  end
end
