# frozen_string_literal: true

source "https://rubygems.org"

ruby file: ".ruby-version"

# ---------------------------------------------------------------------------
# Framework
# ---------------------------------------------------------------------------
gem "rails", "~> 8.1.4", ">= 8.1.4.1"
gem "propshaft"                       # asset pipeline
gem "pg", "~> 1.1"
gem "puma", ">= 6.0"
gem "bootsnap", require: false
gem "tzinfo-data", platforms: %i[windows jruby]

# ---------------------------------------------------------------------------
# Frontend — server-rendered Rails. No SPA, no Tailwind, no React/Vue.
# ---------------------------------------------------------------------------
gem "turbo-rails"
gem "stimulus-rails"
gem "jsbundling-rails"                # esbuild
gem "cssbundling-rails"               # dart-sass

# ---------------------------------------------------------------------------
# Authentication & authorization
# ---------------------------------------------------------------------------
gem "devise", "~> 5.0"
gem "pundit", "~> 2.5"
gem "bcrypt", "~> 3.1"

# Sign in with Google. The client half of OAuth — state, the code exchange,
# verifying Google's ID token against its published keys — is exactly specified
# and easy to get subtly wrong by hand. OmniAuth is Devise's own integration
# point for this, and the Google strategy is the maintained one. The CSRF gem
# is not optional: OmniAuth 2 makes the request phase POST-only for exactly the
# reason that gem exists, and without it the Rails form token is not checked on
# that POST.
gem "omniauth-google-oauth2", "~> 1.2"
gem "omniauth-rails_csrf_protection", "~> 1.0"

# ---------------------------------------------------------------------------
# Background work
# ---------------------------------------------------------------------------
gem "sidekiq", "~> 8.0"
# Action Cable's Redis adapter (Rails 8.1) refuses redis 6. It fails on the
# first broadcast, in production only: dev and test use other adapters.
gem "redis", ">= 5.0", "< 6"

# ---------------------------------------------------------------------------
# Billing
# ---------------------------------------------------------------------------
gem "stripe", "~> 19.0"

# ---------------------------------------------------------------------------
# AI — the evening summary of each team's day. Anthropic's own SDK rather than
# a hand-rolled HTTP call: it owns retries, timeouts and typed errors, which
# are exactly the parts that go subtly wrong by hand.
# ---------------------------------------------------------------------------
gem "anthropic", "~> 2.4"

# ---------------------------------------------------------------------------
# Push — notifications to the iOS app. Apple's push service speaks HTTP/2 and
# nothing else, which Ruby's own Net::HTTP does not, so this is the one place a
# second HTTP client earns its keep. jwt signs the token Apple asks for; it was
# already here by way of the Google sign-in gems.
# ---------------------------------------------------------------------------
gem "httpx", "~> 1.4"
gem "jwt", "~> 3.1"

# ---------------------------------------------------------------------------
# AWS — SES for mail, S3 for Active Storage.
# Credentials come from the EC2 instance IAM role, never from static keys.
# ---------------------------------------------------------------------------
gem "aws-actionmailer-ses", "~> 1.0"
gem "aws-sdk-s3", require: false
gem "image_processing", "~> 2.3"
# image_processing 2 no longer brings libvips' Ruby binding with it, and Active
# Storage needs it both to resize pictures and to read their size. Not loaded
# at boot: it opens libvips the moment it is required, and a machine without
# libvips must still start. Active Storage requires it when it needs it.
gem "ruby-vips", "~> 2.3", require: false

# ---------------------------------------------------------------------------
# Observability
# ---------------------------------------------------------------------------
gem "sentry-ruby"
gem "sentry-rails"
gem "sentry-sidekiq"

group :development, :test do
  gem "debug", platforms: %i[mri windows], require: "debug/prelude"
  gem "dotenv-rails"
  gem "rspec-rails", "~> 8.0"
  gem "factory_bot_rails"
  gem "faker"
end

group :development do
  gem "web-console"
  gem "letter_opener_web", "~> 3.0"
  gem "annotaterb"
  gem "foreman"

  # Quality gates. The committed config files are the source of truth;
  # editor integrations only mirror them.
  gem "rubocop-rails-omakase", require: false
  gem "rubocop-rspec", require: false
  gem "brakeman", require: false
  gem "bundler-audit", require: false
end

group :test do
  gem "capybara"
  gem "selenium-webdriver"
  gem "shoulda-matchers", "~> 6.0"
  gem "webmock"
  gem "simplecov", require: false
end
