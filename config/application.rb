# frozen_string_literal: true

require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
# require "action_mailbox/engine"
# require "action_text/engine"
require "action_view/railtie"
require "action_cable/engine"
# require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Multitasking
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    config.time_zone = "UTC"

    # Generators: RSpec only, no fixtures, no helper/asset cruft.
    config.generators do |g|
      g.test_framework :rspec,
                       fixtures: false,
                       view_specs: false,
                       helper_specs: false,
                       routing_specs: false
      g.helper false
      g.system_tests = nil
    end

    # Background work goes through Active Job -> Sidekiq. Everything that can be
    # deferred is deferred, including all mail.
    config.active_job.queue_adapter = :sidekiq

    # The product's display name — the only place it is written down. Views,
    # mailers and the PWA manifest all read it through the `app_name` helper,
    # so renaming the application does not mean hunting through templates.
    config.x.app_name = ENV.fetch("APP_NAME", "Done")

    # One line about the product, for search results, link previews and the
    # manifest. A page with something better to say sets content_for :description.
    config.x.app_description = "One cheerful inbox for everything you're juggling. Tick it off and watch the pile grow."

    # The answer.cloud organization whose inbox gets invite requests from the
    # home page. Public, not a secret — see invite_controller.js.
    config.x.answer_cloud_organization_id = 3

    # Application-wide host, used by mailers and anything building absolute URLs.
    # APP_HOST wins; otherwise app_host from credentials, so a server needs no
    # variable for it. Production has no localhost fallback: with neither set it
    # still boots (so credentials:edit works), and mail fails at send time.
    config.x.app_host     = ENV["APP_HOST"].presence || credentials.app_host.presence ||
                            ("localhost:3000" unless Rails.env.production?)
    config.x.app_protocol = ENV.fetch("APP_PROTOCOL") { Rails.env.production? ? "https" : "http" }

    # Names the app used to live at, comma-separated. Still answered, because a
    # hook, a connector or a webhook set up under an old name cannot be told
    # it moved — see RedirectsFormerHosts for what a browser gets instead.
    config.x.former_hosts = ENV.fetch("APP_FORMER_HOSTS", "").split(",").map(&:strip).compact_blank
    config.x.mailer_from  = ENV.fetch("MAILER_FROM", "noreply@example.com")
    config.x.support_email = ENV.fetch("SUPPORT_EMAIL", "support@example.com")

    # Sign in with Google: the OAuth client Google issued for this deployment.
    # Optional — blank means off. The sign-in and sign-up pages only show the
    # button when a client id is present, and nothing else in the application
    # depends on it. See SKILL.md §2a.
    config.x.google_client_id     = credentials.dig(:google, :client_id)
    config.x.google_client_secret = credentials.dig(:google, :client_secret)

    # The evening summary of each team's day. Optional — blank means off: the
    # job still runs and quietly writes nothing. See Summaries::SummarizeDay.
    config.x.anthropic_api_key = credentials.dig(:anthropic, :api_key)

    # Slack: react to a message with a pin and it becomes a task. Optional —
    # blank means off. The app is created from the manifest on the connections
    # page; see SlackConnection and README.md.
    #
    # Slack's client id looks like a decimal number, and unquoted YAML reads it
    # as one, rounded — Slack then says "Invalid client_id". Only a quoted
    # string is the real id, so anything else counts as not set.
    config.x.slack_client_id      = credentials.dig(:slack, :client_id).then { |id| id if id.is_a?(String) }
    config.x.slack_client_secret  = credentials.dig(:slack, :client_secret)
    config.x.slack_signing_secret = credentials.dig(:slack, :signing_secret)

    # Push notifications to the iOS app, through Apple's push service.
    # Optional — blank means off: devices still register and nothing is sent.
    # The key is the text of the .p8 file from the Apple Developer account,
    # the key id names it, and the team id names the account. The topic is the
    # app's bundle id. See Push::Apns and README.md.
    config.x.apns_key     = credentials.dig(:apns, :key)
    config.x.apns_key_id  = credentials.dig(:apns, :key_id)
    config.x.apns_team_id = credentials.dig(:apns, :team_id)
    config.x.apns_topic   = ENV.fetch("APNS_TOPIC", "site.ansr.done")
  end
end
