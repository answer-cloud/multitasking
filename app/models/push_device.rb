# frozen_string_literal: true

# A phone the iOS app is signed in on, and so somewhere a notification can go.
#
# It belongs to the person and not to a team, as an OauthGrant does: a phone is
# one person's whichever team a task is for. Push::TaskArrivalJob checks the
# person is still on the task's team before it sends.
#
# The app does not post its token. The token reaches the app's own code, while
# the session lives in the web view's cookies and a form's CSRF token in a page.
# So the app leaves the token in a cookie and RegistersPushDevice claims it on
# the next request. The cookie is the app's word and nothing more: all a false
# one can do is point somebody's own notifications at another phone.
#
# One row a token. A phone handed to a colleague, or signed in as somebody
# else, moves with its token and the earlier person stops hearing from it.
# == Schema Information
#
# Table name: push_devices
#
#  id          :bigint           not null, primary key
#  environment :string           not null
#  token       :string           not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  user_id     :bigint           not null
#
# Indexes
#
#  index_push_devices_on_token    (token) UNIQUE
#  index_push_devices_on_user_id  (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (user_id => users.id)
#
class PushDevice < ApplicationRecord
  # Apple runs two push services, and a token from one means nothing to the
  # other. A build run from Xcode gets a sandbox token; one from TestFlight or
  # the App Store gets a production token. The app says which it has.
  ENVIRONMENTS = %w[sandbox production].freeze

  # The cookie the app sets: the environment, a colon, the token in hex.
  COOKIE = :push_device
  CLAIM = /\A(#{ENVIRONMENTS.join("|")}):(\h{64,200})\z/

  belongs_to :user

  validates :token, presence: true, uniqueness: true
  validates :environment, inclusion: { in: ENVIRONMENTS }

  # Makes the phone in the cookie this person's. Nil for a cookie that is not
  # one of ours, which is anything a browser or a stranger might send.
  def self.claim(cookie, user:)
    environment, token = cookie.to_s.match(CLAIM)&.captures
    return if token.nil?

    device = find_or_initialize_by(token: token.downcase)
    device.update!(user: user, environment: environment)
    device
  rescue ActiveRecord::RecordNotUnique
    # Two requests from one phone, both first. The other one made the row.
    find_by(token: token.downcase)
  end

  # Signing out on a phone ends its notifications. Only this person's row: a
  # cookie naming somebody else's phone takes nothing from them.
  def self.release(cookie, user:)
    _environment, token = cookie.to_s.match(CLAIM)&.captures
    where(user: user, token: token.downcase).delete_all if token
  end
end
