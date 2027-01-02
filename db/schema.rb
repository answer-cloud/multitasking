# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2027_01_01_100000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "agent_limits", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "membership_id", null: false
    t.string "agent", null: false
    t.integer "window_minutes", null: false
    t.decimal "used_percent", precision: 5, scale: 2, null: false
    t.datetime "resets_at"
    t.string "plan"
    t.datetime "reported_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "reminded_at"
    t.index ["membership_id", "agent", "window_minutes"], name: "idx_on_membership_id_agent_window_minutes_7febbf3f0b", unique: true
    t.index ["team_id"], name: "index_agent_limits_on_team_id"
  end

  create_table "agent_usages", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "membership_id", null: false
    t.string "agent", null: false
    t.string "external_id", null: false
    t.date "day", null: false
    t.bigint "input_tokens", default: 0, null: false
    t.bigint "cached_tokens", default: 0, null: false
    t.bigint "output_tokens", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["membership_id", "agent", "external_id", "day"], name: "idx_on_membership_id_agent_external_id_day_294baf2f80", unique: true
    t.index ["team_id", "day"], name: "index_agent_usages_on_team_id_and_day"
    t.index ["team_id"], name: "index_agent_usages_on_team_id"
  end

  create_table "daily_summaries", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.date "day", null: false
    t.text "body", null: false
    t.integer "task_count", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "input_tokens"
    t.integer "output_tokens"
    t.string "claude_model"
    t.index ["team_id", "day"], name: "index_daily_summaries_on_team_id_and_day", unique: true
    t.index ["team_id"], name: "index_daily_summaries_on_team_id"
  end

  create_table "impersonation_events", force: :cascade do |t|
    t.bigint "admin_id", null: false
    t.datetime "created_at", null: false
    t.datetime "ended_at"
    t.string "ip_address"
    t.string "reason"
    t.datetime "started_at", null: false
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.bigint "user_id", null: false
    t.index ["admin_id", "started_at"], name: "index_impersonation_events_on_admin_id_and_started_at"
    t.index ["admin_id"], name: "index_impersonation_events_on_admin_id"
    t.index ["ended_at"], name: "index_impersonation_events_on_ended_at"
    t.index ["user_id"], name: "index_impersonation_events_on_user_id"
  end

  create_table "memberships", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "role", default: 0, null: false
    t.bigint "team_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.bigint "hidden_project_ids", default: [], null: false, array: true
    t.string "inbox_token", null: false
    t.index ["inbox_token"], name: "index_memberships_on_inbox_token", unique: true
    t.index ["team_id", "role"], name: "index_memberships_on_team_id_and_role"
    t.index ["team_id"], name: "index_memberships_on_team_id"
    t.index ["user_id", "team_id"], name: "index_memberships_on_user_id_and_team_id", unique: true
    t.index ["user_id"], name: "index_memberships_on_user_id"
  end

  create_table "oauth_clients", force: :cascade do |t|
    t.string "client_id", null: false
    t.string "name", null: false
    t.string "redirect_uris", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id"], name: "index_oauth_clients_on_client_id", unique: true
  end

  create_table "oauth_grants", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "oauth_client_id", null: false
    t.string "redirect_uri", null: false
    t.string "code_challenge", null: false
    t.string "code_digest"
    t.datetime "code_expires_at"
    t.string "access_token_digest"
    t.datetime "access_expires_at"
    t.string "refresh_token_digest"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["access_token_digest"], name: "index_oauth_grants_on_access_token_digest", unique: true, where: "(access_token_digest IS NOT NULL)"
    t.index ["code_digest"], name: "index_oauth_grants_on_code_digest", unique: true, where: "(code_digest IS NOT NULL)"
    t.index ["oauth_client_id"], name: "index_oauth_grants_on_oauth_client_id"
    t.index ["refresh_token_digest"], name: "index_oauth_grants_on_refresh_token_digest", unique: true, where: "(refresh_token_digest IS NOT NULL)"
    t.index ["user_id"], name: "index_oauth_grants_on_user_id"
  end

  create_table "projects", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "created_by_id"
    t.string "name", null: false
    t.string "directory"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "color"
    t.string "aliases", default: [], null: false, array: true
    t.boolean "admin_only", default: false, null: false
    t.index ["created_by_id"], name: "index_projects_on_created_by_id"
    t.index ["team_id", "directory"], name: "index_projects_on_team_id_and_directory", unique: true, where: "(directory IS NOT NULL)"
    t.index ["team_id", "name"], name: "index_projects_on_team_id_and_name"
    t.index ["team_id"], name: "index_projects_on_team_id"
  end

  create_table "push_devices", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token", null: false
    t.string "environment", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token"], name: "index_push_devices_on_token", unique: true
    t.index ["user_id"], name: "index_push_devices_on_user_id"
  end

  create_table "slack_connections", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "user_id", null: false
    t.string "slack_team_id", null: false
    t.string "slack_team_name"
    t.string "slack_user_id", null: false
    t.text "access_token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slack_team_id", "slack_user_id"], name: "index_slack_connections_on_slack_team_id_and_slack_user_id", unique: true
    t.index ["team_id", "user_id"], name: "index_slack_connections_on_team_id_and_user_id", unique: true
    t.index ["team_id"], name: "index_slack_connections_on_team_id"
    t.index ["user_id"], name: "index_slack_connections_on_user_id"
  end

  create_table "stripe_events", force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.datetime "created_at", null: false
    t.text "error_message"
    t.string "event_type", null: false
    t.datetime "failed_at"
    t.jsonb "payload", default: {}, null: false
    t.datetime "processed_at"
    t.string "stripe_event_id", null: false
    t.datetime "updated_at", null: false
    t.index ["event_type"], name: "index_stripe_events_on_event_type"
    t.index ["processed_at"], name: "index_stripe_events_on_processed_at"
    t.index ["stripe_event_id"], name: "index_stripe_events_on_stripe_event_id", unique: true
  end

  create_table "subscriptions", force: :cascade do |t|
    t.boolean "cancel_at_period_end", default: false, null: false
    t.datetime "canceled_at"
    t.datetime "created_at", null: false
    t.datetime "current_period_end"
    t.string "plan_key"
    t.integer "quantity", default: 1, null: false
    t.string "status", default: "incomplete", null: false
    t.string "stripe_price_id"
    t.string "stripe_subscription_id", null: false
    t.string "stripe_subscription_item_id"
    t.bigint "team_id", null: false
    t.datetime "trial_ends_at"
    t.datetime "updated_at", null: false
    t.index ["status"], name: "index_subscriptions_on_status"
    t.index ["stripe_subscription_id"], name: "index_subscriptions_on_stripe_subscription_id", unique: true
    t.index ["team_id"], name: "index_subscriptions_on_team_id", unique: true
  end

  create_table "task_pings", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "task_id", null: false
    t.datetime "created_at", null: false
    t.index ["task_id", "created_at"], name: "index_task_pings_on_task_id_and_created_at"
    t.index ["team_id"], name: "index_task_pings_on_team_id"
  end

  create_table "tasks", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "created_by_id"
    t.string "title", null: false
    t.text "notes"
    t.string "source", default: "typed", null: false
    t.string "url"
    t.string "external_id"
    t.datetime "last_activity_at", null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "project_id"
    t.integer "position", default: 0, null: false
    t.boolean "priority", default: false, null: false
    t.string "handed_to"
    t.datetime "handed_at"
    t.bigint "assignee_id"
    t.bigint "invitation_id"
    t.boolean "low_priority", default: false, null: false
    t.index ["created_by_id"], name: "index_tasks_on_created_by_id"
    t.index ["invitation_id"], name: "index_tasks_on_invitation_id"
    t.index ["project_id"], name: "index_tasks_on_project_id"
    t.index ["team_id", "assignee_id", "completed_at"], name: "index_tasks_on_team_id_and_assignee_id_and_completed_at"
    t.index ["team_id", "completed_at"], name: "index_tasks_on_team_id_and_completed_at"
    t.index ["team_id", "source", "external_id"], name: "index_tasks_on_team_id_and_source_and_external_id", unique: true, where: "(external_id IS NOT NULL)"
    t.index ["team_id"], name: "index_tasks_on_team_id"
  end

  create_table "team_invitations", force: :cascade do |t|
    t.datetime "accepted_at"
    t.bigint "accepted_by_id"
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.datetime "expires_at", null: false
    t.bigint "invited_by_id", null: false
    t.integer "role", default: 0, null: false
    t.bigint "team_id", null: false
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.index ["accepted_by_id"], name: "index_team_invitations_on_accepted_by_id"
    t.index ["invited_by_id"], name: "index_team_invitations_on_invited_by_id"
    t.index ["team_id", "email"], name: "index_team_invitations_pending_on_team_and_email", unique: true, where: "(accepted_at IS NULL)"
    t.index ["team_id"], name: "index_team_invitations_on_team_id"
    t.index ["token"], name: "index_team_invitations_on_token", unique: true
  end

  create_table "teams", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.string "stripe_customer_id"
    t.datetime "updated_at", null: false
    t.string "time_zone", default: "UTC", null: false
    t.index ["slug"], name: "index_teams_on_slug", unique: true
    t.index ["stripe_customer_id"], name: "index_teams_on_stripe_customer_id", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.boolean "admin", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "current_sign_in_at"
    t.string "current_sign_in_ip"
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "first_name"
    t.string "google_uid"
    t.string "last_name"
    t.datetime "last_sign_in_at"
    t.string "last_sign_in_ip"
    t.bigint "last_team_id"
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.integer "sign_in_count", default: 0, null: false
    t.datetime "updated_at", null: false
    t.string "time_zone"
    t.index ["admin"], name: "index_users_on_admin", where: "admin"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["google_uid"], name: "index_users_on_google_uid", unique: true, where: "(google_uid IS NOT NULL)"
    t.index ["last_team_id"], name: "index_users_on_last_team_id"
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "agent_limits", "memberships"
  add_foreign_key "agent_limits", "teams"
  add_foreign_key "agent_usages", "memberships"
  add_foreign_key "agent_usages", "teams"
  add_foreign_key "daily_summaries", "teams"
  add_foreign_key "impersonation_events", "users"
  add_foreign_key "impersonation_events", "users", column: "admin_id"
  add_foreign_key "memberships", "teams"
  add_foreign_key "memberships", "users"
  add_foreign_key "oauth_grants", "oauth_clients"
  add_foreign_key "oauth_grants", "users"
  add_foreign_key "projects", "teams"
  add_foreign_key "projects", "users", column: "created_by_id"
  add_foreign_key "push_devices", "users"
  add_foreign_key "slack_connections", "teams"
  add_foreign_key "slack_connections", "users"
  add_foreign_key "subscriptions", "teams"
  add_foreign_key "task_pings", "tasks", on_delete: :cascade
  add_foreign_key "task_pings", "teams"
  add_foreign_key "tasks", "projects", on_delete: :nullify
  add_foreign_key "tasks", "team_invitations", column: "invitation_id", on_delete: :nullify
  add_foreign_key "tasks", "teams"
  add_foreign_key "tasks", "users", column: "assignee_id", on_delete: :nullify
  add_foreign_key "tasks", "users", column: "created_by_id"
  add_foreign_key "team_invitations", "teams"
  add_foreign_key "team_invitations", "users", column: "accepted_by_id"
  add_foreign_key "team_invitations", "users", column: "invited_by_id"
  add_foreign_key "users", "teams", column: "last_team_id", on_delete: :nullify
end
