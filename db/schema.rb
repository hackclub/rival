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

ActiveRecord::Schema[8.1].define(version: 2026_12_28_130200) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "daily_activities", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.date "day", null: false
    t.jsonb "hackatime_seconds", default: {}, null: false
    t.integer "seconds", default: 0, null: false
    t.decimal "multiplier", precision: 4, scale: 2, default: "1.0", null: false
    t.bigint "ship_id"
    t.datetime "fetched_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["day"], name: "index_daily_activities_on_day"
    t.index ["ship_id"], name: "index_daily_activities_on_ship_id"
    t.index ["user_id", "day"], name: "index_daily_activities_on_user_id_and_day", unique: true
    t.index ["user_id"], name: "index_daily_activities_on_user_id"
  end

  create_table "lock_ins", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "project_id"
    t.date "week_start", null: false
    t.date "locked_on", null: false
    t.integer "target_hours", null: false
    t.integer "bonus_pawns", null: false
    t.datetime "settled_at"
    t.integer "paid_pawns"
    t.integer "seconds"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "pays_on_approval", default: true, null: false
    t.index ["project_id"], name: "index_lock_ins_on_project_id"
    t.index ["settled_at"], name: "index_lock_ins_on_settled_at"
    t.index ["user_id", "week_start"], name: "index_lock_ins_on_user_id_and_week_start", unique: true
    t.index ["user_id"], name: "index_lock_ins_on_user_id"
  end

  create_table "orders", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "shop_item_id"
    t.bigint "reviewer_id"
    t.string "item_name", null: false
    t.integer "price", null: false
    t.string "status", default: "pending", null: false
    t.string "note"
    t.datetime "reviewed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "cost_cents"
    t.index ["reviewer_id"], name: "index_orders_on_reviewer_id"
    t.index ["shop_item_id"], name: "index_orders_on_shop_item_id"
    t.index ["status", "created_at"], name: "index_orders_on_status_and_created_at"
    t.index ["user_id", "created_at"], name: "index_orders_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_orders_on_user_id"
    t.check_constraint "price > 0", name: "orders_price_positive"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying::text, 'approved'::character varying::text, 'rejected'::character varying::text, 'cancelled'::character varying::text])", name: "orders_status_known"
  end

  create_table "pawn_transactions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "admin_id"
    t.integer "amount", null: false
    t.integer "balance_after", null: false
    t.string "reason", null: false
    t.datetime "created_at", null: false
    t.bigint "ship_id"
    t.index ["admin_id"], name: "index_pawn_transactions_on_admin_id"
    t.index ["ship_id"], name: "index_pawn_transactions_on_ship_id", unique: true
    t.index ["user_id", "created_at"], name: "index_pawn_transactions_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_pawn_transactions_on_user_id"
    t.check_constraint "amount <> 0", name: "pawn_transactions_amount_not_zero"
  end

  create_table "projects", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "name", null: false
    t.text "description", null: false
    t.string "demo_url"
    t.string "repo_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "hackatime_projects", default: [], null: false, array: true
    t.index ["user_id", "created_at"], name: "index_projects_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_projects_on_user_id"
  end

  create_table "ship_flags", force: :cascade do |t|
    t.bigint "ship_id", null: false
    t.string "kind", null: false
    t.string "severity", null: false
    t.string "title", null: false
    t.bigint "dismissed_by_id"
    t.datetime "dismissed_at"
    t.text "dismiss_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["dismissed_by_id"], name: "index_ship_flags_on_dismissed_by_id"
    t.index ["ship_id", "kind"], name: "index_ship_flags_on_ship_id_and_kind", unique: true
  end

  create_table "ship_reviews", force: :cascade do |t|
    t.bigint "ship_id", null: false
    t.bigint "reviewer_id"
    t.string "action", null: false
    t.text "note"
    t.datetime "created_at", null: false
    t.index ["reviewer_id"], name: "index_ship_reviews_on_reviewer_id"
    t.index ["ship_id"], name: "index_ship_reviews_on_ship_id"
  end

  create_table "ships", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "project_id"
    t.string "name", null: false
    t.text "description", null: false
    t.string "repo_url", null: false
    t.string "demo_url", null: false
    t.string "hackatime_projects", default: [], null: false, array: true
    t.integer "hackatime_seconds", default: 0, null: false
    t.string "status", default: "pending", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "streak_bonus_pawns", default: 0, null: false
    t.text "review_note"
    t.datetime "reviewed_at"
    t.string "telescreen_project_id"
    t.datetime "fraud_sent_at"
    t.string "fraud_result"
    t.integer "fraud_deduction_seconds"
    t.text "fraud_note"
    t.datetime "fraud_decided_at"
    t.datetime "fraud_checked_at"
    t.integer "approved_seconds"
    t.text "approved_time_note"
    t.string "airtable_record_id"
    t.datetime "airtable_synced_at"
    t.datetime "airtable_submitted_at"
    t.integer "hour_pawns"
    t.index ["project_id"], name: "index_ships_on_project_id"
    t.index ["status"], name: "index_ships_on_status"
    t.index ["telescreen_project_id"], name: "index_ships_on_telescreen_project_id", unique: true
    t.index ["user_id"], name: "index_ships_on_user_id"
  end

  create_table "shop_items", force: :cascade do |t|
    t.string "name", null: false
    t.text "description", null: false
    t.integer "price", null: false
    t.string "category", null: false
    t.boolean "available", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "cost_cents"
    t.index ["available", "category", "price"], name: "index_shop_items_on_available_and_category_and_price"
    t.check_constraint "price > 0", name: "shop_items_price_positive"
  end

  create_table "shoutouts", force: :cascade do |t|
    t.string "kind", null: false
    t.string "key", null: false
    t.bigint "user_id"
    t.jsonb "payload", default: {}, null: false
    t.string "state", default: "queued", null: false
    t.datetime "post_after", null: false
    t.datetime "posted_at"
    t.integer "variant"
    t.string "slack_ts"
    t.string "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["kind", "key"], name: "index_shoutouts_on_kind_and_key", unique: true
    t.index ["posted_at"], name: "index_shoutouts_on_posted_at"
    t.index ["state", "post_after"], name: "index_shoutouts_on_state_and_post_after"
    t.index ["user_id"], name: "index_shoutouts_on_user_id"
  end

  create_table "solid_queue_batch_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "batch_id", null: false
    t.datetime "created_at", null: false
    t.index ["batch_id"], name: "index_solid_queue_batch_executions_on_batch_id"
    t.index ["job_id"], name: "index_solid_queue_batch_executions_on_job_id", unique: true
  end

  create_table "solid_queue_batches", force: :cascade do |t|
    t.string "active_job_batch_id"
    t.string "description"
    t.text "on_finish"
    t.text "on_success"
    t.text "on_failure"
    t.text "metadata"
    t.integer "total_jobs", default: 0, null: false
    t.integer "completed_jobs", default: 0, null: false
    t.integer "failed_jobs", default: 0, null: false
    t.datetime "enqueued_at"
    t.datetime "finished_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_batch_id"], name: "index_solid_queue_batches_on_active_job_batch_id", unique: true
    t.index ["finished_at"], name: "index_solid_queue_batches_on_finished_at"
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "batch_id"
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["batch_id"], name: "index_solid_queue_jobs_on_batch_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "standings_awards", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.date "week_start", null: false
    t.integer "place", null: false
    t.integer "pawns", null: false
    t.integer "seconds", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_standings_awards_on_user_id"
    t.index ["week_start", "place"], name: "index_standings_awards_on_week_start_and_place", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "hca_id", null: false
    t.string "email"
    t.boolean "email_verified", default: false, null: false
    t.string "first_name"
    t.string "last_name"
    t.string "nickname"
    t.string "slack_id"
    t.string "verification_status"
    t.boolean "ysws_eligible", default: false, null: false
    t.string "granted_roles", default: [], null: false, array: true
    t.datetime "last_signed_in_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "hackatime_uid"
    t.text "hackatime_access_token"
    t.string "hackatime_trust_level"
    t.datetime "hackatime_linked_at"
    t.datetime "onboarding_finished_at"
    t.integer "pawns", default: 0, null: false
    t.string "time_zone"
    t.integer "streak_days", default: 0, null: false
    t.integer "longest_streak_days", default: 0, null: false
    t.datetime "activity_synced_at"
    t.bigint "goal_shop_item_id"
    t.datetime "goal_set_at"
    t.text "address"
    t.datetime "slack_channel_joined_at"
    t.string "slack_display_name"
    t.boolean "slack_muted", default: false, null: false
    t.text "phone_number"
    t.text "birthdate"
    t.datetime "hackatime_trust_checked_at"
    t.integer "pawn_seconds_carry", default: 0, null: false
    t.datetime "banned_at"
    t.string "ban_reason"
    t.bigint "banned_by_id"
    t.index ["banned_by_id"], name: "index_users_on_banned_by_id"
    t.index ["email"], name: "index_users_on_email"
    t.index ["goal_shop_item_id"], name: "index_users_on_goal_shop_item_id"
    t.index ["granted_roles"], name: "index_users_on_granted_roles", using: :gin
    t.index ["hackatime_uid"], name: "index_users_on_hackatime_uid", unique: true
    t.index ["hca_id"], name: "index_users_on_hca_id", unique: true
    t.check_constraint "pawns >= 0", name: "users_pawns_not_negative"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "daily_activities", "ships", on_delete: :nullify
  add_foreign_key "daily_activities", "users"
  add_foreign_key "lock_ins", "projects", on_delete: :nullify
  add_foreign_key "lock_ins", "users"
  add_foreign_key "orders", "shop_items", on_delete: :nullify
  add_foreign_key "orders", "users"
  add_foreign_key "orders", "users", column: "reviewer_id", on_delete: :nullify
  add_foreign_key "pawn_transactions", "ships", on_delete: :nullify
  add_foreign_key "pawn_transactions", "users"
  add_foreign_key "pawn_transactions", "users", column: "admin_id"
  add_foreign_key "projects", "users"
  add_foreign_key "ship_flags", "ships", on_delete: :cascade
  add_foreign_key "ship_flags", "users", column: "dismissed_by_id", on_delete: :nullify
  add_foreign_key "ship_reviews", "ships", on_delete: :cascade
  add_foreign_key "ship_reviews", "users", column: "reviewer_id", on_delete: :nullify
  add_foreign_key "ships", "projects", on_delete: :nullify
  add_foreign_key "ships", "users"
  add_foreign_key "shoutouts", "users"
  add_foreign_key "solid_queue_batch_executions", "solid_queue_batches", column: "batch_id", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "standings_awards", "users"
  add_foreign_key "users", "shop_items", column: "goal_shop_item_id", on_delete: :nullify
  add_foreign_key "users", "users", column: "banned_by_id", on_delete: :nullify
end
