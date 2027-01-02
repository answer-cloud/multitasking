# frozen_string_literal: true

FactoryBot.define do
  factory :push_device do
    user
    sequence(:token) { |n| n.to_s(16).rjust(64, "0") }
    environment { "sandbox" }
  end
end
