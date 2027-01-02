# frozen_string_literal: true

require "rails_helper"

RSpec.describe Push::Apns do
  let(:device) { create(:push_device, token: "ab12" * 16, environment: "sandbox") }
  let(:alert) { { title: "Review Claude: Fix the navbar", subtitle: nil, body: "Done. 3 files changed." } }

  def deliver(to = device) = described_class.new.deliver(to, alert: alert, path: "/dashboard", collapse_id: "task-1-100")

  describe "being configured" do
    it "is off until the key, its id and the team's id are all in credentials" do
      expect(described_class.configured?).to be(false)

      configure_apns

      expect(described_class.configured?).to be(true)
    end

    it "is off with the key alone" do
      allow(Rails.configuration.x).to receive_messages(apns_key: apns_key.to_pem, apns_key_id: nil, apns_team_id: nil)

      expect(described_class.configured?).to be(false)
    end
  end

  describe "sending" do
    before { configure_apns }

    it "asks the service that issued the phone's token, and no other" do
      sandbox = stub_request(:post, "https://api.sandbox.push.apple.com/3/device/#{device.token}")
      production = stub_request(:post, "https://api.push.apple.com/3/device/#{"cd34" * 16}")

      deliver
      deliver(create(:push_device, token: "cd34" * 16, environment: "production"))

      expect(sandbox).to have_been_requested.once
      expect(production).to have_been_requested.once
    end

    it "sends what to show and where a tap goes, with nothing it was not given" do
      apns_answers

      deliver

      expect(a_request(:post, PushHelpers::APNS).with { |request|
        JSON.parse(request.body) == {
          "aps" => { "alert" => { "title" => "Review Claude: Fix the navbar", "body" => "Done. 3 files changed." }, "sound" => "default" },
          "path" => "/dashboard"
        }
      }).to have_been_made
    end

    it "names the app, and the arrival, so a second send of it shows once" do
      apns_answers

      deliver

      expect(a_request(:post, PushHelpers::APNS).with(headers: {
        "apns-topic" => "site.ansr.done", "apns-push-type" => "alert", "apns-collapse-id" => "task-1-100"
      })).to have_been_made
    end

    # The real check: the token verifies against the key's public half, and
    # carries the two ids Apple looks the key up by.
    it "signs in with a token made from the key in credentials" do
      apns_answers

      deliver

      expect(a_request(:post, PushHelpers::APNS).with { |request|
        payload, header = JWT.decode(request.headers["Authorization"].delete_prefix("bearer "), apns_key, true, algorithm: "ES256")
        payload["iss"] == "TEAM123456" && header["kid"] == "KEY1234567"
      }).to have_been_made
    end
  end

  describe "when Apple says no" do
    before { configure_apns }

    it "says the phone is gone when Apple no longer knows the token" do
      apns_answers(410, reason: "Unregistered")

      expect { deliver }.to raise_error(described_class::Gone)
    end

    it "says the phone is gone when the token was never one of this app's" do
      apns_answers(400, reason: "BadDeviceToken")

      expect { deliver }.to raise_error(described_class::Gone)
    end

    it "says to try again later when Apple is busy" do
      apns_answers(503)

      expect { deliver }.to raise_error(described_class::Unavailable)
    end

    it "says to try again later when Apple cannot be reached" do
      stub_request(:post, PushHelpers::APNS).to_timeout

      expect { deliver }.to raise_error(described_class::Unavailable)
    end

    # Not Gone: a refused key is this app's fault, and no reason to forget
    # anybody's phone.
    it "does not blame the phone when it is the key Apple refuses" do
      apns_answers(403, reason: "InvalidProviderToken")

      expect { deliver }.to raise_error(described_class::Error) { |error|
        expect(error).not_to be_a(described_class::Gone)
        expect(error).not_to be_a(described_class::Unavailable)
      }
    end
  end
end
