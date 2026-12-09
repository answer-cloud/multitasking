# frozen_string_literal: true

class CreateOauthGrants < ActiveRecord::Migration[8.1]
  def change
    create_table :oauth_grants do |t|
      t.references :user, null: false, foreign_key: true
      t.references :oauth_client, null: false, foreign_key: true
      t.string :redirect_uri, null: false
      t.string :code_challenge, null: false
      t.string :code_digest
      t.datetime :code_expires_at
      t.string :access_token_digest
      t.datetime :access_expires_at
      t.string :refresh_token_digest
      t.timestamps
    end

    # Each secret is looked up by its digest, and two grants must never share one.
    add_index :oauth_grants, :code_digest, unique: true, where: "code_digest IS NOT NULL"
    add_index :oauth_grants, :access_token_digest, unique: true, where: "access_token_digest IS NOT NULL"
    add_index :oauth_grants, :refresh_token_digest, unique: true, where: "refresh_token_digest IS NOT NULL"
  end
end
