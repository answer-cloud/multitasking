# frozen_string_literal: true

# One person's say-so that one app may read what they got done, and add tasks.
#
# A grant starts as a one-time code handed to the app through the person's
# browser, and becomes an access token and a refresh token when the app trades
# the code in (Oauth::TokensController). Deleting the row is disconnecting.
#
# It belongs to the person and not to a team: "what did I do" does not care
# which team the work was for. It unlocks nothing by itself — WorkLog and
# Tasks::AddFromChat go through the person's memberships, so leaving a team
# ends the app's view of it and its way onto its lists.
#
# Only digests are stored. The code and the tokens are shown once, to the app,
# and a copy of this table lets nobody in.
# == Schema Information
#
# Table name: oauth_grants
#
#  id                   :bigint           not null, primary key
#  access_expires_at    :datetime
#  access_token_digest  :string
#  code_challenge       :string           not null
#  code_digest          :string
#  code_expires_at      :datetime
#  redirect_uri         :string           not null
#  refresh_token_digest :string
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  oauth_client_id      :bigint           not null
#  user_id              :bigint           not null
#
# Indexes
#
#  index_oauth_grants_on_access_token_digest   (access_token_digest) UNIQUE WHERE (access_token_digest IS NOT NULL)
#  index_oauth_grants_on_code_digest           (code_digest) UNIQUE WHERE (code_digest IS NOT NULL)
#  index_oauth_grants_on_oauth_client_id       (oauth_client_id)
#  index_oauth_grants_on_refresh_token_digest  (refresh_token_digest) UNIQUE WHERE (refresh_token_digest IS NOT NULL)
#  index_oauth_grants_on_user_id               (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (oauth_client_id => oauth_clients.id)
#  fk_rails_...  (user_id => users.id)
#
class OauthGrant < ApplicationRecord
  CODE_LIFETIME = 10.minutes
  ACCESS_LIFETIME = 1.hour

  belongs_to :user
  belongs_to :oauth_client

  validates :redirect_uri, :code_challenge, presence: true

  # Traded in for tokens: the ones an app can use, and the connections page lists.
  scope :connected, -> { where.not(refresh_token_digest: nil) }
  # Approved, and the app never came back for its tokens.
  scope :abandoned, -> { where(refresh_token_digest: nil, code_expires_at: ..Time.current) }

  def self.digest(secret) = OpenSSL::Digest::SHA256.hexdigest(secret.to_s)

  def self.with_access_token(token)
    return if token.blank?

    find_by(access_token_digest: digest(token), access_expires_at: Time.current..)
  end

  # Trades a code for tokens, or returns nil. A code works once: a second try,
  # a stale code, the wrong return address or the wrong verifier all end the
  # grant, so a code that leaked is worth nothing after one guess.
  def self.redeem(code:, client:, redirect_uri:, verifier:)
    return if code.blank?

    transaction do
      grant = lock.find_by(code_digest: digest(code), oauth_client: client)
      next if grant.nil?
      next grant.issue_tokens if grant.redeemable?(redirect_uri: redirect_uri, verifier: verifier)

      grant.destroy!
      nil
    end
  end

  # Trades a refresh token for a new pair, or returns nil. The old refresh
  # token stops working: these apps keep no secret of their own, so a refresh
  # token that never changed would be a password that never expired.
  def self.refresh(token:, client:)
    return if token.blank?

    transaction { lock.find_by(refresh_token_digest: digest(token), oauth_client: client)&.issue_tokens }
  end

  # The code the app is sent back with. Only its digest stays here.
  def issue_code
    code = SecureRandom.urlsafe_base64(32)
    update!(code_digest: self.class.digest(code), code_expires_at: CODE_LIFETIME.from_now)
    code
  end

  # The token endpoint's answer, as OAuth words it.
  def issue_tokens
    access = SecureRandom.urlsafe_base64(32)
    refresh = SecureRandom.urlsafe_base64(32)
    update!(code_digest: nil, code_expires_at: nil,
            access_token_digest: self.class.digest(access), access_expires_at: ACCESS_LIFETIME.from_now,
            refresh_token_digest: self.class.digest(refresh))

    { access_token: access, token_type: "Bearer", expires_in: ACCESS_LIFETIME.to_i, refresh_token: refresh }
  end

  # An app that sends no return address is taken at the one it was approved for.
  def redeemable?(redirect_uri:, verifier:)
    code_expires_at.future? && (redirect_uri.blank? || redirect_uri.to_s == self.redirect_uri) && proves?(verifier)
  end

  private

  # PKCE: the app sent a hash of a secret when it asked, and sends the secret
  # now. Whoever holds only the code — lifted from a redirect — cannot do that.
  def proves?(verifier)
    challenge = Base64.urlsafe_encode64(OpenSSL::Digest::SHA256.digest(verifier.to_s), padding: false)
    ActiveSupport::SecurityUtils.secure_compare(challenge, code_challenge)
  end
end
