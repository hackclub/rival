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

ActiveRecord::Schema[8.1].define(version: 2026_12_11_120000) do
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
    t.index ["reviewer_id"], name: "index_orders_on_reviewer_id"
    t.index ["shop_item_id"], name: "index_orders_on_shop_item_id"
    t.index ["status", "created_at"], name: "index_orders_on_status_and_created_at"
    t.index ["user_id", "created_at"], name: "index_orders_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_orders_on_user_id"
    t.check_constraint "price > 0", name: "orders_price_positive"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying, 'approved'::character varying, 'rejected'::character varying, 'cancelled'::character varying]::text[])", name: "orders_status_known"
  end

  create_table "pawn_transactions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "admin_id"
    t.integer "amount", null: false
    t.integer "balance_after", null: false
    t.string "reason", null: false
    t.datetime "created_at", null: false
    t.index ["admin_id"], name: "index_pawn_transactions_on_admin_id"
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
    t.index ["project_id"], name: "index_ships_on_project_id"
    t.index ["status"], name: "index_ships_on_status"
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
    t.index ["available", "category", "price"], name: "index_shop_items_on_available_and_category_and_price"
    t.check_constraint "price > 0", name: "shop_items_price_positive"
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
    t.index ["email"], name: "index_users_on_email"
    t.index ["granted_roles"], name: "index_users_on_granted_roles", using: :gin
    t.index ["hackatime_uid"], name: "index_users_on_hackatime_uid", unique: true
    t.index ["hca_id"], name: "index_users_on_hca_id", unique: true
    t.check_constraint "pawns >= 0", name: "users_pawns_not_negative"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "orders", "shop_items", on_delete: :nullify
  add_foreign_key "orders", "users"
  add_foreign_key "orders", "users", column: "reviewer_id", on_delete: :nullify
  add_foreign_key "pawn_transactions", "users"
  add_foreign_key "pawn_transactions", "users", column: "admin_id"
  add_foreign_key "projects", "users"
  add_foreign_key "ships", "projects", on_delete: :nullify
  add_foreign_key "ships", "users"
end
