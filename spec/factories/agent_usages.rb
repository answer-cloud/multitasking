# frozen_string_literal: true

FactoryBot.define do
  factory :agent_usage do
    membership
    team { membership.team }
    agent { "claude" }
    sequence(:external_id) { |n| "session-#{n}" }
    day { Date.current }
    input_tokens { 1_000 }
    cached_tokens { 20_000 }
    output_tokens { 500 }
  end
end
