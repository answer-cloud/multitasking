# frozen_string_literal: true

# An app somebody connects to their account — Claude, ChatGPT, Codex,
# Antigravity — so it can ask what they got done, and add to their list. See
# McpController.
#
# Apps register themselves (Oauth::ClientsController) and nobody vets them, so
# a client's name is only what it calls itself. What can be trusted is where it
# sends a person back to: the consent page shows that address, and an
# authorization goes only to one registered here, letter for letter.
# == Schema Information
#
# Table name: oauth_clients
#
#  id            :bigint           not null, primary key
#  name          :string           not null
#  redirect_uris :string           default([]), not null, is an Array
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  client_id     :string           not null
#
# Indexes
#
#  index_oauth_clients_on_client_id  (client_id) UNIQUE
#
class OauthClient < ApplicationRecord
  LOOPBACK = %w[localhost 127.0.0.1 ::1 [::1]].freeze

  has_many :grants, class_name: "OauthGrant", dependent: :destroy

  has_secure_token :client_id

  validates :name, presence: true, length: { maximum: 120 }
  validates :redirect_uris, length: { minimum: 1, maximum: 10, message: "must list between 1 and 10 addresses" }
  validate :redirect_uris_are_safe

  normalizes :name, with: ->(name) { name.to_s.squish.first(120) }

  # The registered address this one matches, or nil. Exact, never a prefix: a
  # looser match is how a code ends up at somebody else's server.
  def registered(redirect_uri) = redirect_uris.find { |uri| uri == redirect_uri.to_s }

  # Where a task it adds says it came from. Only a label, from the name the app
  # gave itself, so it decides nothing; an app nobody recognises is an
  # assistant.
  def source
    case name
    when /chatgpt|openai/i then "chatgpt"
    when /codex/i then "codex"
    when /antigravity|gemini/i then "antigravity"
    when /claude/i then "claude"
    else "assistant"
    end
  end

  private

  # https, or plain http to this machine — which is where a command-line app
  # listens for its answer. No custom schemes: a browser hands an unknown one to
  # whichever app claims it.
  def redirect_uris_are_safe
    return if redirect_uris.all? { |uri| safe?(uri) }

    errors.add(:redirect_uris, "must each be an https address, or http on localhost")
  end

  def safe?(value)
    uri = URI.parse(value.to_s)
    return false if value.to_s.length > 2_000 || uri.host.blank? || uri.fragment

    uri.scheme == "https" || (uri.scheme == "http" && LOOPBACK.include?(uri.host))
  rescue URI::InvalidURIError
    false
  end
end
