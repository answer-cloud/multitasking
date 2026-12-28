# frozen_string_literal: true

# Sends a page asked for under a name the app used to have to the same page
# under the one it has now, so a bookmark or a link in an old email still lands.
#
# Only pages, and only reads. This is included in ApplicationController and
# nowhere else on purpose: the hook, the connectors, Stripe and Slack talk to
# controllers that do not descend from it, and they are answered where they
# asked. A hook does not follow a redirect, and a connector checks that the
# address it was given is the one that answers — moving either would break it
# on every machine it is installed on.
#
# Runs before the sign-in check, so nobody signs in under the old name: a
# session cookie belongs to one host and would not follow them across.
module RedirectsFormerHosts
  extend ActiveSupport::Concern

  included do
    before_action :redirect_to_current_host, if: :asked_under_former_host?
  end

  private

  def asked_under_former_host?
    (request.get? || request.head?) && Rails.configuration.x.former_hosts.include?(request.host)
  end

  # The host comes from configuration and never from the request, so this
  # cannot be pointed anywhere but here.
  def redirect_to_current_host
    config = Rails.configuration.x

    redirect_to "#{config.app_protocol}://#{config.app_host}#{request.fullpath}",
                status: :moved_permanently, allow_other_host: true
  end
end
