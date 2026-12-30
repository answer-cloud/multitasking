# frozen_string_literal: true

require "rails_helper"

RSpec.describe AgentLimit do
  include ActiveSupport::Testing::TimeHelpers

  it "is what the agent said while its window is still open" do
    limit = build(:agent_limit, used_percent: 62, resets_at: 2.days.from_now)

    expect(limit).to have_attributes(lapsed?: false, used: 62, left: 38)
  end

  # Nothing is reported while somebody is away, so the last word can be about
  # a week that has since ended. That week's 97% is not this week's.
  it "reads as unused once its window has started again" do
    limit = create(:agent_limit, used_percent: 97, resets_at: 1.hour.from_now)

    travel 2.hours do
      expect(limit).to have_attributes(lapsed?: true, used: 0, left: 100)
    end
  end

  it "never lapses when the agent gave no reset" do
    expect(build(:agent_limit, used_percent: 50, resets_at: nil)).to have_attributes(lapsed?: false, used: 50)
  end

  it "knows a week from the shorter windows" do
    expect(build(:agent_limit, window_minutes: 10_080)).to be_weekly
    expect(build(:agent_limit, window_minutes: 300)).not_to be_weekly
  end

  it "refuses a percentage that is not one" do
    expect(build(:agent_limit, used_percent: 140)).not_to be_valid
    expect(build(:agent_limit, used_percent: -1)).not_to be_valid
  end

  it "refuses an agent that is not one of ours" do
    expect(build(:agent_limit, agent: "skynet")).not_to be_valid
  end
end
