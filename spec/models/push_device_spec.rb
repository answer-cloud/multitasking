# frozen_string_literal: true

require "rails_helper"

RSpec.describe PushDevice do
  let(:user) { create(:user) }
  let(:token) { "ab12" * 16 }

  describe "validations" do
    subject { build(:push_device, token: token) }

    it { is_expected.to belong_to(:user) }
    it { is_expected.to validate_presence_of(:token) }
    it { is_expected.to validate_uniqueness_of(:token) }
    it { is_expected.to validate_inclusion_of(:environment).in_array(%w[sandbox production]) }
  end

  describe "claiming the phone in a cookie" do
    it "makes it the person's, with the push service the app named" do
      device = described_class.claim("production:#{token}", user: user)

      expect(device).to have_attributes(user: user, token: token, environment: "production")
    end

    it "keeps one row for a phone that claims again" do
      described_class.claim("sandbox:#{token}", user: user)

      expect { described_class.claim("sandbox:#{token}", user: user) }.not_to change(described_class, :count)
    end

    it "treats a token as the same token whatever case its hex is in" do
      described_class.claim("sandbox:#{token.upcase}", user: user)

      expect(described_class.pluck(:token)).to eq([ token ])
    end

    it "follows a phone from Apple's sandbox to production, as a build from the App Store replaces one from Xcode" do
      described_class.claim("sandbox:#{token}", user: user)

      described_class.claim("production:#{token}", user: user)

      expect(described_class.pluck(:environment)).to eq([ "production" ])
    end

    it "makes nothing of a cookie that is not an environment and a token" do
      claims = [ nil, "", token, "sandbox:", "sandbox:#{"z" * 64}", "sandbox:#{"a" * 10}", "elsewhere:#{token}", "sandbox:#{token}\nmore" ]

      expect(claims.map { |claim| described_class.claim(claim, user: user) }).to all(be_nil)
      expect(described_class.count).to eq(0)
    end
  end

  describe "releasing it" do
    it "forgets the person's phone" do
      described_class.claim("sandbox:#{token}", user: user)

      described_class.release("sandbox:#{token}", user: user)

      expect(described_class.count).to eq(0)
    end

    it "leaves a phone that is somebody else's" do
      create(:push_device, token: token)

      described_class.release("sandbox:#{token}", user: user)

      expect(described_class.count).to eq(1)
    end

    it "does nothing with no cookie" do
      create(:push_device, user: user)

      described_class.release(nil, user: user)

      expect(described_class.count).to eq(1)
    end
  end

  it "goes when its person's account does" do
    create(:push_device, user: user)

    user.destroy!

    expect(described_class.count).to eq(0)
  end
end
