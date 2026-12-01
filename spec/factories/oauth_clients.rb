# frozen_string_literal: true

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
FactoryBot.define do
  factory :oauth_client do
    name { "Claude" }
    redirect_uris { [ "https://claude.example/callback" ] }
  end
end
