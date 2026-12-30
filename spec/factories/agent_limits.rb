# frozen_string_literal: true

FactoryBot.define do
  factory :agent_limit do
    membership
    team { membership.team }
    agent { "claude" }
    window_minutes { AgentLimit::WEEK }
    used_percent { 40 }
    resets_at { 3.days.from_now }
    reported_at { Time.current }
  end
end
