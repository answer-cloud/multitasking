# frozen_string_literal: true

# Apple's push service, as this app talks to it. The key is made fresh for each
# run: Apple signs nothing here, so any key of the right kind stands in for the
# one in credentials, and no real one is ever near a spec.
module PushHelpers
  APNS = %r{\Ahttps://api\.(?:sandbox\.)?push\.apple\.com/3/device/}

  def apns_key = @apns_key ||= OpenSSL::PKey::EC.generate("prime256v1")

  def configure_apns
    allow(Rails.configuration.x).to receive_messages(apns_key: apns_key.to_pem, apns_key_id: "KEY1234567", apns_team_id: "TEAM123456")
  end

  def apns_answers(status = 200, reason: nil)
    stub_request(:post, APNS).to_return(status: status, body: reason ? { reason: reason }.to_json : "")
  end
end

RSpec.configure do |config|
  config.include PushHelpers
end
