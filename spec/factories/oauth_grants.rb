# frozen_string_literal: true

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
FactoryBot.define do
  factory :oauth_grant do
    user
    oauth_client
    redirect_uri { oauth_client.redirect_uris.first }
    code_challenge { OauthHelpers::CHALLENGE }
  end
end
