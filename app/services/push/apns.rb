# frozen_string_literal: true

module Push
  # The one call this app makes to Apple's push service: show this on that
  # phone. Apple speaks HTTP/2 only, which is what HTTPX is here for.
  #
  # Apple knows this app by a signing key from the Apple Developer account: a
  # .p8 file, its key id, and the team's id, all three in credentials under
  # `apns:`. Blank means off — see .configured? and README.md.
  #
  # The key signs a short-lived token sent with each request. Apple refuses a
  # token over an hour old, and refuses an app that mints a new one more than
  # every twenty minutes, so one is kept for forty.
  class Apns
    # Apple said no, and will say no again.
    class Error < StandardError; end

    # Apple is busy or out of reach. Worth trying again later.
    class Unavailable < Error; end

    # The phone no longer has the app, or the token was never Apple's. The
    # device behind it is dead.
    class Gone < Error; end

    HOSTS = {
      "production" => "https://api.push.apple.com",
      "sandbox"    => "https://api.sandbox.push.apple.com"
    }.freeze

    GONE = %w[BadDeviceToken Unregistered DeviceTokenNotForTopic].freeze
    TOKEN_LIFE = 40.minutes
    TOKEN_CACHE_KEY = "push/apns/provider_token"

    # A notification nobody has seen after a day is about a turn long finished.
    SHELF_LIFE = 1.day

    def self.configured?
      config = Rails.configuration.x
      [ config.apns_key, config.apns_key_id, config.apns_team_id ].all?(&:present?)
    end

    # `alert` is Apple's own: a title, a body, and a subtitle if there is one.
    # `path` is where the app goes when the notification is tapped. Two sent
    # with one `collapse_id` show as one, which is what makes sending twice safe.
    def deliver(device, alert:, path:, collapse_id:)
      response = http.post("#{HOSTS.fetch(device.environment)}/3/device/#{device.token}",
                           headers: headers(collapse_id), json: payload(alert, path))
      raise Unavailable, response.error.class.name if response.is_a?(HTTPX::ErrorResponse)

      check(response)
    end

    private

    def http = @http ||= HTTPX.with(timeout: { connect_timeout: 5, request_timeout: 10 })

    def headers(collapse_id)
      {
        "authorization"    => "bearer #{provider_token}",
        "apns-topic"       => Rails.configuration.x.apns_topic,
        "apns-push-type"   => "alert",
        "apns-priority"    => "10",
        "apns-expiration"  => SHELF_LIFE.from_now.to_i.to_s,
        "apns-collapse-id" => collapse_id
      }
    end

    def payload(alert, path)
      { aps: { alert: alert.compact, sound: "default" }, path: path }
    end

    def check(response)
      return true if response.status == 200

      reason = reason_in(response)
      raise Gone, reason if response.status == 410 || GONE.include?(reason)
      raise Unavailable, "HTTP #{response.status} #{reason}".strip if response.status == 429 || response.status >= 500

      # Apple has stopped believing the token before this app stopped using it.
      # The next try signs a new one.
      if reason == "ExpiredProviderToken"
        Rails.cache.delete(TOKEN_CACHE_KEY)
        raise Unavailable, reason
      end

      raise Error, "HTTP #{response.status} #{reason}".strip
    end

    def reason_in(response)
      JSON.parse(response.body.to_s)["reason"].to_s
    rescue JSON::ParserError
      ""
    end

    def provider_token
      Rails.cache.fetch(TOKEN_CACHE_KEY, expires_in: TOKEN_LIFE) do
        config = Rails.configuration.x
        key = OpenSSL::PKey::EC.new(config.apns_key)

        JWT.encode({ iss: config.apns_team_id.to_s, iat: Time.current.to_i }, key, "ES256", { kid: config.apns_key_id.to_s })
      end
    end
  end
end
