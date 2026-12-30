# frozen_string_literal: true

require "rails_helper"

RSpec.describe "The usage page" do
  let(:tenant) { create_tenant }
  let(:owner_membership) { tenant.owner.membership_for(tenant.team) }
  let(:member_membership) { tenant.member.membership_for(tenant.team) }

  def rows = Nokogiri::HTML(response.body).css("tbody tr").map { |row| row.text.squish }

  it "requires authentication" do
    get usage_path

    expect(response).to redirect_to(new_user_session_path)
  end

  it "says so when nobody's hook has reported anything" do
    sign_in tenant.owner

    get usage_path

    expect(response.body).to include("Nothing reported yet")
    expect(response.body).not_to include("<table")
  end

  describe "for an admin" do
    before { sign_in tenant.owner }

    it "shows everybody's weekly limit, when it resets, and the week's tokens" do
      create(:agent_limit, membership: member_membership, agent: "codex", used_percent: 84, plan: "pro", resets_at: 3.days.from_now)
      create(:agent_limit, membership: member_membership, agent: "codex", window_minutes: 300, used_percent: 12)
      create(:agent_usage, membership: member_membership, agent: "codex", input_tokens: 1_200_000, output_tokens: 34_000)

      get usage_path

      row = rows.find { |text| text.include?(tenant.member.name) }
      expect(row).to include("Codex · pro", "84% used", "in 3 days", "12% of 5 hours", "1.23M")
    end

    it "lists somebody whose agents have said nothing, so it is plain they are not set up" do
      create(:agent_limit, membership: owner_membership)

      get usage_path

      expect(rows).to include("#{tenant.member.name} Nothing reported yet.")
    end

    it "shows an agent that reports tokens and no limit, like Antigravity" do
      create(:agent_usage, membership: member_membership, agent: "antigravity", input_tokens: 900, output_tokens: 50)

      get usage_path

      expect(rows.find { |text| text.include?("Antigravity") }).to include("No limit reported", "950")
    end

    # Last week's 97% is not this week's.
    it "shows a limit whose week has ended as unused" do
      create(:agent_limit, membership: member_membership, used_percent: 97, resets_at: 1.hour.ago)

      get usage_path

      expect(rows.find { |text| text.include?(tenant.member.name) }).to include("0% used", "Reset about 1 hour ago")
    end

    it "leaves out tokens from more than a week ago" do
      create(:agent_usage, membership: member_membership, day: 8.days.ago.to_date, input_tokens: 777_000, output_tokens: 0)
      create(:agent_usage, membership: member_membership, day: Date.current, input_tokens: 2_000, output_tokens: 0)

      get usage_path

      expect(response.body).to include("2K")
      expect(response.body).not_to include("777K")
      expect(response.body).not_to include("779K")
    end
  end

  describe "for a member" do
    before { sign_in tenant.member }

    # Seeing who has room left is an admin's job. A member's page is their
    # own numbers, without even the names of the colleagues it leaves out.
    it "shows their own usage and nobody else's" do
      create(:agent_limit, membership: member_membership, used_percent: 41)
      create(:agent_limit, membership: owner_membership, used_percent: 88)

      get usage_path

      expect(response.body).to include("41% used")
      expect(response.body).not_to include("88% used")
      expect(response.body).not_to include(CGI.escapeHTML(tenant.owner.name))
    end
  end

  describe "isolation" do
    it "never shows another team's usage, even to an owner" do
      other = create_tenant
      theirs = other.member.membership_for(other.team)
      create(:agent_limit, membership: theirs, used_percent: 66, plan: "theirs-plan")
      create(:agent_usage, membership: theirs, input_tokens: 5_550_000, output_tokens: 0)
      create(:agent_limit, membership: owner_membership, used_percent: 22)
      sign_in tenant.owner

      get usage_path

      expect(response.body).to include("22% used")
      expect(response.body).not_to include("66% used")
      expect(response.body).not_to include("theirs-plan")
      expect(response.body).not_to include("5.55M")
      expect(response.body).not_to include(CGI.escapeHTML(other.member.name))
    end
  end
end
