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

ActiveRecord::Schema[8.1].define(version: 2027_01_02_170000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "unaccent"

  create_table "academy_email_deliveries", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.boolean "manual", default: false, null: false
    t.bigint "participant_id", null: false
    t.bigint "schedule_entry_id"
    t.datetime "sent_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "payment_installment_id"
    t.index ["participant_id", "kind", "schedule_entry_id"], name: "index_academy_email_deliveries_dedupe"
    t.index ["participant_id"], name: "index_academy_email_deliveries_on_participant_id"
    t.index ["payment_installment_id"], name: "index_academy_email_deliveries_on_payment_installment_id"
    t.index ["schedule_entry_id"], name: "index_academy_email_deliveries_on_schedule_entry_id"
  end

  create_table "action_mailbox_inbound_emails", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "message_checksum", null: false
    t.string "message_id", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["message_id", "message_checksum"], name: "index_action_mailbox_inbound_emails_uniqueness", unique: true
  end

  create_table "action_text_rich_texts", force: :cascade do |t|
    t.text "body"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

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

  create_table "administrative_deadlines", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "structure_id", null: false
    t.string "key", null: false
    t.integer "year", default: 0, null: false
    t.string "period", default: "", null: false
    t.string "status", default: "done", null: false
    t.date "done_on"
    t.bigint "done_by_id"
    t.string "title", default: "", null: false
    t.date "due_on"
    t.text "notes", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["done_by_id"], name: "index_administrative_deadlines_on_done_by_id"
    t.index ["hub_id"], name: "index_administrative_deadlines_on_hub_id"
    t.index ["structure_id", "key", "year", "period"], name: "index_administrative_deadlines_unique_state", unique: true, where: "((key)::text <> 'custom'::text)"
    t.index ["structure_id", "year"], name: "index_administrative_deadlines_on_structure_id_and_year"
    t.index ["structure_id"], name: "index_administrative_deadlines_on_structure_id"
    t.check_constraint "status::text = ANY (ARRAY['todo'::character varying::text, 'done'::character varying::text, 'not_applicable'::character varying::text])", name: "administrative_deadlines_status_check"
  end

  create_table "agenda_items", force: :cascade do |t|
    t.datetime "addressed_at"
    t.datetime "covered_at"
    t.bigint "covered_by_id"
    t.datetime "created_at", null: false
    t.integer "duration_minutes"
    t.string "kind", default: "point", null: false
    t.bigint "owner_id"
    t.integer "position", default: 0, null: false
    t.bigint "schedule_entry_id", null: false
    t.string "title"
    t.datetime "updated_at", null: false
    t.index ["covered_at"], name: "index_agenda_items_on_covered_at", where: "(covered_at IS NOT NULL)"
    t.index ["covered_by_id"], name: "index_agenda_items_on_covered_by_id"
    t.index ["owner_id"], name: "index_agenda_items_on_owner_id"
    t.index ["schedule_entry_id", "position"], name: "index_agenda_items_on_schedule_entry_id_and_position"
  end

  create_table "agenda_notes", force: :cascade do |t|
    t.bigint "agenda_item_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "updated_by_id"
    t.index ["agenda_item_id"], name: "index_agenda_notes_on_agenda_item_id", unique: true
    t.index ["updated_by_id"], name: "index_agenda_notes_on_updated_by_id"
  end

  create_table "agenda_proposal_supports", force: :cascade do |t|
    t.bigint "agenda_proposal_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["agenda_proposal_id", "user_id"], name: "index_agenda_proposal_supports_on_proposal_and_user", unique: true
    t.index ["user_id"], name: "index_agenda_proposal_supports_on_user_id"
  end

  create_table "agenda_proposals", force: :cascade do |t|
    t.bigint "author_id", null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.datetime "postponed_at"
    t.bigint "postponed_from_id"
    t.bigint "schedule_entry_id", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.datetime "refused_at"
    t.bigint "refused_by_id"
    t.text "refusal_note"
    t.index ["author_id"], name: "index_agenda_proposals_on_author_id"
    t.index ["postponed_from_id"], name: "index_agenda_proposals_on_postponed_from_id"
    t.index ["refused_by_id"], name: "index_agenda_proposals_on_refused_by_id"
    t.index ["schedule_entry_id", "created_at"], name: "index_agenda_proposals_on_schedule_entry_id_and_created_at"
  end

  create_table "agenda_slide_decks", force: :cascade do |t|
    t.bigint "agenda_item_id", null: false
    t.bigint "uploaded_by_id", null: false
    t.bigint "moved_by_id"
    t.bigint "projector_id"
    t.integer "page_count", default: 0, null: false
    t.integer "current_index", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["agenda_item_id"], name: "index_agenda_slide_decks_on_agenda_item_id", unique: true
    t.index ["moved_by_id"], name: "index_agenda_slide_decks_on_moved_by_id"
    t.index ["projector_id"], name: "index_agenda_slide_decks_on_projector_id"
    t.index ["uploaded_by_id"], name: "index_agenda_slide_decks_on_uploaded_by_id"
  end

  create_table "annotations", force: :cascade do |t|
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.boolean "resolved", default: false, null: false
    t.datetime "updated_at", null: false
    t.decimal "x", precision: 6, scale: 5, null: false
    t.decimal "y", precision: 6, scale: 5, null: false
  end

  create_table "answers", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "api_tokens", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at"
    t.bigint "hub_id"
    t.datetime "last_used_at"
    t.string "name", null: false
    t.datetime "revoked_at"
    t.string "scopes", default: [], null: false, array: true
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["hub_id"], name: "index_api_tokens_on_hub_id"
    t.index ["token_digest"], name: "index_api_tokens_on_token_digest", unique: true
    t.index ["user_id"], name: "index_api_tokens_on_user_id"
  end

  create_table "attendances", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "participant_id", null: false
    t.boolean "present", default: true, null: false
    t.bigint "schedule_entry_id", null: false
    t.datetime "updated_at", null: false
    t.index ["participant_id"], name: "index_attendances_on_participant_id"
    t.index ["schedule_entry_id", "participant_id"], name: "index_attendances_on_schedule_entry_id_and_participant_id", unique: true
    t.index ["schedule_entry_id"], name: "index_attendances_on_schedule_entry_id"
  end

  create_table "backup_orphans", force: :cascade do |t|
    t.string "key", null: false
    t.datetime "first_seen_at", null: false
    t.index ["key"], name: "index_backup_orphans_on_key", unique: true
  end

  create_table "billit_invoices", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.string "billit_order_id", null: false
    t.string "order_number"
    t.string "kind", default: "invoice", null: false
    t.string "title"
    t.string "counterparty"
    t.date "order_date"
    t.boolean "paid", default: false, null: false
    t.date "paid_date"
    t.bigint "amount_excl_vat_cents", default: 0, null: false
    t.bigint "vat_cents", default: 0, null: false
    t.bigint "total_incl_vat_cents", default: 0, null: false
    t.string "vat_rate"
    t.string "status", default: "pending", null: false
    t.bigint "revenue_id"
    t.bigint "processed_by_id"
    t.datetime "processed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "direction", default: "income", null: false
    t.bigint "expense_id"
    t.jsonb "vat_groups", default: [], null: false
    t.string "counterparty_vat"
    t.string "counterparty_email"
    t.string "counterparty_country"
    t.string "payment_reference"
    t.boolean "peppol", default: false, null: false
    t.index ["expense_id"], name: "index_billit_invoices_on_expense_id"
    t.index ["hub_id", "billit_order_id"], name: "index_billit_invoices_on_hub_id_and_billit_order_id", unique: true
    t.index ["hub_id", "direction", "status"], name: "index_billit_invoices_on_hub_id_and_direction_and_status"
    t.index ["hub_id", "status"], name: "index_billit_invoices_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_billit_invoices_on_hub_id"
    t.index ["processed_by_id"], name: "index_billit_invoices_on_processed_by_id"
    t.index ["revenue_id"], name: "index_billit_invoices_on_revenue_id"
  end

  create_table "board_mandates", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "structure_id", null: false
    t.bigint "member_id"
    t.string "full_name", null: false
    t.string "role", default: "administrateur", null: false
    t.date "starts_on", null: false
    t.date "ends_on"
    t.bigint "appointed_by_assembly_id"
    t.date "published_on"
    t.date "ended_on"
    t.text "notes", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["appointed_by_assembly_id"], name: "index_board_mandates_on_appointed_by_assembly_id"
    t.index ["hub_id"], name: "index_board_mandates_on_hub_id"
    t.index ["member_id"], name: "index_board_mandates_on_member_id"
    t.index ["structure_id"], name: "index_board_mandates_on_structure_id"
    t.check_constraint "ended_on IS NULL OR ended_on >= starts_on", name: "board_mandates_ended_after_start"
    t.check_constraint "ends_on IS NULL OR ends_on >= starts_on", name: "board_mandates_ends_after_start"
    t.check_constraint "role::text = ANY (ARRAY['president'::character varying::text, 'vice_president'::character varying::text, 'tresorier'::character varying::text, 'secretaire'::character varying::text, 'administrateur'::character varying::text, 'delegue_gestion_journaliere'::character varying::text])", name: "board_mandates_role_known"
  end

  create_table "bookmarks", force: :cascade do |t|
    t.bigint "bookmarkable_id", null: false
    t.string "bookmarkable_type", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["bookmarkable_type", "bookmarkable_id", "user_id"], name: "idx_bookmarks_unique", unique: true
    t.index ["bookmarkable_type", "bookmarkable_id"], name: "index_bookmarks_on_bookmarkable"
    t.index ["user_id"], name: "index_bookmarks_on_user_id"
  end

  create_table "boosts", force: :cascade do |t|
    t.bigint "boostable_id", null: false
    t.string "boostable_type", null: false
    t.bigint "booster_id", null: false
    t.string "content", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["boostable_type", "boostable_id"], name: "index_boosts_on_boostable"
    t.index ["boostable_type", "boostable_id"], name: "index_boosts_on_boostable_type_and_boostable_id"
    t.index ["booster_id"], name: "index_boosts_on_booster_id"
  end

  create_table "budget_lines", force: :cascade do |t|
    t.bigint "budget_id", null: false
    t.string "kind", null: false
    t.bigint "pole_id"
    t.string "category"
    t.bigint "amount_cents", default: 0, null: false
    t.integer "position", default: 0, null: false
    t.text "notes", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["budget_id"], name: "index_budget_lines_on_budget_id"
    t.index ["pole_id"], name: "index_budget_lines_on_pole_id"
    t.check_constraint "amount_cents >= 0", name: "budget_lines_amount_check"
    t.check_constraint "kind::text = ANY (ARRAY['revenue'::character varying::text, 'expense'::character varying::text])", name: "budget_lines_kind_check"
  end

  create_table "budgets", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "structure_id", null: false
    t.integer "year", null: false
    t.string "status", default: "draft", null: false
    t.bigint "approved_by_assembly_id"
    t.text "notes", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_assembly_id"], name: "index_budgets_on_approved_by_assembly_id"
    t.index ["hub_id"], name: "index_budgets_on_hub_id"
    t.index ["structure_id", "year"], name: "index_budgets_on_structure_id_and_year", unique: true
    t.index ["structure_id"], name: "index_budgets_on_structure_id"
    t.check_constraint "status::text = ANY (ARRAY['draft'::character varying::text, 'approved'::character varying::text])", name: "budgets_status_check"
  end

  create_table "campfire_lines", force: :cascade do |t|
    t.boolean "also_in_channel", default: true, null: false
    t.text "body"
    t.bigint "campfire_id", null: false
    t.bigint "chatbot_id"
    t.datetime "created_at", null: false
    t.bigint "creator_id"
    t.string "import_ref"
    t.datetime "last_thread_reply_at"
    t.bigint "link_preview_id"
    t.boolean "link_preview_masque", default: false, null: false
    t.bigint "reply_to_id"
    t.bigint "thread_parent_id"
    t.integer "thread_replies_count", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["campfire_id", "created_at"], name: "index_campfire_lines_on_campfire_id_and_created_at"
    t.index ["campfire_id"], name: "index_campfire_lines_on_campfire_id"
    t.index ["chatbot_id"], name: "index_campfire_lines_on_chatbot_id"
    t.index ["creator_id"], name: "index_campfire_lines_on_creator_id"
    t.index ["import_ref"], name: "index_campfire_lines_on_import_ref", unique: true, where: "(import_ref IS NOT NULL)"
    t.index ["link_preview_id"], name: "index_campfire_lines_on_link_preview_id"
    t.index ["reply_to_id"], name: "index_campfire_lines_on_reply_to_id"
    t.index ["thread_parent_id"], name: "index_campfire_lines_on_thread_parent_id"
  end

  create_table "campfire_reads", force: :cascade do |t|
    t.bigint "campfire_id", null: false
    t.datetime "created_at", null: false
    t.datetime "read_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["campfire_id"], name: "index_campfire_reads_on_campfire_id"
    t.index ["user_id", "campfire_id"], name: "index_campfire_reads_on_user_id_and_campfire_id", unique: true
  end

  create_table "campfires", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "last_activity_at"
    t.datetime "updated_at", null: false
  end

  create_table "canvas_features", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "geometry", default: {}, null: false
    t.string "kind", null: false
    t.string "name", default: "", null: false
    t.text "notes"
    t.datetime "updated_at", null: false
  end

  create_table "card_assignments", force: :cascade do |t|
    t.bigint "assigner_id"
    t.bigint "card_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["assigner_id"], name: "index_card_assignments_on_assigner_id"
    t.index ["card_id", "user_id"], name: "index_card_assignments_on_card_id_and_user_id", unique: true
    t.index ["card_id"], name: "index_card_assignments_on_card_id"
    t.index ["user_id"], name: "index_card_assignments_on_user_id"
  end

  create_table "card_columns", force: :cascade do |t|
    t.string "color"
    t.datetime "created_at", null: false
    t.string "kind", default: "normal", null: false
    t.boolean "on_hold_enabled", default: false, null: false
    t.datetime "updated_at", null: false
  end

  create_table "card_tables", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "cards", force: :cascade do |t|
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.date "due_on"
    t.boolean "on_hold", default: false, null: false
    t.datetime "updated_at", null: false
  end

  create_table "carnet_authors", force: :cascade do |t|
    t.bigint "carnet_id", null: false
    t.bigint "member_id", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["carnet_id", "member_id"], name: "index_carnet_authors_on_carnet_id_and_member_id", unique: true
    t.index ["carnet_id"], name: "index_carnet_authors_on_carnet_id"
    t.index ["member_id"], name: "index_carnet_authors_on_member_id"
  end

  create_table "carnet_reads", force: :cascade do |t|
    t.bigint "carnet_id", null: false
    t.bigint "member_id", null: false
    t.datetime "created_at", null: false
    t.index ["carnet_id", "member_id"], name: "index_carnet_reads_on_carnet_id_and_member_id"
    t.index ["carnet_id"], name: "index_carnet_reads_on_carnet_id"
    t.index ["member_id"], name: "index_carnet_reads_on_member_id"
  end

  create_table "carnet_request_votes", force: :cascade do |t|
    t.bigint "carnet_request_id", null: false
    t.bigint "member_id", null: false
    t.datetime "created_at", null: false
    t.index ["carnet_request_id", "member_id"], name: "index_carnet_request_votes_on_carnet_request_id_and_member_id", unique: true
    t.index ["carnet_request_id"], name: "index_carnet_request_votes_on_carnet_request_id"
    t.index ["member_id"], name: "index_carnet_request_votes_on_member_id"
  end

  create_table "carnet_requests", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "member_id"
    t.string "title", null: false
    t.string "status", default: "open", null: false
    t.bigint "carnet_id"
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["carnet_id"], name: "index_carnet_requests_on_carnet_id"
    t.index ["hub_id", "status"], name: "index_carnet_requests_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_carnet_requests_on_hub_id"
    t.index ["member_id"], name: "index_carnet_requests_on_member_id"
  end

  create_table "carnet_team_members", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "member_id", null: false
    t.string "role", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "role", "member_id"], name: "index_carnet_team_members_on_hub_id_and_role_and_member_id", unique: true
    t.index ["hub_id"], name: "index_carnet_team_members_on_hub_id"
    t.index ["member_id"], name: "index_carnet_team_members_on_member_id"
  end

  create_table "carnet_thanks", force: :cascade do |t|
    t.bigint "carnet_id", null: false
    t.bigint "member_id", null: false
    t.integer "amount_cents", null: false
    t.datetime "created_at", null: false
    t.index ["carnet_id", "member_id"], name: "index_carnet_thanks_on_carnet_id_and_member_id", unique: true
    t.index ["carnet_id"], name: "index_carnet_thanks_on_carnet_id"
    t.index ["member_id"], name: "index_carnet_thanks_on_member_id"
  end

  create_table "carnets", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.string "title", null: false
    t.datetime "published_at"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "proposed_by_id"
    t.datetime "declined_at"
    t.text "decline_note"
    t.string "stage"
    t.text "review_note"
    t.integer "manuscript_version", default: 0, null: false
    t.datetime "stage_changed_at"
    t.index ["created_by_id"], name: "index_carnets_on_created_by_id"
    t.index ["hub_id", "published_at"], name: "index_carnets_on_hub_id_and_published_at"
    t.index ["hub_id"], name: "index_carnets_on_hub_id"
    t.index ["proposed_by_id"], name: "index_carnets_on_proposed_by_id"
  end

  create_table "cash_accounts", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.string "iban", default: "", null: false
    t.string "kind", default: "cash", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.bigint "structure_id", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "structure_id"], name: "index_one_caisse_per_hub_structure", unique: true, where: "((kind)::text = 'cash'::text)"
    t.index ["hub_id"], name: "index_cash_accounts_on_hub_id"
    t.index ["structure_id"], name: "index_cash_accounts_on_structure_id"
  end

  create_table "channel_favorites", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "channel_type", null: false
    t.bigint "channel_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["channel_type", "channel_id"], name: "index_channel_favorites_on_channel"
    t.index ["user_id", "channel_type", "channel_id"], name: "idx_channel_favorites_unique", unique: true
  end

  create_table "channel_mutes", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "channel_type", null: false
    t.bigint "channel_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["channel_type", "channel_id"], name: "index_channel_mutes_on_channel"
    t.index ["user_id", "channel_type", "channel_id"], name: "idx_channel_mutes_unique", unique: true
    t.index ["user_id"], name: "index_channel_mutes_on_user_id"
  end

  create_table "chatbots", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.bigint "campfire_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.string "service", default: "api", null: false
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.index ["campfire_id"], name: "index_chatbots_on_campfire_id"
    t.index ["token"], name: "index_chatbots_on_token", unique: true
  end

  create_table "checkin_optouts", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "question_recording_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["question_recording_id", "user_id"], name: "index_checkin_optouts_unique", unique: true
    t.index ["question_recording_id"], name: "index_checkin_optouts_on_question_recording_id"
    t.index ["user_id"], name: "index_checkin_optouts_on_user_id"
  end

  create_table "cloud_links", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "service"
    t.datetime "updated_at", null: false
    t.string "url", null: false
  end

  create_table "coda_imports", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "cash_account_id", null: false
    t.bigint "imported_by_id"
    t.string "filename", default: "", null: false
    t.string "account_iban", default: "", null: false
    t.date "old_balance_on"
    t.bigint "old_balance_cents"
    t.date "new_balance_on"
    t.bigint "new_balance_cents"
    t.integer "created_count", default: 0, null: false
    t.integer "adopted_count", default: 0, null: false
    t.integer "skipped_count", default: 0, null: false
    t.integer "ignored_count", default: 0, null: false
    t.jsonb "adopted_transaction_ids", default: [], null: false
    t.datetime "undone_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cash_account_id"], name: "index_coda_imports_on_cash_account_id"
    t.index ["hub_id"], name: "index_coda_imports_on_hub_id"
    t.index ["imported_by_id"], name: "index_coda_imports_on_imported_by_id"
  end

  create_table "collab_docs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "last_seq", default: 0, null: false
    t.datetime "seeded_at"
    t.binary "state"
    t.bigint "state_seq", default: 0, null: false
    t.bigint "subject_id", null: false
    t.string "subject_type", null: false
    t.datetime "updated_at", null: false
    t.index ["subject_type", "subject_id"], name: "index_collab_docs_on_subject_type_and_subject_id", unique: true
  end

  create_table "collab_updates", force: :cascade do |t|
    t.string "client_id"
    t.bigint "collab_doc_id", null: false
    t.datetime "created_at", null: false
    t.binary "payload", null: false
    t.bigint "seq", null: false
    t.index ["collab_doc_id", "seq"], name: "index_collab_updates_on_collab_doc_id_and_seq", unique: true
    t.index ["collab_doc_id"], name: "index_collab_updates_on_collab_doc_id"
  end

  create_table "column_collapses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "recording_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["recording_id"], name: "index_column_collapses_on_recording_id"
    t.index ["user_id", "recording_id"], name: "index_column_collapses_on_user_id_and_recording_id", unique: true
    t.index ["user_id"], name: "index_column_collapses_on_user_id"
  end

  create_table "comments", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "from_email"
    t.string "kind", default: "internal", null: false
    t.datetime "updated_at", null: false
  end

  create_table "commune_positions", force: :cascade do |t|
    t.string "key", null: false
    t.string "name", null: false
    t.decimal "latitude", precision: 10, scale: 6
    t.decimal "longitude", precision: 10, scale: 6
    t.datetime "geocoded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_commune_positions_on_key", unique: true
  end

  create_table "concept_backgrounds", force: :cascade do |t|
    t.bigint "concept_id", null: false
    t.datetime "created_at", null: false
    t.jsonb "drone", default: {}, null: false
    t.string "name", default: "", null: false
    t.jsonb "pose", default: {}, null: false
    t.integer "position", default: 0, null: false
    t.decimal "rotation", precision: 5, scale: 1, default: "0.0", null: false
    t.jsonb "tiles", default: {}, null: false
    t.datetime "updated_at", null: false
    t.index ["concept_id", "position"], name: "index_concept_backgrounds_on_concept_id_and_position"
    t.index ["concept_id"], name: "index_concept_backgrounds_on_concept_id"
  end

  create_table "concepts", force: :cascade do |t|
    t.jsonb "album", default: {}, null: false
    t.decimal "background_rotation", precision: 5, scale: 1, default: "0.0", null: false
    t.jsonb "background_tiles", default: {}, null: false
    t.jsonb "calibration", default: {}, null: false
    t.datetime "created_at", null: false
    t.bigint "default_background_id"
    t.jsonb "geo", default: {}, null: false
    t.decimal "height_m", precision: 10, scale: 2
    t.datetime "updated_at", null: false
    t.decimal "width_m", precision: 10, scale: 2
    t.index ["default_background_id"], name: "index_concepts_on_default_background_id"
  end

  create_table "contact_emails", force: :cascade do |t|
    t.bigint "contact_id", null: false
    t.string "email", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id", "email"], name: "index_contact_emails_on_contact_id_and_email", unique: true
    t.index ["email"], name: "index_contact_emails_on_email"
  end

  create_table "contact_interactions", force: :cascade do |t|
    t.bigint "contact_id", null: false
    t.bigint "author_id"
    t.string "kind", default: "note", null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "contact_request_id"
    t.bigint "schedule_entry_id"
    t.index ["author_id"], name: "index_contact_interactions_on_author_id"
    t.index ["contact_id", "occurred_at"], name: "index_contact_interactions_on_contact_id_and_occurred_at"
    t.index ["contact_id", "schedule_entry_id"], name: "index_contact_interactions_on_contact_id_and_schedule_entry_id", unique: true, where: "(schedule_entry_id IS NOT NULL)"
    t.index ["contact_id"], name: "index_contact_interactions_on_contact_id"
    t.index ["contact_request_id"], name: "index_contact_interactions_on_contact_request_id"
  end

  create_table "contact_links", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "organisation_contact_id", null: false
    t.bigint "person_contact_id", null: false
    t.datetime "updated_at", null: false
    t.string "role"
    t.index ["organisation_contact_id"], name: "index_contact_links_on_organisation_contact_id"
    t.index ["person_contact_id", "organisation_contact_id"], name: "index_contact_links_on_pair", unique: true
    t.index ["person_contact_id"], name: "index_contact_links_on_person_contact_id"
  end

  create_table "contact_list_entries", force: :cascade do |t|
    t.bigint "contact_list_id", null: false
    t.bigint "contact_id", null: false
    t.string "skills", default: [], null: false, array: true
    t.string "note", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id"], name: "index_contact_list_entries_on_contact_id"
    t.index ["contact_list_id", "contact_id"], name: "index_contact_list_entries_on_contact_list_id_and_contact_id", unique: true
    t.index ["contact_list_id"], name: "index_contact_list_entries_on_contact_list_id"
  end

  create_table "contact_lists", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.string "name", null: false
    t.string "description", default: "", null: false
    t.string "color", default: "slate", null: false
    t.string "skills", default: [], null: false, array: true
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "name"], name: "index_contact_lists_on_hub_id_and_name", unique: true
    t.index ["hub_id"], name: "index_contact_lists_on_hub_id"
  end

  create_table "contact_nova_summaries", force: :cascade do |t|
    t.bigint "contact_id", null: false
    t.bigint "asker_id"
    t.string "status", default: "working", null: false
    t.text "body"
    t.datetime "read_until"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["asker_id"], name: "index_contact_nova_summaries_on_asker_id"
    t.index ["contact_id"], name: "index_contact_nova_summaries_on_contact_id", unique: true
  end

  create_table "contact_request_interests", force: :cascade do |t|
    t.bigint "contact_request_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_request_id", "user_id"], name: "index_contact_request_interests_unique", unique: true
    t.index ["contact_request_id"], name: "index_contact_request_interests_on_contact_request_id"
    t.index ["user_id"], name: "index_contact_request_interests_on_user_id"
  end

  create_table "contact_requests", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "pole_id"
    t.bigint "owner_id"
    t.bigint "creator_id"
    t.string "title", null: false
    t.string "origin", default: "other", null: false
    t.string "status", default: "new", null: false
    t.integer "amount_cents"
    t.datetime "offer_sent_at"
    t.datetime "news_at"
    t.date "follow_up_on"
    t.datetime "reminded_at"
    t.datetime "closed_at"
    t.string "loss_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "first_contact_at"
    t.index ["contact_id"], name: "index_contact_requests_on_contact_id"
    t.index ["creator_id"], name: "index_contact_requests_on_creator_id"
    t.index ["hub_id", "status"], name: "index_contact_requests_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_contact_requests_on_hub_id"
    t.index ["owner_id"], name: "index_contact_requests_on_owner_id"
    t.index ["pole_id"], name: "index_contact_requests_on_pole_id"
  end

  create_table "contact_suggestions", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "contact_id"
    t.bigint "organisation_id"
    t.bigint "decided_by_id"
    t.string "kind", null: false
    t.string "key", null: false
    t.jsonb "details", default: {}, null: false
    t.string "source", null: false
    t.string "evidence", default: "", null: false
    t.date "seen_on"
    t.string "status", default: "pending", null: false
    t.datetime "decided_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "mailbox_id"
    t.index ["contact_id"], name: "index_contact_suggestions_on_contact_id"
    t.index ["decided_by_id"], name: "index_contact_suggestions_on_decided_by_id"
    t.index ["hub_id", "key"], name: "index_contact_suggestions_on_hub_id_and_key", unique: true, where: "(mailbox_id IS NULL)"
    t.index ["hub_id", "status"], name: "index_contact_suggestions_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_contact_suggestions_on_hub_id"
    t.index ["mailbox_id", "key"], name: "index_contact_suggestions_on_mailbox_id_and_key", unique: true, where: "(mailbox_id IS NOT NULL)"
    t.index ["mailbox_id"], name: "index_contact_suggestions_on_mailbox_id"
    t.index ["organisation_id"], name: "index_contact_suggestions_on_organisation_id"
  end

  create_table "contact_tags", force: :cascade do |t|
    t.bigint "contact_id", null: false
    t.datetime "created_at", null: false
    t.bigint "tag_id", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id", "tag_id"], name: "index_contact_tags_on_contact_id_and_tag_id", unique: true
    t.index ["contact_id"], name: "index_contact_tags_on_contact_id"
    t.index ["tag_id"], name: "index_contact_tags_on_tag_id"
  end

  create_table "contact_tasks", force: :cascade do |t|
    t.bigint "contact_id", null: false
    t.bigint "author_id"
    t.bigint "recording_id"
    t.bigint "personal_reminder_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_contact_tasks_on_author_id"
    t.index ["contact_id"], name: "index_contact_tasks_on_contact_id"
    t.index ["personal_reminder_id"], name: "index_contact_tasks_on_personal_reminder_id"
    t.index ["recording_id"], name: "index_contact_tasks_on_recording_id"
    t.check_constraint "num_nonnulls(recording_id, personal_reminder_id) = 1", name: "contact_tasks_one_task"
  end

  create_table "contacts", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "demo", default: false, null: false
    t.string "email"
    t.string "first_name"
    t.bigint "hub_id", null: false
    t.string "kind", default: "person", null: false
    t.string "last_name"
    t.string "linkedin_url"
    t.bigint "member_id"
    t.string "organisation_name"
    t.string "phone"
    t.string "region"
    t.datetime "updated_at", null: false
    t.string "vat_number"
    t.boolean "internship_invited", default: false, null: false
    t.string "street", default: "", null: false
    t.string "postal_code", default: "", null: false
    t.string "city", default: "", null: false
    t.string "country", default: "", null: false
    t.bigint "referent_id"
    t.string "website_url"
    t.string "logo_source"
    t.datetime "logo_checked_at"
    t.index ["demo"], name: "index_contacts_on_demo", where: "demo"
    t.index ["hub_id", "email"], name: "index_contacts_on_hub_id_and_email"
    t.index ["hub_id", "member_id"], name: "index_contacts_on_hub_and_member", unique: true
    t.index ["hub_id", "vat_number"], name: "index_contacts_on_hub_id_and_vat_number"
    t.index ["hub_id"], name: "index_contacts_on_hub_id"
    t.index ["member_id"], name: "index_contacts_on_member_id"
    t.index ["referent_id"], name: "index_contacts_on_referent_id"
  end

  create_table "contribution_closings", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "project_id", null: false
    t.bigint "pole_id", null: false
    t.bigint "contribution_rule_id"
    t.bigint "closed_by_id", null: false
    t.datetime "closed_at", null: false
    t.integer "rate_percent", null: false
    t.bigint "net_cents", null: false
    t.bigint "common_pot_cents", null: false
    t.bigint "pole_pot_cents", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "experience_share_rule_id"
    t.bigint "pot_project_id"
    t.bigint "project_pot_cents", default: 0, null: false
    t.bigint "trainer_cents", default: 0, null: false
    t.bigint "reimbursed_expenses_cents", default: 0, null: false
    t.index ["closed_by_id"], name: "index_contribution_closings_on_closed_by_id"
    t.index ["contribution_rule_id"], name: "index_contribution_closings_on_contribution_rule_id"
    t.index ["experience_share_rule_id"], name: "index_contribution_closings_on_experience_share_rule_id"
    t.index ["hub_id"], name: "index_contribution_closings_on_hub_id"
    t.index ["pole_id"], name: "index_contribution_closings_on_pole_id"
    t.index ["pot_project_id"], name: "index_contribution_closings_on_pot_project_id"
    t.index ["project_id"], name: "index_contribution_closings_on_project_id", unique: true
  end

  create_table "contribution_rules", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "pole_id", null: false
    t.string "base", default: "net_profit", null: false
    t.integer "rate_percent", null: false
    t.date "effective_from", null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_contribution_rules_on_created_by_id"
    t.index ["hub_id"], name: "index_contribution_rules_on_hub_id"
    t.index ["pole_id", "effective_from"], name: "index_contribution_rules_on_pole_id_and_effective_from", unique: true
    t.index ["pole_id"], name: "index_contribution_rules_on_pole_id"
  end

  create_table "design_versions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "kind", default: "named", null: false
    t.jsonb "metrics", default: {}, null: false
    t.text "note"
    t.jsonb "snapshot", default: {}, null: false
    t.datetime "updated_at", null: false
  end

  create_table "document_versions", force: :cascade do |t|
    t.bigint "author_id", null: false
    t.text "body"
    t.datetime "created_at", null: false
    t.bigint "document_id", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_document_versions_on_author_id"
    t.index ["document_id"], name: "index_document_versions_on_document_id"
  end

  create_table "documents", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "drafts", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.string "kind", default: "message", null: false
    t.bigint "message_board_recording_id"
    t.bigint "message_category_id"
    t.string "notify_mode"
    t.jsonb "notify_user_ids", default: [], null: false
    t.datetime "publish_at"
    t.string "share_token"
    t.string "title"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.bigint "vault_recording_id"
    t.index ["hub_id"], name: "index_drafts_on_hub_id"
    t.index ["message_board_recording_id"], name: "index_drafts_on_message_board_recording_id"
    t.index ["message_category_id"], name: "index_drafts_on_message_category_id"
    t.index ["publish_at"], name: "index_drafts_on_publish_at"
    t.index ["share_token"], name: "index_drafts_on_share_token", unique: true
    t.index ["user_id"], name: "index_drafts_on_user_id"
    t.index ["vault_recording_id"], name: "index_drafts_on_vault_recording_id"
  end

  create_table "effectif_requests", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "decided_on"
    t.bigint "hub_id", null: false
    t.bigint "member_enrollment_id", null: false
    t.text "motivation"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id"], name: "index_effectif_requests_on_hub_id"
    t.index ["member_enrollment_id", "status"], name: "index_effectif_requests_on_member_enrollment_id_and_status"
    t.index ["member_enrollment_id"], name: "index_effectif_requests_on_member_enrollment_id"
  end

  create_table "email_deliveries", force: :cascade do |t|
    t.string "action", null: false
    t.datetime "created_at", null: false
    t.string "error_message"
    t.string "mailer", null: false
    t.string "message_id"
    t.string "reason"
    t.string "recipient", null: false
    t.string "status", null: false
    t.index ["created_at"], name: "index_email_deliveries_on_created_at"
    t.index ["recipient", "created_at"], name: "index_email_deliveries_on_recipient_and_created_at"
  end

  create_table "event_registration_forms", force: :cascade do |t|
    t.bigint "schedule_entry_id", null: false
    t.boolean "enabled", default: false, null: false
    t.string "token", null: false
    t.string "title"
    t.string "phone_requirement", default: "optional", null: false
    t.jsonb "fields", default: [], null: false
    t.string "submit_label"
    t.string "thank_you_title"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["schedule_entry_id"], name: "index_event_registration_forms_on_schedule_entry_id", unique: true
    t.index ["token"], name: "index_event_registration_forms_on_token", unique: true
  end

  create_table "event_registrations", force: :cascade do |t|
    t.bigint "event_registration_form_id", null: false
    t.string "first_name", null: false
    t.string "last_name", null: false
    t.string "email", null: false
    t.string "phone"
    t.jsonb "answers", default: {}, null: false
    t.string "token", null: false
    t.datetime "cancelled_at"
    t.datetime "confirmation_sent_at"
    t.datetime "reminder_sent_at"
    t.datetime "checked_in_at"
    t.datetime "excused_at"
    t.datetime "thanked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "event_registration_form_id, lower((email)::text)", name: "index_event_registrations_active_email", unique: true, where: "(cancelled_at IS NULL)"
    t.index ["event_registration_form_id"], name: "index_event_registrations_on_event_registration_form_id"
    t.index ["token"], name: "index_event_registrations_on_token", unique: true
  end

  create_table "events", force: :cascade do |t|
    t.string "action", null: false
    t.bigint "actor_id", null: false
    t.bigint "bucket_id"
    t.datetime "created_at", null: false
    t.jsonb "details", default: {}, null: false
    t.bigint "impersonation_session_id"
    t.bigint "target_id", null: false
    t.string "target_type", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_events_on_actor_id"
    t.index ["bucket_id", "created_at"], name: "index_events_on_bucket_id_and_created_at"
    t.index ["bucket_id"], name: "index_events_on_bucket_id"
    t.index ["created_at", "id"], name: "index_events_on_created_at_and_id_desc", order: :desc
    t.index ["impersonation_session_id"], name: "index_events_on_impersonation_session_id"
    t.index ["target_type", "target_id"], name: "index_events_on_target"
  end

  create_table "expense_allocations", force: :cascade do |t|
    t.bigint "amount_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.bigint "expense_id", null: false
    t.string "note", default: "", null: false
    t.bigint "project_id", null: false
    t.datetime "updated_at", null: false
    t.string "budget_line_id"
    t.boolean "budget_line_settled", default: true, null: false
    t.index ["expense_id"], name: "index_expense_allocations_on_expense_id"
    t.index ["project_id"], name: "index_expense_allocations_on_project_id"
  end

  create_table "expense_lines", force: :cascade do |t|
    t.bigint "amount_excl_vat_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.bigint "expense_id", null: false
    t.string "label", default: "", null: false
    t.datetime "updated_at", null: false
    t.bigint "vat_cents", default: 0, null: false
    t.string "vat_rate", default: "21", null: false
    t.index ["expense_id"], name: "index_expense_lines_on_expense_id"
  end

  create_table "expense_poles", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "expense_id", null: false
    t.bigint "pole_id", null: false
    t.datetime "updated_at", null: false
    t.index ["expense_id", "pole_id"], name: "index_expense_poles_on_expense_id_and_pole_id", unique: true
    t.index ["expense_id"], name: "index_expense_poles_on_expense_id"
    t.index ["pole_id"], name: "index_expense_poles_on_pole_id"
  end

  create_table "expenses", force: :cascade do |t|
    t.bigint "amount_excl_vat_cents", default: 0, null: false
    t.string "billing_zone", default: "belgium", null: false
    t.string "billit_order_id"
    t.bigint "cash_transaction_id"
    t.string "category", default: "", null: false
    t.datetime "created_at", null: false
    t.bigint "eu_vat_cents", default: 0, null: false
    t.string "eu_vat_rate", default: "", null: false
    t.string "expense_type", default: "services_and_goods", null: false
    t.string "external_ref", default: "", null: false
    t.bigint "hub_id", null: false
    t.date "invoice_date"
    t.string "name", default: "", null: false
    t.string "paid_by", default: "", null: false
    t.date "payment_date"
    t.string "payment_type", default: "bank_transfer", null: false
    t.bigint "pole_id"
    t.bigint "project_id"
    t.boolean "reimbursed", default: false, null: false
    t.bigint "requested_by_id"
    t.string "status", default: "processing", null: false
    t.bigint "structure_id", null: false
    t.string "supplier", default: "", null: false
    t.bigint "supplier_contact_id"
    t.bigint "total_incl_vat_cents", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "vat_cents", default: 0, null: false
    t.string "vat_rate", default: "21", null: false
    t.bigint "beneficiary_contact_id"
    t.bigint "experience_trainer_id"
    t.boolean "experience_unplanned", default: false, null: false
    t.integer "piece_year"
    t.integer "piece_number"
    t.boolean "vat_included", default: false, null: false
    t.string "supply_nature", default: "services", null: false
    t.bigint "subsidy_id"
    t.index ["beneficiary_contact_id"], name: "index_expenses_on_beneficiary_contact_id"
    t.index ["cash_transaction_id"], name: "index_expenses_on_cash_transaction_id"
    t.index ["experience_trainer_id"], name: "index_expenses_on_experience_trainer_id"
    t.index ["hub_id", "billit_order_id"], name: "index_expenses_on_hub_id_and_billit_order_id", unique: true, where: "(billit_order_id IS NOT NULL)"
    t.index ["hub_id", "external_ref"], name: "index_expenses_unique_external_ref_per_hub", unique: true, where: "((external_ref IS NOT NULL) AND ((external_ref)::text <> ''::text))"
    t.index ["hub_id", "invoice_date"], name: "index_expenses_on_hub_id_and_invoice_date"
    t.index ["hub_id", "status"], name: "index_expenses_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_expenses_on_hub_id"
    t.index ["pole_id"], name: "index_expenses_on_pole_id"
    t.index ["project_id"], name: "index_expenses_on_project_id"
    t.index ["requested_by_id"], name: "index_expenses_on_requested_by_id"
    t.index ["structure_id", "piece_year", "piece_number"], name: "index_expenses_on_piece_number", unique: true, where: "(piece_number IS NOT NULL)"
    t.index ["structure_id"], name: "index_expenses_on_structure_id"
    t.index ["subsidy_id"], name: "index_expenses_on_subsidy_id"
    t.index ["supplier_contact_id"], name: "index_expenses_on_supplier_contact_id"
    t.check_constraint "supply_nature::text = ANY (ARRAY['services'::character varying::text, 'goods'::character varying::text])", name: "expenses_supply_nature_check"
  end

  create_table "experience_agreements", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.integer "version", null: false
    t.bigint "published_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "version"], name: "index_experience_agreements_on_hub_id_and_version", unique: true
    t.index ["hub_id"], name: "index_experience_agreements_on_hub_id"
    t.index ["published_by_id"], name: "index_experience_agreements_on_published_by_id"
  end

  create_table "experience_broadcasts", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "project_id", null: false
    t.bigint "experience_trainer_id", null: false
    t.string "subject", null: false
    t.text "body", null: false
    t.integer "recipients_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["experience_trainer_id"], name: "index_experience_broadcasts_on_experience_trainer_id"
    t.index ["hub_id"], name: "index_experience_broadcasts_on_hub_id"
    t.index ["project_id"], name: "index_experience_broadcasts_on_project_id"
  end

  create_table "experience_messages", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "experience_relay_id", null: false
    t.string "direction", null: false
    t.string "subject", default: "", null: false
    t.text "body", null: false
    t.integer "attachments_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "author_id"
    t.index ["author_id"], name: "index_experience_messages_on_author_id"
    t.index ["experience_relay_id"], name: "index_experience_messages_on_experience_relay_id"
    t.index ["hub_id"], name: "index_experience_messages_on_hub_id"
  end

  create_table "experience_proposals", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "experience_slot_id", null: false
    t.bigint "experience_trainer_id", null: false
    t.string "title", null: false
    t.text "summary", default: "", null: false
    t.text "program", default: "", null: false
    t.text "audience", default: "", null: false
    t.text "what_to_bring", default: "", null: false
    t.integer "min_participants", null: false
    t.integer "max_participants", null: false
    t.integer "price_cents", null: false
    t.jsonb "planned_costs", default: [], null: false
    t.string "billing_name", default: "", null: false
    t.string "billing_number", default: "", null: false
    t.boolean "show_email", default: false, null: false
    t.string "public_phone", default: "", null: false
    t.bigint "experience_agreement_id", null: false
    t.datetime "agreement_accepted_at", null: false
    t.string "status", default: "submitted", null: false
    t.bigint "project_id"
    t.datetime "decided_at"
    t.bigint "decided_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "cancelled_at"
    t.string "billing_mode", default: "invoice", null: false
    t.datetime "below_min_alerted_at"
    t.index ["decided_by_id"], name: "index_experience_proposals_on_decided_by_id"
    t.index ["experience_agreement_id"], name: "index_experience_proposals_on_experience_agreement_id"
    t.index ["experience_slot_id"], name: "index_experience_proposals_on_experience_slot_id"
    t.index ["experience_trainer_id"], name: "index_experience_proposals_on_experience_trainer_id"
    t.index ["hub_id"], name: "index_experience_proposals_on_hub_id"
    t.index ["project_id"], name: "index_experience_proposals_on_project_id"
  end

  create_table "experience_relays", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "project_id", null: false
    t.bigint "participant_id", null: false
    t.string "token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id"], name: "index_experience_relays_on_hub_id"
    t.index ["participant_id"], name: "index_experience_relays_on_participant_id"
    t.index ["project_id", "participant_id"], name: "index_experience_relays_on_project_id_and_participant_id", unique: true
    t.index ["project_id"], name: "index_experience_relays_on_project_id"
    t.index ["token"], name: "index_experience_relays_on_token", unique: true
  end

  create_table "experience_share_rules", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.date "effective_from", null: false
    t.integer "trainer_percent", null: false
    t.integer "pole_percent", null: false
    t.integer "project_percent", null: false
    t.bigint "pot_project_id"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_experience_share_rules_on_created_by_id"
    t.index ["hub_id", "effective_from"], name: "index_experience_share_rules_on_hub_id_and_effective_from", unique: true
    t.index ["hub_id"], name: "index_experience_share_rules_on_hub_id"
    t.index ["pot_project_id"], name: "index_experience_share_rules_on_pot_project_id"
  end

  create_table "experience_slots", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "training_type_id", null: false
    t.bigint "training_location_id"
    t.date "date", null: false
    t.string "start_time", null: false
    t.string "end_time", null: false
    t.string "theme", default: "", null: false
    t.text "notes", default: "", null: false
    t.date "proposals_deadline", null: false
    t.string "status", default: "open", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "project_id"
    t.index ["hub_id", "date"], name: "index_experience_slots_on_hub_id_and_date"
    t.index ["hub_id"], name: "index_experience_slots_on_hub_id"
    t.index ["project_id"], name: "index_experience_slots_on_project_id"
    t.index ["training_location_id"], name: "index_experience_slots_on_training_location_id"
    t.index ["training_type_id"], name: "index_experience_slots_on_training_type_id"
  end

  create_table "experience_trainers", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "contact_id", null: false
    t.string "token", null: false
    t.bigint "invited_by_id"
    t.datetime "invitation_sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id"], name: "index_experience_trainers_on_contact_id"
    t.index ["hub_id", "contact_id"], name: "index_experience_trainers_on_hub_id_and_contact_id", unique: true
    t.index ["hub_id"], name: "index_experience_trainers_on_hub_id"
    t.index ["invited_by_id"], name: "index_experience_trainers_on_invited_by_id"
    t.index ["token"], name: "index_experience_trainers_on_token", unique: true
  end

  create_table "finance_audit_events", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "structure_id"
    t.string "auditable_type", null: false
    t.bigint "auditable_id", null: false
    t.string "piece_reference"
    t.string "action", null: false
    t.jsonb "changeset", default: {}, null: false
    t.jsonb "snapshot"
    t.text "reason"
    t.bigint "user_id"
    t.string "actor_name"
    t.string "source", default: "system", null: false
    t.integer "sequence", null: false
    t.string "prev_hash", null: false
    t.string "entry_hash", null: false
    t.datetime "created_at", null: false
    t.index ["auditable_type", "auditable_id"], name: "index_finance_audit_events_on_auditable"
    t.index ["hub_id", "created_at"], name: "index_finance_audit_events_on_hub_id_and_created_at"
    t.index ["hub_id", "sequence"], name: "index_finance_audit_events_on_hub_id_and_sequence", unique: true
    t.check_constraint "action::text = ANY (ARRAY['created'::character varying::text, 'updated'::character varying::text, 'document_added'::character varying::text, 'document_removed'::character varying::text, 'deleted'::character varying::text, 'closed'::character varying::text, 'reopened'::character varying::text])", name: "finance_audit_events_action_known"
  end

  create_table "finance_categories", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "enabled", default: true, null: false
    t.bigint "hub_id", null: false
    t.string "kind", default: "both", null: false
    t.string "label", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "label"], name: "index_finance_categories_on_hub_id_and_label", unique: true
    t.index ["hub_id"], name: "index_finance_categories_on_hub_id"
  end

  create_table "fiscal_years", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "structure_id", null: false
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.string "status", default: "open", null: false
    t.datetime "closed_at"
    t.bigint "closed_by_id"
    t.jsonb "closing"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "annex", default: {}, null: false
    t.bigint "approved_by_assembly_id"
    t.boolean "discharge_granted", default: false, null: false
    t.date "filed_on"
    t.index ["approved_by_assembly_id"], name: "index_fiscal_years_on_approved_by_assembly_id"
    t.index ["hub_id"], name: "index_fiscal_years_on_hub_id"
    t.index ["structure_id", "starts_on"], name: "index_fiscal_years_on_structure_id_and_starts_on", unique: true
    t.index ["structure_id"], name: "index_fiscal_years_on_structure_id"
    t.check_constraint "ends_on > starts_on", name: "fiscal_years_ends_after_start"
    t.check_constraint "status::text = ANY (ARRAY['open'::character varying::text, 'closed'::character varying::text])", name: "fiscal_years_status_known"
  end

  create_table "folder_expansions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "recording_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["recording_id"], name: "index_folder_expansions_on_recording_id"
    t.index ["user_id", "recording_id"], name: "index_folder_expansions_on_user_id_and_recording_id", unique: true
    t.index ["user_id"], name: "index_folder_expansions_on_user_id"
  end

  create_table "folders", force: :cascade do |t|
    t.string "color"
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.string "icon"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id"], name: "index_folders_on_hub_id"
  end

  create_table "follow_up_visits", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "happened_on", null: false
    t.string "kind", null: false
    t.text "notes"
    t.datetime "updated_at", null: false
  end

  create_table "forward_message_ids", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "message_id", null: false
    t.bigint "recording_id", null: false
    t.datetime "updated_at", null: false
    t.index ["message_id"], name: "index_forward_message_ids_on_message_id", unique: true
    t.index ["recording_id"], name: "index_forward_message_ids_on_recording_id"
  end

  create_table "general_assemblies", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "held_on", null: false
    t.bigint "hub_id", null: false
    t.text "notes"
    t.bigint "structure_id", null: false
    t.string "title"
    t.datetime "updated_at", null: false
    t.index ["hub_id", "held_on"], name: "index_general_assemblies_on_hub_id_and_held_on"
    t.index ["hub_id"], name: "index_general_assemblies_on_hub_id"
    t.index ["structure_id"], name: "index_general_assemblies_on_structure_id"
  end

  create_table "gift_voucher_kinds", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "training_type_id", null: false
    t.string "name", null: false
    t.text "description", default: "", null: false
    t.integer "price_cents", null: false
    t.string "vat_rate", default: "21", null: false
    t.boolean "duo", default: true, null: false
    t.boolean "active", default: true, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "duo_price_cents"
    t.index ["hub_id"], name: "index_gift_voucher_kinds_on_hub_id"
    t.index ["training_type_id"], name: "index_gift_voucher_kinds_on_training_type_id"
  end

  create_table "gift_voucher_orders", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "contact_id"
    t.bigint "sales_invoice_id"
    t.string "access_token", null: false
    t.string "status", default: "ordered", null: false
    t.string "company_name", null: false
    t.string "vat_number", default: "", null: false
    t.string "street", default: "", null: false
    t.string "postal_code", default: "", null: false
    t.string "city", default: "", null: false
    t.string "country", default: "BE", null: false
    t.string "contact_name", null: false
    t.string "contact_email", null: false
    t.text "message", default: "", null: false
    t.string "illustration", default: "fete", null: false
    t.integer "discount_percent", default: 0, null: false
    t.integer "total_cents", default: 0, null: false
    t.text "invoice_error"
    t.datetime "invoiced_at"
    t.datetime "paid_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["access_token"], name: "index_gift_voucher_orders_on_access_token", unique: true
    t.index ["contact_id"], name: "index_gift_voucher_orders_on_contact_id"
    t.index ["hub_id"], name: "index_gift_voucher_orders_on_hub_id"
    t.index ["sales_invoice_id"], name: "index_gift_voucher_orders_on_sales_invoice_id"
    t.index ["status"], name: "index_gift_voucher_orders_on_status"
  end

  create_table "gift_vouchers", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "gift_voucher_kind_id", null: false
    t.string "code", null: false
    t.string "access_token", null: false
    t.integer "places", default: 1, null: false
    t.integer "unit_price_cents", null: false
    t.integer "amount_cents", null: false
    t.string "buyer_name", null: false
    t.string "buyer_email", null: false
    t.string "recipient_name", default: "", null: false
    t.string "recipient_email"
    t.text "message", default: "", null: false
    t.string "illustration", default: "fete", null: false
    t.string "delivery", default: "now", null: false
    t.datetime "deliver_at"
    t.string "status", default: "pending", null: false
    t.datetime "paid_at"
    t.datetime "delivered_at"
    t.date "expires_on"
    t.datetime "reminded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "gift_voucher_order_id"
    t.index ["access_token"], name: "index_gift_vouchers_on_access_token", unique: true
    t.index ["code"], name: "index_gift_vouchers_on_code", unique: true
    t.index ["gift_voucher_kind_id"], name: "index_gift_vouchers_on_gift_voucher_kind_id"
    t.index ["gift_voucher_order_id"], name: "index_gift_vouchers_on_gift_voucher_order_id"
    t.index ["hub_id"], name: "index_gift_vouchers_on_hub_id"
    t.index ["status", "deliver_at"], name: "index_gift_vouchers_on_status_and_deliver_at"
  end

  create_table "group_memberships", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "group_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["group_id", "user_id"], name: "index_group_memberships_on_group_id_and_user_id", unique: true
    t.index ["group_id"], name: "index_group_memberships_on_group_id"
    t.index ["user_id"], name: "index_group_memberships_on_user_id"
  end

  create_table "groups", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "name"], name: "index_groups_on_hub_id_and_name", unique: true
    t.index ["hub_id"], name: "index_groups_on_hub_id"
  end

  create_table "hero_month_votes", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.date "month", null: false
    t.bigint "voter_id", null: false
    t.bigint "candidate_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["candidate_id"], name: "index_hero_month_votes_on_candidate_id"
    t.index ["hub_id", "month", "voter_id"], name: "index_hero_month_votes_on_hub_id_and_month_and_voter_id", unique: true
    t.index ["hub_id"], name: "index_hero_month_votes_on_hub_id"
    t.index ["voter_id"], name: "index_hero_month_votes_on_voter_id"
  end

  create_table "hill_chart_snapshots", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "positions", default: {}, null: false
    t.datetime "updated_at", null: false
  end

  create_table "hub_exports", force: :cascade do |t|
    t.integer "attachments_count", default: 0, null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.text "error_message"
    t.datetime "expires_at"
    t.bigint "hub_id", null: false
    t.integer "recordings_count", default: 0, null: false
    t.bigint "requester_id", null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "created_at"], name: "index_hub_exports_on_hub_id_and_created_at"
    t.index ["hub_id"], name: "index_hub_exports_on_hub_id"
    t.index ["requester_id"], name: "index_hub_exports_on_requester_id"
  end

  create_table "hubs", force: :cascade do |t|
    t.string "country"
    t.datetime "created_at", null: false
    t.string "currency", default: "EUR", null: false
    t.jsonb "custom_tool_names", default: {}, null: false
    t.string "default_locale", default: "fr", null: false
    t.jsonb "default_message_categories", default: [], null: false
    t.jsonb "disabled_tools", default: [], null: false
    t.integer "mileage_rate_cents", default: 42, null: false
    t.string "name", null: false
    t.jsonb "settings", default: {}
    t.string "slug", null: false
    t.string "timezone", default: "Europe/Brussels", null: false
    t.datetime "updated_at", null: false
    t.jsonb "vat_rates", default: ["0", "6", "12", "21"], null: false
    t.integer "gift_voucher_discount_threshold"
    t.integer "gift_voucher_discount_percent", default: 0, null: false
    t.index ["slug"], name: "index_hubs_on_slug", unique: true
  end

  create_table "idea_notes", force: :cascade do |t|
    t.string "category", default: "", null: false
    t.text "content", default: "", null: false
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.jsonb "tags", default: [], null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "stage", default: "reserve", null: false
    t.string "theme"
    t.string "period", default: "", null: false
    t.string "facilitators_note", default: "", null: false
    t.integer "duration_days", default: 1, null: false
    t.integer "max_participants"
    t.jsonb "program", default: [], null: false
    t.jsonb "facilitator_ids", default: [], null: false
    t.jsonb "price_estimate"
    t.bigint "owner_id"
    t.bigint "training_type_id"
    t.bigint "training_location_id"
    t.index ["hub_id", "stage"], name: "index_idea_notes_on_hub_id_and_stage"
    t.index ["hub_id"], name: "index_idea_notes_on_hub_id"
    t.index ["owner_id"], name: "index_idea_notes_on_owner_id"
    t.index ["training_location_id"], name: "index_idea_notes_on_training_location_id"
    t.index ["training_type_id"], name: "index_idea_notes_on_training_type_id"
  end

  create_table "impersonation_sessions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "ended_at"
    t.bigint "hub_id", null: false
    t.datetime "started_at", null: false
    t.bigint "superadmin_id", null: false
    t.string "target_role"
    t.bigint "target_user_id", null: false
    t.datetime "updated_at", null: false
    t.index ["ended_at", "started_at"], name: "index_impersonation_sessions_on_ended_at_and_started_at"
    t.index ["hub_id"], name: "index_impersonation_sessions_on_hub_id"
    t.index ["superadmin_id"], name: "index_impersonation_sessions_on_superadmin_id"
    t.index ["target_user_id"], name: "index_impersonation_sessions_on_target_user_id"
  end

  create_table "inbox_forwards", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "from_email"
    t.string "from_name"
    t.string "message_id"
    t.string "subject"
    t.datetime "updated_at", null: false
  end

  create_table "inboxes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.index ["token"], name: "index_inboxes_on_token", unique: true
  end

  create_table "interest_answers", force: :cascade do |t|
    t.bigint "interest_test_id", null: false
    t.string "email", null: false
    t.string "first_name", default: "", null: false
    t.jsonb "periods", default: [], null: false
    t.string "price_answer"
    t.text "comment", default: "", null: false
    t.datetime "notified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["interest_test_id", "email"], name: "index_interest_answers_on_interest_test_id_and_email", unique: true
  end

  create_table "interest_tests", force: :cascade do |t|
    t.bigint "idea_note_id", null: false
    t.string "token", null: false
    t.string "question", null: false
    t.text "intro", default: "", null: false
    t.jsonb "periods", default: [], null: false
    t.integer "price_cents"
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["idea_note_id"], name: "index_interest_tests_on_idea_note_id", unique: true
    t.index ["token"], name: "index_interest_tests_on_token", unique: true
  end

  create_table "interface_grants", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "granted_by_id"
    t.bigint "hub_id"
    t.string "interface", null: false
    t.bigint "source_hub_id"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["granted_by_id"], name: "index_interface_grants_on_granted_by_id"
    t.index ["hub_id"], name: "index_interface_grants_on_hub_id"
    t.index ["source_hub_id"], name: "index_interface_grants_on_source_hub_id"
    t.index ["user_id", "interface", "hub_id"], name: "index_interface_grants_uniqueness", unique: true
    t.index ["user_id"], name: "index_interface_grants_on_user_id"
    t.check_constraint "interface::text = 'planto'::text AND hub_id IS NULL OR interface::text <> 'planto'::text AND hub_id IS NOT NULL", name: "interface_grants_hub_presence"
  end

  create_table "interventions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "happened_on", null: false
    t.string "kind", null: false
    t.text "notes"
    t.bigint "plant_record_id"
    t.datetime "updated_at", null: false
    t.index ["plant_record_id"], name: "index_interventions_on_plant_record_id"
  end

  create_table "interviews", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "notes"
    t.jsonb "responses", default: {}, null: false
    t.datetime "updated_at", null: false
  end

  create_table "invoice_email_templates", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "structure_id", null: false
    t.bigint "pole_id"
    t.string "subject", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id"], name: "index_invoice_email_templates_on_hub_id"
    t.index ["pole_id"], name: "index_invoice_email_templates_on_pole_id"
    t.index ["structure_id", "pole_id"], name: "index_invoice_email_templates_on_structure_and_pole", unique: true, where: "(pole_id IS NOT NULL)"
    t.index ["structure_id"], name: "index_invoice_email_templates_on_structure_default", unique: true, where: "(pole_id IS NULL)"
    t.index ["structure_id"], name: "index_invoice_email_templates_on_structure_id"
  end

  create_table "legacy_refs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "legacy_id", null: false
    t.string "legacy_table", null: false
    t.bigint "new_id", null: false
    t.string "new_type", null: false
    t.datetime "updated_at", null: false
    t.index ["legacy_table", "legacy_id"], name: "index_legacy_refs_uniqueness", unique: true
    t.index ["new_type", "new_id"], name: "index_legacy_refs_on_new_type_and_new_id"
  end

  create_table "legacy_unresolved_refs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "fk_column", null: false
    t.string "from_legacy_id", null: false
    t.string "from_table", null: false
    t.string "target_legacy_id", null: false
    t.string "target_table", null: false
    t.datetime "updated_at", null: false
    t.index ["from_table", "from_legacy_id", "fk_column"], name: "index_legacy_unresolved_uniqueness", unique: true
  end

  create_table "libraries", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "root_recording_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "todoset_recording_id"
    t.bigint "message_board_recording_id"
    t.index ["hub_id"], name: "index_libraries_on_hub_id", unique: true
    t.index ["message_board_recording_id"], name: "index_libraries_on_message_board_recording_id"
    t.index ["todoset_recording_id"], name: "index_libraries_on_todoset_recording_id"
  end

  create_table "link_previews", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.datetime "fetched_at"
    t.string "site_name"
    t.string "status", default: "pending", null: false
    t.string "title"
    t.datetime "updated_at", null: false
    t.text "url", null: false
    t.string "url_digest", null: false
    t.index ["url_digest"], name: "index_link_previews_on_url_digest", unique: true
  end

  create_table "login_codes", force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.string "code_digest", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.bigint "member_id"
    t.string "sent_to"
    t.index ["member_id", "created_at"], name: "index_login_codes_on_member_id_and_created_at"
    t.index ["token_digest"], name: "index_login_codes_on_token_digest", unique: true
    t.index ["user_id", "created_at"], name: "index_login_codes_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_login_codes_on_user_id"
    t.check_constraint "num_nonnulls(user_id, member_id) = 1", name: "login_codes_one_owner"
  end

  create_table "mail_attachments", force: :cascade do |t|
    t.bigint "mail_message_id", null: false
    t.string "part_id", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.bigint "byte_size", default: 0, null: false
    t.string "content_id"
    t.boolean "inline", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["mail_message_id"], name: "index_mail_attachments_on_mail_message_id"
  end

  create_table "mail_comments", force: :cascade do |t|
    t.bigint "mail_conversation_id"
    t.bigint "creator_id"
    t.text "body", null: false
    t.datetime "edited_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "thinking_since"
    t.bigint "mail_review_id"
    t.index ["creator_id"], name: "index_mail_comments_on_creator_id"
    t.index ["mail_conversation_id"], name: "index_mail_comments_on_mail_conversation_id"
    t.index ["mail_review_id"], name: "index_mail_comments_on_mail_review_id"
    t.check_constraint "num_nonnulls(mail_conversation_id, mail_review_id) = 1", name: "mail_comments_one_place"
  end

  create_table "mail_conversations", force: :cascade do |t|
    t.bigint "mailbox_id", null: false
    t.string "gmail_thread_id"
    t.string "subject"
    t.text "snippet"
    t.string "correspondent_name"
    t.string "correspondent_email"
    t.string "status", default: "to_handle", null: false
    t.date "waiting_until"
    t.bigint "assignee_id"
    t.integer "messages_count", default: 0, null: false
    t.boolean "has_attachments", default: false, null: false
    t.boolean "in_inbox", default: false, null: false
    t.boolean "hidden", default: false, null: false
    t.datetime "last_message_at"
    t.datetime "last_inbound_at"
    t.datetime "last_outbound_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "mail_newsletter_id"
    t.bigint "issue_of_id"
    t.boolean "filed_in_gmail", default: false, null: false
    t.string "bin"
    t.string "gmail_bin"
    t.datetime "binned_at"
    t.bigint "binned_by_id"
    t.index ["assignee_id"], name: "index_mail_conversations_on_assignee_id"
    t.index ["issue_of_id"], name: "index_mail_conversations_on_issue_of_id"
    t.index ["mail_newsletter_id"], name: "index_mail_conversations_on_mail_newsletter_id"
    t.index ["mailbox_id", "binned_at"], name: "index_mail_conversations_on_mailbox_id_and_binned_at", where: "(bin IS NOT NULL)"
    t.index ["mailbox_id", "gmail_thread_id"], name: "index_mail_conversations_on_mailbox_id_and_gmail_thread_id", unique: true
    t.index ["mailbox_id", "last_outbound_at"], name: "index_mail_conversations_on_mailbox_id_and_last_outbound_at"
    t.index ["mailbox_id", "status", "last_message_at"], name: "idx_on_mailbox_id_status_last_message_at_015b146ea0"
  end

  create_table "mail_deliveries", force: :cascade do |t|
    t.bigint "mailbox_id", null: false
    t.bigint "mail_conversation_id"
    t.bigint "author_id"
    t.bigint "last_seen_id"
    t.string "status", default: "queued", null: false
    t.string "problem"
    t.jsonb "to_people", default: [], null: false
    t.jsonb "cc_people", default: [], null: false
    t.string "subject"
    t.text "body_text", null: false
    t.string "then_status", default: "done", null: false
    t.date "waiting_until"
    t.datetime "send_at", null: false
    t.string "gmail_id"
    t.string "gmail_thread_id"
    t.datetime "filed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "programmed", default: false, null: false
    t.bigint "mail_review_id"
    t.bigint "mail_draft_id"
    t.jsonb "bcc_people", default: [], null: false
    t.bigint "forwards_id"
    t.index ["author_id"], name: "index_mail_deliveries_on_author_id"
    t.index ["forwards_id"], name: "index_mail_deliveries_on_forwards_id"
    t.index ["last_seen_id"], name: "index_mail_deliveries_on_last_seen_id"
    t.index ["mail_conversation_id"], name: "index_mail_deliveries_on_mail_conversation_id"
    t.index ["mail_draft_id"], name: "index_mail_deliveries_on_mail_draft_id"
    t.index ["mail_review_id"], name: "index_mail_deliveries_on_mail_review_id"
    t.index ["mailbox_id", "status"], name: "index_mail_deliveries_on_mailbox_id_and_status"
    t.index ["send_at"], name: "index_mail_deliveries_on_scheduled", where: "((status)::text = 'scheduled'::text)"
  end

  create_table "mail_drafts", force: :cascade do |t|
    t.bigint "mail_conversation_id"
    t.bigint "mailbox_id"
    t.bigint "author_id"
    t.string "source", null: false
    t.integer "version", default: 1, null: false
    t.jsonb "to_people", default: [], null: false
    t.jsonb "cc_people", default: [], null: false
    t.string "subject"
    t.text "body_text", default: "", null: false
    t.bigint "gmail_mailbox_id"
    t.string "gmail_draft_id"
    t.string "gmail_message_id"
    t.integer "gmail_version"
    t.string "gmail_only"
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "bcc_people", default: [], null: false
    t.index ["author_id"], name: "index_mail_drafts_on_author_id"
    t.index ["gmail_mailbox_id", "gmail_draft_id"], name: "index_mail_drafts_on_gmail_mailbox_id_and_gmail_draft_id", unique: true
    t.index ["mail_conversation_id"], name: "index_mail_drafts_on_mail_conversation_id"
    t.index ["mailbox_id"], name: "index_mail_drafts_on_mailbox_id"
    t.check_constraint "num_nonnulls(mail_conversation_id, mailbox_id) = 1", name: "mail_drafts_one_place"
  end

  create_table "mail_invitations", force: :cascade do |t|
    t.bigint "mailbox_id", null: false
    t.bigint "mail_message_id"
    t.string "uid", null: false
    t.string "recurrence_id", default: "", null: false
    t.integer "sequence", default: 0, null: false
    t.datetime "stamped_at"
    t.boolean "cancelled", default: false, null: false
    t.string "title"
    t.string "location"
    t.string "video_url"
    t.string "organizer_name"
    t.string "organizer_email"
    t.string "attendee_email"
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.boolean "all_day", default: false, null: false
    t.string "time_zone", null: false
    t.string "rrule"
    t.datetime "excluded_dates", default: [], null: false, array: true
    t.string "answer"
    t.bigint "answered_by_id"
    t.datetime "answered_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["mail_message_id"], name: "index_mail_invitations_on_mail_message_id"
    t.index ["mailbox_id", "uid", "recurrence_id"], name: "index_mail_invitations_on_mailbox_id_and_uid_and_recurrence_id", unique: true
  end

  create_table "mail_messages", force: :cascade do |t|
    t.bigint "mail_conversation_id", null: false
    t.bigint "mailbox_id", null: false
    t.bigint "author_id"
    t.string "gmail_id", null: false
    t.string "message_id_header"
    t.text "references_header"
    t.string "list_id"
    t.string "from_name"
    t.string "from_email"
    t.string "reply_to_email"
    t.jsonb "to_people", default: [], null: false
    t.jsonb "cc_people", default: [], null: false
    t.string "subject"
    t.text "body_text"
    t.text "body_html"
    t.boolean "outgoing", default: false, null: false
    t.boolean "hidden", default: false, null: false
    t.datetime "sent_at", null: false
    t.tsvector "search_vector"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "unsubscribe"
    t.jsonb "bcc_people", default: [], null: false
    t.bigint "forwards_id"
    t.index ["author_id"], name: "index_mail_messages_on_author_id"
    t.index ["forwards_id"], name: "index_mail_messages_on_forwards_id"
    t.index ["from_email"], name: "index_mail_messages_on_from_email"
    t.index ["list_id"], name: "index_mail_messages_on_list_id", where: "(list_id IS NOT NULL)"
    t.index ["mail_conversation_id", "sent_at"], name: "index_mail_messages_on_mail_conversation_id_and_sent_at"
    t.index ["mailbox_id", "gmail_id"], name: "index_mail_messages_on_mailbox_id_and_gmail_id", unique: true
    t.index ["search_vector"], name: "index_mail_messages_on_search_vector", using: :gin
  end

  create_table "mail_newsletters", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "author_id"
    t.bigint "unsubscribed_by_id"
    t.datetime "unsubscribed_at"
    t.string "name", null: false
    t.string "list_id"
    t.string "sender_email"
    t.boolean "lists_only", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_mail_newsletters_on_author_id"
    t.index ["hub_id", "list_id"], name: "index_mail_newsletters_on_hub_id_and_list_id", unique: true
    t.index ["hub_id", "sender_email"], name: "index_mail_newsletters_on_hub_id_and_sender_email", unique: true
    t.index ["hub_id"], name: "index_mail_newsletters_on_hub_id"
    t.index ["unsubscribed_by_id"], name: "index_mail_newsletters_on_unsubscribed_by_id"
  end

  create_table "mail_nova_drafts", force: :cascade do |t|
    t.bigint "mail_conversation_id", null: false
    t.bigint "asker_id"
    t.bigint "last_seen_id"
    t.string "status", default: "working", null: false
    t.text "notes"
    t.text "body"
    t.jsonb "sources", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["asker_id"], name: "index_mail_nova_drafts_on_asker_id"
    t.index ["last_seen_id"], name: "index_mail_nova_drafts_on_last_seen_id"
    t.index ["mail_conversation_id"], name: "index_mail_nova_drafts_on_mail_conversation_id", unique: true
  end

  create_table "mail_presences", force: :cascade do |t|
    t.bigint "mail_conversation_id", null: false
    t.bigint "user_id", null: false
    t.boolean "writing", default: false, null: false
    t.datetime "seen_at", null: false
    t.index ["mail_conversation_id", "user_id"], name: "index_mail_presences_on_mail_conversation_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_mail_presences_on_user_id"
  end

  create_table "mail_reads", force: :cascade do |t|
    t.bigint "mail_conversation_id", null: false
    t.bigint "user_id", null: false
    t.datetime "read_at", null: false
    t.index ["mail_conversation_id", "user_id"], name: "index_mail_reads_on_mail_conversation_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_mail_reads_on_user_id"
  end

  create_table "mail_reviews", force: :cascade do |t|
    t.bigint "mail_conversation_id"
    t.bigint "mailbox_id"
    t.bigint "author_id"
    t.bigint "reviewer_id"
    t.string "status", default: "asked", null: false
    t.integer "turn", default: 1, null: false
    t.text "note"
    t.jsonb "to_people", default: [], null: false
    t.jsonb "cc_people", default: [], null: false
    t.string "subject"
    t.text "body_text", null: false
    t.jsonb "before"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "bcc_people", default: [], null: false
    t.index ["author_id"], name: "index_mail_reviews_on_author_id"
    t.index ["mail_conversation_id"], name: "index_mail_reviews_on_mail_conversation_id", unique: true
    t.index ["mailbox_id"], name: "index_mail_reviews_on_mailbox_id"
    t.index ["reviewer_id"], name: "index_mail_reviews_on_reviewer_id"
    t.check_constraint "num_nonnulls(mail_conversation_id, mailbox_id) = 1", name: "mail_reviews_one_place"
  end

  create_table "mail_signatures", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "user_id", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "user_id"], name: "index_mail_signatures_on_hub_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_mail_signatures_on_user_id"
  end

  create_table "mail_tasks", force: :cascade do |t|
    t.bigint "mail_conversation_id", null: false
    t.bigint "author_id"
    t.bigint "recording_id"
    t.bigint "personal_reminder_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_mail_tasks_on_author_id"
    t.index ["mail_conversation_id"], name: "index_mail_tasks_on_mail_conversation_id"
    t.index ["personal_reminder_id"], name: "index_mail_tasks_on_personal_reminder_id"
    t.index ["recording_id"], name: "index_mail_tasks_on_recording_id"
    t.check_constraint "num_nonnulls(recording_id, personal_reminder_id) = 1", name: "mail_tasks_one_task"
  end

  create_table "mail_templates", force: :cascade do |t|
    t.bigint "mailbox_id", null: false
    t.string "name", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["mailbox_id"], name: "index_mail_templates_on_mailbox_id"
  end

  create_table "mail_transfers", force: :cascade do |t|
    t.bigint "mail_conversation_id", null: false
    t.bigint "from_mailbox_id", null: false
    t.bigint "to_mailbox_id", null: false
    t.bigint "author_id"
    t.string "from_thread_id", null: false
    t.string "to_thread_id"
    t.string "status", default: "moving", null: false
    t.jsonb "carried", default: {}, null: false
    t.string "copies", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "started_at"
    t.index ["author_id"], name: "index_mail_transfers_on_author_id"
    t.index ["from_mailbox_id", "from_thread_id"], name: "index_mail_transfers_on_from_mailbox_id_and_from_thread_id"
    t.index ["from_mailbox_id"], name: "index_mail_transfers_on_from_mailbox_id"
    t.index ["mail_conversation_id"], name: "index_mail_transfers_on_mail_conversation_id"
    t.index ["to_mailbox_id", "to_thread_id"], name: "index_mail_transfers_on_to_mailbox_id_and_to_thread_id"
    t.index ["to_mailbox_id"], name: "index_mail_transfers_on_to_mailbox_id"
  end

  create_table "mailboxes", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "connected_by_id"
    t.string "email_address", null: false
    t.string "name", null: false
    t.string "color", null: false
    t.string "status", default: "pending", null: false
    t.integer "position", default: 0, null: false
    t.text "encrypted_refresh_token"
    t.string "history_id"
    t.datetime "synced_at"
    t.string "last_error"
    t.string "import_page_token"
    t.datetime "import_started_at"
    t.datetime "import_touched_at"
    t.datetime "import_finished_at"
    t.integer "import_total"
    t.integer "import_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "newsletters_label_id"
    t.bigint "owner_id"
    t.datetime "drafts_synced_at"
    t.datetime "invitations_read_at"
    t.datetime "paused_until"
    t.string "pending_threads", default: [], null: false, array: true
    t.index ["connected_by_id"], name: "index_mailboxes_on_connected_by_id"
    t.index ["email_address"], name: "index_mailboxes_on_email_address", unique: true
    t.index ["hub_id"], name: "index_mailboxes_on_hub_id"
    t.index ["owner_id", "hub_id"], name: "index_mailboxes_on_owner_id_and_hub_id", unique: true
  end

  create_table "marketplace_listings", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "member_id", null: false
    t.string "kind", null: false
    t.string "title", null: false
    t.integer "price_semos_cents"
    t.integer "donation_cents"
    t.string "unit"
    t.integer "stock"
    t.string "location_kind", default: "pickup", null: false
    t.string "location"
    t.string "status", default: "published", null: false
    t.datetime "published_at"
    t.datetime "validated_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "validated_by_id"
    t.bigint "withdrawn_by_id"
    t.datetime "withdrawn_at"
    t.text "withdrawal_reason"
    t.index ["hub_id", "status"], name: "index_marketplace_listings_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_marketplace_listings_on_hub_id"
    t.index ["member_id"], name: "index_marketplace_listings_on_member_id"
    t.index ["validated_by_id"], name: "index_marketplace_listings_on_validated_by_id"
    t.index ["withdrawn_by_id"], name: "index_marketplace_listings_on_withdrawn_by_id"
  end

  create_table "marketplace_moderators", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "member_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "member_id"], name: "index_marketplace_moderators_on_hub_id_and_member_id", unique: true
    t.index ["hub_id"], name: "index_marketplace_moderators_on_hub_id"
    t.index ["member_id"], name: "index_marketplace_moderators_on_member_id"
  end

  create_table "marketplace_orders", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "marketplace_listing_id", null: false
    t.bigint "buyer_id", null: false
    t.bigint "seller_id", null: false
    t.integer "quantity", default: 1, null: false
    t.string "payment_kind", null: false
    t.integer "amount_cents", null: false
    t.string "status", default: "requested", null: false
    t.text "message"
    t.text "seller_note"
    t.datetime "accepted_at"
    t.datetime "refused_at"
    t.datetime "received_at"
    t.datetime "cancelled_at"
    t.bigint "cancelled_by_id"
    t.bigint "semos_entry_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.date "starts_on"
    t.date "ends_on"
    t.index ["buyer_id"], name: "index_marketplace_orders_on_buyer_id"
    t.index ["cancelled_by_id"], name: "index_marketplace_orders_on_cancelled_by_id"
    t.index ["hub_id", "status"], name: "index_marketplace_orders_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_marketplace_orders_on_hub_id"
    t.index ["marketplace_listing_id", "starts_on"], name: "idx_on_marketplace_listing_id_starts_on_f84fbdec0c"
    t.index ["marketplace_listing_id"], name: "index_marketplace_orders_on_marketplace_listing_id"
    t.index ["seller_id"], name: "index_marketplace_orders_on_seller_id"
    t.index ["semos_entry_id"], name: "index_marketplace_orders_on_semos_entry_id"
    t.check_constraint "amount_cents > 0", name: "marketplace_orders_amount_positive"
    t.check_constraint "ends_on IS NULL OR starts_on IS NULL OR ends_on >= starts_on", name: "marketplace_orders_period_ordered"
    t.check_constraint "quantity > 0", name: "marketplace_orders_quantity_positive"
  end

  create_table "marketplace_rewards", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "member_id", null: false
    t.bigint "marketplace_listing_id", null: false
    t.integer "amount_cents", null: false
    t.string "status", default: "pending", null: false
    t.bigint "semos_entry_id"
    t.datetime "paid_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "status"], name: "index_marketplace_rewards_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_marketplace_rewards_on_hub_id"
    t.index ["marketplace_listing_id"], name: "index_marketplace_rewards_on_marketplace_listing_id", unique: true
    t.index ["member_id"], name: "index_marketplace_rewards_on_member_id"
    t.index ["semos_entry_id"], name: "index_marketplace_rewards_on_semos_entry_id"
    t.check_constraint "amount_cents > 0", name: "marketplace_rewards_amount_positive"
  end

  create_table "meeting_action_suggestions", force: :cascade do |t|
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.bigint "meeting_action_id"
    t.text "quote"
    t.datetime "resolved_at"
    t.bigint "resolved_by_id"
    t.bigint "schedule_entry_id", null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["meeting_action_id"], name: "index_meeting_action_suggestions_on_meeting_action_id"
    t.index ["resolved_by_id"], name: "index_meeting_action_suggestions_on_resolved_by_id"
    t.index ["schedule_entry_id", "status"], name: "idx_on_schedule_entry_id_status_862dc038ec"
  end

  create_table "meeting_actions", force: :cascade do |t|
    t.text "body", null: false
    t.bigint "carried_from_id"
    t.datetime "created_at", null: false
    t.bigint "created_by_id", null: false
    t.datetime "done_inline_at"
    t.bigint "owner_id"
    t.integer "position", default: 0, null: false
    t.bigint "schedule_entry_id", null: false
    t.bigint "todo_recording_id"
    t.datetime "updated_at", null: false
    t.datetime "abandoned_at"
    t.bigint "abandoned_by_id"
    t.index ["abandoned_by_id"], name: "index_meeting_actions_on_abandoned_by_id"
    t.index ["carried_from_id"], name: "index_meeting_actions_on_carried_from_id"
    t.index ["created_by_id"], name: "index_meeting_actions_on_created_by_id"
    t.index ["owner_id"], name: "index_meeting_actions_on_owner_id"
    t.index ["schedule_entry_id", "position"], name: "index_meeting_actions_on_schedule_entry_id_and_position"
    t.index ["todo_recording_id"], name: "index_meeting_actions_on_todo_recording_id"
  end

  create_table "meeting_decisions", force: :cascade do |t|
    t.bigint "schedule_entry_id", null: false
    t.bigint "created_by_id", null: false
    t.string "subject", null: false
    t.text "outcome"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "owner_id"
    t.bigint "pole_id"
    t.bigint "superseded_by_id"
    t.datetime "dismissed_at"
    t.text "minutes_line"
    t.index ["created_by_id"], name: "index_meeting_decisions_on_created_by_id"
    t.index ["owner_id"], name: "index_meeting_decisions_on_owner_id"
    t.index ["pole_id"], name: "index_meeting_decisions_on_pole_id"
    t.index ["schedule_entry_id", "position"], name: "index_meeting_decisions_on_schedule_entry_id_and_position"
    t.index ["schedule_entry_id"], name: "index_meeting_decisions_on_schedule_entry_id"
    t.index ["superseded_by_id"], name: "index_meeting_decisions_on_superseded_by_id"
  end

  create_table "meeting_notes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "schedule_entry_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["schedule_entry_id", "user_id"], name: "index_meeting_notes_uniqueness", unique: true
    t.index ["user_id"], name: "index_meeting_notes_on_user_id"
  end

  create_table "meeting_presences", force: :cascade do |t|
    t.datetime "attended_at"
    t.datetime "created_at", null: false
    t.datetime "last_seen_at", null: false
    t.bigint "schedule_entry_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["schedule_entry_id", "user_id"], name: "index_meeting_presences_uniqueness", unique: true
    t.index ["schedule_entry_id"], name: "index_meeting_presences_on_schedule_entry_id"
    t.index ["user_id"], name: "index_meeting_presences_on_user_id"
  end

  create_table "meeting_transcript_speakers", force: :cascade do |t|
    t.datetime "confirmed_at"
    t.bigint "contact_id"
    t.datetime "created_at", null: false
    t.jsonb "embedding"
    t.text "excerpt"
    t.string "label", null: false
    t.bigint "meeting_transcript_id", null: false
    t.integer "position", default: 0, null: false
    t.boolean "recognized", default: false, null: false
    t.float "similarity"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["contact_id"], name: "index_meeting_transcript_speakers_on_contact_id"
    t.index ["meeting_transcript_id", "label"], name: "index_transcript_speakers_on_transcript_and_label", unique: true
    t.index ["meeting_transcript_id", "position"], name: "index_transcript_speakers_on_transcript_and_position"
    t.index ["user_id"], name: "index_meeting_transcript_speakers_on_user_id"
    t.check_constraint "num_nonnulls(user_id, contact_id) <= 1", name: "transcript_speakers_une_seule_designation"
  end

  create_table "meeting_transcripts", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "created_by_id", null: false
    t.integer "duration_seconds"
    t.string "error_code"
    t.text "error_detail"
    t.jsonb "lines", default: [], null: false
    t.integer "processing_seconds"
    t.datetime "processing_started_at"
    t.bigint "schedule_entry_id", null: false
    t.string "source", default: "server", null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.jsonb "work", default: {}, null: false
    t.index ["created_by_id"], name: "index_meeting_transcripts_on_created_by_id"
    t.index ["schedule_entry_id"], name: "index_meeting_transcripts_on_schedule_entry_id", unique: true
  end

  create_table "meeting_type_links", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "label", null: false
    t.bigint "meeting_type_id", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.string "url", null: false
    t.index ["meeting_type_id", "position"], name: "index_meeting_type_links_on_meeting_type_id_and_position"
  end

  create_table "meeting_types", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.bigint "hub_id", null: false
    t.string "name", null: false
    t.boolean "organizer_reminder_enabled", default: false, null: false
    t.boolean "topics_call_enabled", default: false, null: false
    t.datetime "updated_at", null: false
    t.boolean "tasks_reminder_enabled", default: false, null: false
    t.index ["hub_id", "name"], name: "index_meeting_types_on_hub_id_and_name", unique: true
    t.index ["hub_id"], name: "index_meeting_types_on_hub_id"
  end

  create_table "member_badges", force: :cascade do |t|
    t.bigint "member_id", null: false
    t.string "key", null: false
    t.datetime "awarded_at", null: false
    t.bigint "awarded_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["awarded_by_id"], name: "index_member_badges_on_awarded_by_id"
    t.index ["member_id", "key"], name: "index_member_badges_on_member_id_and_key", unique: true
    t.index ["member_id"], name: "index_member_badges_on_member_id"
  end

  create_table "member_emails", force: :cascade do |t|
    t.datetime "confirmed_at"
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.bigint "member_id", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_member_emails_on_email", unique: true
    t.index ["member_id"], name: "index_member_emails_on_member_id"
  end

  create_table "member_enrollments", force: :cascade do |t|
    t.datetime "conversion_invited_at"
    t.datetime "conversion_value_sent_at"
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.date "joined_on"
    t.date "left_on"
    t.bigint "member_id", null: false
    t.string "membership_type", default: "adherent", null: false
    t.string "status", default: "active", null: false
    t.bigint "structure_id", null: false
    t.datetime "updated_at", null: false
    t.string "leave_reason"
    t.index ["hub_id"], name: "index_member_enrollments_on_hub_id"
    t.index ["member_id", "hub_id"], name: "index_member_enrollments_uniqueness", unique: true
    t.index ["member_id"], name: "index_member_enrollments_on_member_id"
    t.index ["structure_id"], name: "index_member_enrollments_on_structure_id"
    t.check_constraint "leave_reason IS NULL OR (leave_reason::text = ANY (ARRAY['demission'::character varying::text, 'reputee_demission'::character varying::text, 'exclusion'::character varying::text, 'deces'::character varying::text]))", name: "member_enrollments_leave_reason_known"
  end

  create_table "members", force: :cascade do |t|
    t.text "bio", default: "", null: false
    t.string "city", default: "", null: false
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.jsonb "expertise", default: [], null: false
    t.datetime "last_seen_at"
    t.decimal "latitude", precision: 10, scale: 6
    t.string "linkedin_url", default: "", null: false
    t.string "locale", default: "fr", null: false
    t.decimal "longitude", precision: 10, scale: 6
    t.string "name"
    t.string "phone", default: "", null: false
    t.jsonb "plant_table_columns", default: [], null: false
    t.boolean "portal_enabled", default: false, null: false
    t.datetime "portal_enabled_at"
    t.datetime "updated_at", null: false
    t.boolean "visible_in_directory", default: false, null: false
    t.string "accueil", default: "membre", null: false
    t.text "address", default: "", null: false
    t.boolean "internship_available", default: false, null: false
    t.datetime "internship_available_since"
    t.datetime "directory_invite_snoozed_at"
    t.boolean "hide_from_heroes", default: false, null: false
    t.datetime "welcome_met_at"
    t.bigint "welcome_met_by_id"
    t.text "week_intention"
    t.date "week_intention_on"
    t.boolean "heroes_weekly_email", default: true, null: false
    t.jsonb "hero_profile", default: {}, null: false
    t.boolean "hero_alerts", default: false, null: false
    t.string "card_plant", default: "pommier", null: false
    t.string "card_fruit", default: "plum", null: false
    t.string "card_phrase", limit: 90
    t.boolean "card_show_stamps", default: true, null: false
    t.boolean "card_show_semos", default: false, null: false
    t.string "password_digest"
    t.index ["email"], name: "index_members_on_email", unique: true
    t.index ["welcome_met_by_id"], name: "index_members_on_welcome_met_by_id"
    t.check_constraint "accueil::text = ANY (ARRAY['membre'::character varying::text, 'travail'::character varying::text])", name: "members_accueil_connu"
  end

  create_table "membership_applications", force: :cascade do |t|
    t.integer "amount_cents", null: false
    t.datetime "completed_at"
    t.datetime "consented_at"
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.bigint "hub_id", null: false
    t.string "level", default: "graine", null: false
    t.bigint "member_enrollment_id"
    t.bigint "membership_fee_id"
    t.string "name", null: false
    t.string "status", default: "pending", null: false
    t.bigint "structure_id", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "status"], name: "index_membership_applications_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_membership_applications_on_hub_id"
    t.index ["member_enrollment_id"], name: "index_membership_applications_on_member_enrollment_id"
    t.index ["membership_fee_id"], name: "index_membership_applications_on_membership_fee_id"
    t.index ["structure_id"], name: "index_membership_applications_on_structure_id"
  end

  create_table "membership_fee_rates", force: :cascade do |t|
    t.bigint "amount_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.string "membership_type", null: false
    t.bigint "structure_id", null: false
    t.datetime "updated_at", null: false
    t.date "valid_from", null: false
    t.date "valid_until"
    t.index ["hub_id", "membership_type", "valid_from"], name: "idx_on_hub_id_membership_type_valid_from_bf019137df"
    t.index ["hub_id"], name: "index_membership_fee_rates_on_hub_id"
    t.index ["structure_id"], name: "index_membership_fee_rates_on_structure_id"
  end

  create_table "membership_fees", force: :cascade do |t|
    t.bigint "amount_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.date "ends_on", null: false
    t.bigint "hub_id", null: false
    t.bigint "member_enrollment_id", null: false
    t.datetime "paid_at"
    t.bigint "participant_id"
    t.datetime "requested_at"
    t.string "source", null: false
    t.date "starts_on", null: false
    t.string "status", default: "pending", null: false
    t.bigint "structure_id", null: false
    t.datetime "updated_at", null: false
    t.datetime "reminded_at"
    t.index ["hub_id", "status"], name: "index_membership_fees_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_membership_fees_on_hub_id"
    t.index ["member_enrollment_id", "status"], name: "index_membership_fees_on_member_enrollment_id_and_status"
    t.index ["member_enrollment_id"], name: "index_membership_fees_on_member_enrollment_id"
    t.index ["participant_id"], name: "index_membership_fees_on_participant_id"
    t.index ["structure_id"], name: "index_membership_fees_on_structure_id"
  end

  create_table "membership_type_changes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "effective_on", null: false
    t.bigint "member_enrollment_id", null: false
    t.string "membership_type", null: false
    t.datetime "updated_at", null: false
    t.index ["member_enrollment_id", "effective_on"], name: "idx_on_member_enrollment_id_effective_on_36c3d8a24e"
    t.index ["member_enrollment_id"], name: "index_membership_type_changes_on_member_enrollment_id"
  end

  create_table "memberships", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.string "role", default: "member", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.string "projects_access", default: "all", null: false
    t.index ["hub_id"], name: "index_memberships_on_hub_id"
    t.index ["user_id", "hub_id"], name: "index_memberships_on_user_id_and_hub_id", unique: true
    t.index ["user_id"], name: "index_memberships_on_user_id"
    t.check_constraint "projects_access::text = ANY (ARRAY['own'::character varying::text, 'all'::character varying::text])", name: "memberships_projects_access_check"
  end

  create_table "mentions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "mentionable_id", null: false
    t.string "mentionable_type", null: false
    t.bigint "mentioned_user_id", null: false
    t.bigint "mentioner_id", null: false
    t.datetime "updated_at", null: false
    t.index ["mentionable_type", "mentionable_id"], name: "index_mentions_on_mentionable"
    t.index ["mentioned_user_id"], name: "index_mentions_on_mentioned_user_id"
    t.index ["mentioner_id"], name: "index_mentions_on_mentioner_id"
  end

  create_table "message_boards", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "message_categories", force: :cascade do |t|
    t.bigint "bucket_id", null: false
    t.datetime "created_at", null: false
    t.string "emoji"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.string "bucket_type", default: "Project", null: false
    t.index ["bucket_id"], name: "index_message_categories_on_bucket_id"
    t.index ["bucket_type", "bucket_id", "name"], name: "index_message_categories_on_bucket_and_name", unique: true
  end

  create_table "message_group_grants", force: :cascade do |t|
    t.bigint "recording_id", null: false
    t.bigint "group_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["group_id"], name: "index_message_group_grants_on_group_id"
    t.index ["recording_id", "group_id"], name: "index_message_group_grants_uniqueness", unique: true
    t.index ["recording_id"], name: "index_message_group_grants_on_recording_id"
  end

  create_table "messages", force: :cascade do |t|
    t.string "category"
    t.datetime "created_at", null: false
    t.datetime "members_emailed_at"
    t.bigint "message_category_id"
    t.datetime "pinned_at"
    t.datetime "updated_at", null: false
    t.index ["message_category_id"], name: "index_messages_on_message_category_id"
  end

  create_table "methodology_items", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "data", default: {}, null: false
    t.string "node_key", null: false
    t.text "notes"
    t.string "status", default: "todo", null: false
    t.datetime "updated_at", null: false
  end

  create_table "mileage_claims", force: :cascade do |t|
    t.integer "amount_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "decided_at"
    t.bigint "decided_by_id"
    t.text "decision_reason"
    t.bigint "expense_id"
    t.bigint "hub_id", null: false
    t.text "journey"
    t.decimal "kilometers", precision: 8, scale: 1, null: false
    t.date "paid_on"
    t.string "period", default: "", null: false
    t.integer "rate_cents", null: false
    t.integer "sequence_number", null: false
    t.string "status", default: "submitted", null: false
    t.bigint "structure_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.string "external_requester_name"
    t.string "external_requester_email"
    t.index ["decided_by_id"], name: "index_mileage_claims_on_decided_by_id"
    t.index ["expense_id"], name: "index_mileage_claims_on_expense_id"
    t.index ["hub_id", "sequence_number"], name: "index_mileage_claims_on_hub_id_and_sequence_number", unique: true
    t.index ["hub_id", "status"], name: "index_mileage_claims_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_mileage_claims_on_hub_id"
    t.index ["structure_id"], name: "index_mileage_claims_on_structure_id"
    t.index ["user_id"], name: "index_mileage_claims_on_user_id"
    t.check_constraint "user_id IS NOT NULL OR external_requester_name IS NOT NULL", name: "mileage_claims_a_un_demandeur"
  end

  create_table "mission_assignments", force: :cascade do |t|
    t.bigint "mission_id", null: false
    t.bigint "member_id", null: false
    t.bigint "assigned_by_id"
    t.string "status", default: "pending", null: false
    t.datetime "engagement_accepted_at"
    t.date "started_on"
    t.datetime "ended_at"
    t.text "end_reason"
    t.text "handover_note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "end_kind"
    t.bigint "ended_by_id"
    t.date "paused_until"
    t.datetime "renewed_at"
    t.datetime "renewal_asked_at"
    t.datetime "inactivity_notified_at"
    t.bigint "mentor_id"
    t.index ["assigned_by_id"], name: "index_mission_assignments_on_assigned_by_id"
    t.index ["ended_by_id"], name: "index_mission_assignments_on_ended_by_id"
    t.index ["member_id"], name: "index_mission_assignments_on_member_id"
    t.index ["mentor_id"], name: "index_mission_assignments_on_mentor_id"
    t.index ["mission_id", "member_id"], name: "index_mission_assignments_one_live_per_member", unique: true, where: "((status)::text <> 'ended'::text)"
    t.index ["mission_id"], name: "index_mission_assignments_on_mission_id"
  end

  create_table "mission_indicators", force: :cascade do |t|
    t.bigint "mission_id", null: false
    t.string "name", null: false
    t.string "unit"
    t.decimal "target", precision: 12, scale: 2
    t.decimal "value", precision: 12, scale: 2, default: "0.0", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["mission_id"], name: "index_mission_indicators_on_mission_id"
  end

  create_table "mission_interests", force: :cascade do |t|
    t.bigint "mission_id", null: false
    t.bigint "member_id", null: false
    t.text "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_mission_interests_on_member_id"
    t.index ["mission_id", "member_id"], name: "index_mission_interests_on_mission_id_and_member_id", unique: true
    t.index ["mission_id"], name: "index_mission_interests_on_mission_id"
  end

  create_table "mission_outcomes", force: :cascade do |t|
    t.bigint "mission_id", null: false
    t.string "title", null: false
    t.integer "position", default: 0, null: false
    t.datetime "achieved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["mission_id"], name: "index_mission_outcomes_on_mission_id"
  end

  create_table "mission_photos", force: :cascade do |t|
    t.bigint "mission_id", null: false
    t.string "caption"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["mission_id"], name: "index_mission_photos_on_mission_id"
  end

  create_table "mission_thanks", force: :cascade do |t|
    t.bigint "mission_id", null: false
    t.bigint "from_member_id", null: false
    t.bigint "to_member_id", null: false
    t.string "note", limit: 280
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["from_member_id"], name: "index_mission_thanks_on_from_member_id"
    t.index ["mission_id"], name: "index_mission_thanks_on_mission_id"
    t.index ["to_member_id"], name: "index_mission_thanks_on_to_member_id"
  end

  create_table "mission_updates", force: :cascade do |t|
    t.bigint "mission_id", null: false
    t.bigint "author_id"
    t.date "month", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_mission_updates_on_author_id"
    t.index ["mission_id", "created_at"], name: "index_mission_updates_on_mission_id_and_created_at"
    t.index ["mission_id"], name: "index_mission_updates_on_mission_id"
  end

  create_table "mission_votes", force: :cascade do |t|
    t.bigint "mission_id", null: false
    t.bigint "member_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_mission_votes_on_member_id"
    t.index ["mission_id", "member_id"], name: "index_mission_votes_on_mission_id_and_member_id", unique: true
    t.index ["mission_id"], name: "index_mission_votes_on_mission_id"
  end

  create_table "missions", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.string "title", null: false
    t.string "status", default: "open", null: false
    t.string "duration_kind", default: "one_off", null: false
    t.date "starts_on"
    t.date "ends_on"
    t.integer "places", default: 1, null: false
    t.decimal "hours_envelope", precision: 7, scale: 2
    t.string "category"
    t.string "location_kind", default: "on_site", null: false
    t.string "location"
    t.boolean "first_step", default: false, null: false
    t.bigint "referent_id"
    t.bigint "created_by_id"
    t.datetime "published_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "project_id"
    t.text "decision_note"
    t.datetime "alerted_at"
    t.datetime "proposed_at"
    t.string "crest_status"
    t.string "crest_task_id"
    t.integer "crest_attempts", default: 0, null: false
    t.text "crest_error"
    t.bigint "envelope_raised_by_id"
    t.decimal "envelope_before_raise", precision: 7, scale: 2
    t.index ["created_by_id"], name: "index_missions_on_created_by_id"
    t.index ["envelope_raised_by_id"], name: "index_missions_on_envelope_raised_by_id"
    t.index ["hub_id", "status"], name: "index_missions_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_missions_on_hub_id"
    t.index ["project_id"], name: "index_missions_on_project_id"
    t.index ["referent_id"], name: "index_missions_on_referent_id"
  end

  create_table "mutes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "muted_id", null: false
    t.bigint "muter_id", null: false
    t.datetime "updated_at", null: false
    t.index ["muted_id"], name: "index_mutes_on_muted_id"
    t.index ["muter_id", "muted_id"], name: "index_mutes_on_muter_id_and_muted_id", unique: true
    t.index ["muter_id"], name: "index_mutes_on_muter_id"
  end

  create_table "needle_updates", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "note"
    t.bigint "person_id", null: false
    t.bigint "project_id", null: false
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_needle_updates_on_person_id"
    t.index ["project_id"], name: "index_needle_updates_on_project_id"
  end

  create_table "notes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.integer "position", default: 0, null: false
    t.string "title"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["hub_id", "user_id", "position"], name: "index_notes_on_hub_id_and_user_id_and_position"
    t.index ["hub_id"], name: "index_notes_on_hub_id"
    t.index ["user_id"], name: "index_notes_on_user_id"
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "actor_id"
    t.datetime "created_at", null: false
    t.bigint "hub_id"
    t.string "kind", null: false
    t.datetime "read_at"
    t.bigint "recipient_id", null: false
    t.bigint "recording_id"
    t.datetime "updated_at", null: false
    t.bigint "mail_conversation_id"
    t.bigint "mail_review_id"
    t.index ["actor_id"], name: "index_notifications_on_actor_id"
    t.index ["hub_id"], name: "index_notifications_on_hub_id"
    t.index ["mail_conversation_id"], name: "index_notifications_on_mail_conversation_id"
    t.index ["mail_review_id"], name: "index_notifications_on_mail_review_id"
    t.index ["recipient_id", "read_at"], name: "index_notifications_on_recipient_id_and_read_at"
    t.index ["recipient_id"], name: "index_notifications_on_recipient_id"
    t.index ["recording_id"], name: "index_notifications_on_recording_id"
  end

  create_table "nova_sharing_rules", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "project_id", null: false
    t.bigint "shared_by_id"
    t.datetime "updated_at", null: false
    t.index ["project_id"], name: "index_nova_sharing_rules_on_project_id", unique: true
    t.index ["shared_by_id"], name: "index_nova_sharing_rules_on_shared_by_id"
  end

  create_table "nova_skill_repos", force: :cascade do |t|
    t.string "access_token"
    t.datetime "created_at", null: false
    t.boolean "enabled", default: true, null: false
    t.bigint "hub_id"
    t.string "repo_url", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id"], name: "index_nova_skill_repos_on_hub_id"
  end

  create_table "nova_skills", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "enabled", default: true, null: false
    t.bigint "hub_id"
    t.string "kind", default: "savoir", null: false
    t.bigint "meeting_type_id"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "usage"
    t.boolean "pending", default: false, null: false
    t.bigint "proposed_by_id"
    t.index ["hub_id", "kind", "meeting_type_id"], name: "index_nova_skills_on_hub_kind_meeting_type"
    t.index ["hub_id"], name: "index_nova_skills_on_hub_id"
    t.index ["meeting_type_id"], name: "index_nova_skills_on_meeting_type_id"
    t.index ["proposed_by_id"], name: "index_nova_skills_on_proposed_by_id"
  end

  create_table "nova_usage_events", force: :cascade do |t|
    t.integer "cache_creation_input_tokens", default: 0, null: false
    t.integer "cache_read_input_tokens", default: 0, null: false
    t.decimal "cost_usd", precision: 14, scale: 8, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.integer "input_tokens", default: 0, null: false
    t.string "model", null: false
    t.integer "output_tokens", default: 0, null: false
    t.bigint "ping_conversation_id"
    t.bigint "project_id"
    t.string "task"
    t.integer "turns", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.integer "web_search_requests", default: 0, null: false
    t.index ["hub_id", "created_at"], name: "index_nova_usage_events_on_hub_id_and_created_at"
    t.index ["hub_id"], name: "index_nova_usage_events_on_hub_id"
    t.index ["ping_conversation_id"], name: "index_nova_usage_events_on_ping_conversation_id"
    t.index ["project_id"], name: "index_nova_usage_events_on_project_id"
    t.index ["task", "created_at"], name: "index_nova_usage_events_on_task_and_created_at"
    t.index ["user_id"], name: "index_nova_usage_events_on_user_id"
  end

  create_table "nursery_cart_items", force: :cascade do |t|
    t.bigint "cart_id", null: false
    t.datetime "created_at", null: false
    t.integer "quantity", default: 1, null: false
    t.bigint "stock_batch_id", null: false
    t.datetime "updated_at", null: false
    t.index ["cart_id", "stock_batch_id"], name: "index_nursery_cart_items_on_cart_id_and_stock_batch_id", unique: true
    t.index ["cart_id"], name: "index_nursery_cart_items_on_cart_id"
    t.index ["stock_batch_id"], name: "index_nursery_cart_items_on_stock_batch_id"
  end

  create_table "nursery_carts", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "member_id", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_nursery_carts_on_member_id", unique: true
  end

  create_table "nursery_containers", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description", default: "", null: false
    t.bigint "hub_id", null: false
    t.string "name", null: false
    t.string "short_name", default: "", null: false
    t.integer "sort_order", default: 0, null: false
    t.datetime "updated_at", null: false
    t.decimal "volume_liters", precision: 8, scale: 2
    t.index ["hub_id"], name: "index_nursery_containers_on_hub_id"
  end

  create_table "nursery_order_lines", force: :cascade do |t|
    t.string "container_name", default: "", null: false
    t.datetime "created_at", null: false
    t.bigint "order_id", null: false
    t.boolean "pay_in_semos", default: false, null: false
    t.integer "quantity", default: 1, null: false
    t.integer "reserved_quantity", default: 0, null: false
    t.bigint "site_id", null: false
    t.string "site_name", default: "", null: false
    t.string "species_name", default: "", null: false
    t.bigint "stock_batch_id", null: false
    t.integer "total_cents", default: 0, null: false
    t.integer "total_semos", default: 0, null: false
    t.integer "unit_price_cents", default: 0, null: false
    t.integer "unit_price_semos", default: 0, null: false
    t.datetime "updated_at", null: false
    t.string "variety_name", default: "", null: false
    t.index ["order_id"], name: "index_nursery_order_lines_on_order_id"
    t.index ["site_id"], name: "index_nursery_order_lines_on_site_id"
    t.index ["stock_batch_id"], name: "index_nursery_order_lines_on_stock_batch_id"
  end

  create_table "nursery_orders", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "customer_email", default: "", null: false
    t.string "customer_name", default: "", null: false
    t.string "customer_phone", default: "", null: false
    t.date "desired_pickup_on"
    t.bigint "hub_id", null: false
    t.boolean "is_member", default: false, null: false
    t.bigint "member_id"
    t.text "notes", default: "", null: false
    t.string "order_number", null: false
    t.datetime "picked_up_at"
    t.bigint "pickup_site_id"
    t.datetime "prepared_at"
    t.string "price_level", default: "standard", null: false
    t.datetime "ready_at"
    t.string "status", default: "new", null: false
    t.integer "subtotal_cents", default: 0, null: false
    t.integer "subtotal_semos", default: 0, null: false
    t.integer "total_cents", default: 0, null: false
    t.integer "total_semos", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "order_number"], name: "index_nursery_orders_on_hub_id_and_order_number", unique: true
    t.index ["hub_id", "status"], name: "index_nursery_orders_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_nursery_orders_on_hub_id"
    t.index ["member_id"], name: "index_nursery_orders_on_member_id"
    t.index ["pickup_site_id"], name: "index_nursery_orders_on_pickup_site_id"
  end

  create_table "nursery_plant_lists", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.string "name", null: false
    t.date "published_on", null: false
    t.string "contact_email", null: false
    t.bigint "contact_member_id"
    t.jsonb "sections", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_member_id"], name: "index_nursery_plant_lists_on_contact_member_id"
    t.index ["hub_id"], name: "index_nursery_plant_lists_on_hub_id"
  end

  create_table "nursery_sites", force: :cascade do |t|
    t.string "address", default: "", null: false
    t.string "city", default: "", null: false
    t.string "contact_email", default: "", null: false
    t.string "contact_name", default: "", null: false
    t.string "contact_phone", default: "", null: false
    t.string "country", default: "", null: false
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.string "integration", default: "platform", null: false
    t.boolean "is_pickup_point", default: true, null: false
    t.decimal "latitude", precision: 10, scale: 6
    t.decimal "longitude", precision: 10, scale: 6
    t.string "name", null: false
    t.string "nursery_type", default: "semisto", null: false
    t.string "postal_code", default: "", null: false
    t.jsonb "specialties", default: [], null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id"], name: "index_nursery_sites_on_hub_id"
  end

  create_table "nursery_stock_batches", force: :cascade do |t|
    t.boolean "accepts_semos", default: false, null: false
    t.string "availability_label", default: "", null: false
    t.integer "available_quantity", default: 0, null: false
    t.bigint "container_id"
    t.datetime "created_at", null: false
    t.datetime "deleted_at"
    t.date "expected_availability_on"
    t.string "growth_stage", default: "young", null: false
    t.text "notes", default: "", null: false
    t.string "origin", default: "", null: false
    t.integer "price_cents"
    t.integer "price_semos"
    t.integer "quantity", default: 0, null: false
    t.integer "reserved_quantity", default: 0, null: false
    t.bigint "site_id", null: false
    t.date "sowing_date"
    t.bigint "species_id", null: false
    t.string "status", default: "available", null: false
    t.datetime "updated_at", null: false
    t.bigint "variety_id"
    t.index ["container_id"], name: "index_nursery_stock_batches_on_container_id"
    t.index ["deleted_at"], name: "index_nursery_stock_batches_on_deleted_at"
    t.index ["site_id"], name: "index_nursery_stock_batches_on_site_id"
    t.index ["species_id"], name: "index_nursery_stock_batches_on_species_id"
    t.index ["status"], name: "index_nursery_stock_batches_on_status"
    t.index ["variety_id"], name: "index_nursery_stock_batches_on_variety_id"
  end

  create_table "oauth_authorization_codes", force: :cascade do |t|
    t.text "client_id", null: false
    t.string "client_name"
    t.string "code_challenge", null: false
    t.string "code_digest", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.bigint "hub_id", null: false
    t.text "redirect_uri", null: false
    t.datetime "updated_at", null: false
    t.datetime "used_at"
    t.bigint "user_id", null: false
    t.index ["code_digest"], name: "index_oauth_authorization_codes_on_code_digest", unique: true
    t.index ["hub_id"], name: "index_oauth_authorization_codes_on_hub_id"
    t.index ["user_id"], name: "index_oauth_authorization_codes_on_user_id"
  end

  create_table "observation_notes", force: :cascade do |t|
    t.text "body"
    t.datetime "captured_at"
    t.datetime "created_at", null: false
    t.decimal "latitude", precision: 10, scale: 6
    t.decimal "longitude", precision: 10, scale: 6
    t.datetime "updated_at", null: false
  end

  create_table "palette_items", force: :cascade do |t|
    t.string "common_name"
    t.string "conditioning"
    t.datetime "created_at", null: false
    t.string "external_variety_id"
    t.string "first_year_watering"
    t.integer "harvest_months", default: [], null: false, array: true
    t.string "lead_time"
    t.string "name", null: false
    t.text "notes"
    t.string "planting_period"
    t.string "productivity"
    t.text "products"
    t.string "protection"
    t.string "pruning"
    t.integer "quantity", default: 1, null: false
    t.string "recurring_care"
    t.string "soil_preparation"
    t.bigint "species_id"
    t.string "status", default: "proposed", null: false
    t.string "strata", null: false
    t.string "supplier"
    t.decimal "target_density", precision: 6, scale: 2
    t.integer "unit_price_cents", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "variety_id"
    t.index ["species_id"], name: "index_palette_items_on_species_id"
    t.index ["variety_id"], name: "index_palette_items_on_variety_id"
  end

  create_table "palettes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "participant_categories", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "deposit_cents", default: 0, null: false
    t.string "label", null: false
    t.integer "position"
    t.integer "price_cents", default: 0, null: false
    t.integer "quota"
    t.datetime "updated_at", null: false
  end

  create_table "participant_lists", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "registration_token"
    t.datetime "updated_at", null: false
    t.index ["registration_token"], name: "index_participant_lists_on_registration_token", unique: true
  end

  create_table "participants", force: :cascade do |t|
    t.string "carpooling", default: "none", null: false
    t.bigint "companion_of_participant_id"
    t.bigint "contact_id", null: false
    t.datetime "created_at", null: false
    t.string "departure_city", default: "", null: false
    t.string "departure_country", default: "", null: false
    t.string "departure_postal_code", default: "", null: false
    t.integer "discount_cents", default: 0, null: false
    t.jsonb "form_data", default: {}, null: false
    t.boolean "membership_opt_in", default: false, null: false
    t.boolean "newsletter_opt_in", default: false, null: false
    t.boolean "pack_seat", default: false, null: false
    t.bigint "participant_category_id"
    t.boolean "photo_consent", default: false, null: false
    t.bigint "promo_code_id"
    t.text "remarks", default: "", null: false
    t.string "source", default: "manual", null: false
    t.string "status", default: "registered", null: false
    t.datetime "terms_accepted_at"
    t.datetime "updated_at", null: false
    t.string "registration_question", default: "", null: false
    t.text "registration_answer", default: "", null: false
    t.string "referral_channels", array: true
    t.string "referral_other", default: "", null: false
    t.index ["companion_of_participant_id"], name: "index_participants_on_companion_of_participant_id"
    t.index ["contact_id"], name: "index_participants_on_contact_id"
    t.index ["participant_category_id"], name: "index_participants_on_participant_category_id"
    t.index ["promo_code_id"], name: "index_participants_on_promo_code_id"
  end

  create_table "patch_items", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "palette_item_id", null: false
    t.integer "quantity", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["palette_item_id"], name: "index_patch_items_on_palette_item_id"
  end

  create_table "patches", force: :cascade do |t|
    t.string "color", default: "#5b5781", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.string "state", default: "sketch", null: false
    t.datetime "updated_at", null: false
    t.jsonb "vertices", default: [], null: false
  end

  create_table "payment_installments", force: :cascade do |t|
    t.integer "amount_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.date "due_on"
    t.string "label"
    t.bigint "payment_plan_id", null: false
    t.datetime "updated_at", null: false
    t.integer "position", default: 0, null: false
    t.bigint "payment_id"
    t.datetime "marked_paid_at"
    t.string "debit_status"
    t.integer "debit_attempts", default: 0, null: false
    t.date "debit_last_attempt_on"
    t.string "debit_failure_reason"
    t.datetime "coordination_alerted_at"
    t.index ["payment_id"], name: "index_payment_installments_on_payment_id"
    t.index ["payment_plan_id"], name: "index_payment_installments_on_payment_plan_id"
  end

  create_table "payment_plans", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "participant_id", null: false
    t.datetime "updated_at", null: false
    t.boolean "self_service", default: false, null: false
    t.datetime "commitment_accepted_at"
    t.string "stripe_customer_id"
    t.string "stripe_payment_method_id"
    t.string "stripe_payment_method_type"
    t.string "payment_method_label"
    t.index ["participant_id"], name: "index_payment_plans_on_participant_id"
  end

  create_table "payments", force: :cascade do |t|
    t.integer "amount_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.string "kind"
    t.datetime "paid_at"
    t.bigint "participant_id"
    t.string "pay_token"
    t.bigint "payable_id"
    t.string "payable_type"
    t.string "reference"
    t.datetime "refunded_at"
    t.string "status", default: "pending", null: false
    t.string "stripe_checkout_session_id"
    t.string "stripe_payment_intent_id"
    t.string "stripe_refund_id"
    t.datetime "updated_at", null: false
    t.string "payment_method"
    t.index ["participant_id"], name: "index_payments_on_participant_id"
    t.index ["pay_token"], name: "index_payments_on_pay_token", unique: true
    t.index ["payable_type", "payable_id"], name: "index_payments_on_payable"
    t.index ["stripe_checkout_session_id"], name: "index_payments_on_stripe_checkout_session_id"
    t.index ["stripe_payment_intent_id"], name: "index_payments_on_stripe_payment_intent_id", unique: true
  end

  create_table "personal_reminders", force: :cascade do |t|
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.date "due_on"
    t.bigint "hub_id", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["hub_id"], name: "index_personal_reminders_on_hub_id"
    t.index ["user_id", "hub_id", "completed_at"], name: "index_personal_reminders_on_owner_and_state"
    t.index ["user_id"], name: "index_personal_reminders_on_user_id"
  end

  create_table "phase_transitions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "from_phase"
    t.text "note"
    t.string "to_phase", null: false
    t.datetime "updated_at", null: false
  end

  create_table "piece_sequences", force: :cascade do |t|
    t.bigint "structure_id", null: false
    t.string "kind", null: false
    t.integer "year", null: false
    t.integer "last_number", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["structure_id", "kind", "year"], name: "index_piece_sequences_on_structure_id_and_kind_and_year", unique: true
    t.index ["structure_id"], name: "index_piece_sequences_on_structure_id"
    t.check_constraint "kind::text = ANY (ARRAY['expense'::character varying::text, 'revenue'::character varying::text])", name: "piece_sequences_kind_known"
  end

  create_table "ping_conversations", force: :cascade do |t|
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.string "name"
    t.datetime "updated_at", null: false
    t.index ["hub_id"], name: "index_ping_conversations_on_hub_id"
  end

  create_table "ping_messages", force: :cascade do |t|
    t.boolean "also_in_channel", default: true, null: false
    t.text "body"
    t.datetime "created_at", null: false
    t.bigint "creator_id", null: false
    t.datetime "last_thread_reply_at"
    t.bigint "link_preview_id"
    t.boolean "link_preview_masque", default: false, null: false
    t.bigint "ping_conversation_id", null: false
    t.bigint "reply_to_id"
    t.bigint "thread_parent_id"
    t.integer "thread_replies_count", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["creator_id"], name: "index_ping_messages_on_creator_id"
    t.index ["link_preview_id"], name: "index_ping_messages_on_link_preview_id"
    t.index ["ping_conversation_id"], name: "index_ping_messages_on_ping_conversation_id"
    t.index ["reply_to_id"], name: "index_ping_messages_on_reply_to_id"
    t.index ["thread_parent_id"], name: "index_ping_messages_on_thread_parent_id"
  end

  create_table "ping_participants", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "last_read_at"
    t.bigint "ping_conversation_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["ping_conversation_id", "user_id"], name: "idx_ping_participants_unique", unique: true
    t.index ["ping_conversation_id"], name: "index_ping_participants_on_ping_conversation_id"
    t.index ["user_id"], name: "index_ping_participants_on_user_id"
  end

  create_table "plan_publications", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "design_project_id", null: false
    t.bigint "design_version_id", null: false
    t.jsonb "previous_slugs", default: [], null: false
    t.datetime "published_at"
    t.jsonb "settings", default: {}, null: false
    t.string "slug", null: false
    t.datetime "unpublished_at"
    t.datetime "updated_at", null: false
    t.index ["design_project_id"], name: "index_plan_publications_one_active_per_design", unique: true, where: "(unpublished_at IS NULL)"
    t.index ["design_version_id"], name: "index_plan_publications_on_design_version_id"
    t.index ["previous_slugs"], name: "index_plan_publications_on_previous_slugs", using: :gin
    t.index ["slug"], name: "index_plan_publications_on_slug", unique: true
  end

  create_table "plant_comments", force: :cascade do |t|
    t.text "body"
    t.datetime "created_at", null: false
    t.bigint "member_id", null: false
    t.bigint "target_id", null: false
    t.string "target_type", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_plant_comments_on_member_id"
    t.index ["target_type", "target_id"], name: "index_plant_comments_on_target"
  end

  create_table "plant_common_names", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "language", default: "fr", null: false
    t.string "name", null: false
    t.bigint "target_id", null: false
    t.string "target_type", null: false
    t.datetime "updated_at", null: false
    t.index ["target_type", "target_id"], name: "index_plant_common_names_on_target_type_and_target_id"
  end

  create_table "plant_contributors", force: :cascade do |t|
    t.string "avatar_url", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "joined_at", null: false
    t.string "lab_id"
    t.string "name", null: false
    t.datetime "updated_at", null: false
  end

  create_table "plant_documentation_batches", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "requested_by_id"
    t.string "scope_kind", null: false
    t.string "scope_label", default: "", null: false
    t.integer "total", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["requested_by_id"], name: "index_plant_documentation_batches_on_requested_by_id"
  end

  create_table "plant_documentations", force: :cascade do |t|
    t.bigint "batch_id"
    t.datetime "created_at", null: false
    t.text "error"
    t.datetime "finished_at"
    t.bigint "requested_by_id"
    t.jsonb "sources", default: [], null: false
    t.bigint "species_id", null: false
    t.datetime "started_at"
    t.string "status", default: "queued", null: false
    t.integer "suggestions_count", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["batch_id"], name: "index_plant_documentations_on_batch_id"
    t.index ["requested_by_id"], name: "index_plant_documentations_on_requested_by_id"
    t.index ["species_id", "created_at"], name: "index_plant_documentations_on_species_id_and_created_at"
    t.index ["species_id"], name: "index_plant_documentations_on_species_id"
    t.index ["species_id"], name: "index_plant_documentations_one_in_flight", unique: true, where: "((status)::text = ANY (ARRAY[('queued'::character varying)::text, ('running'::character varying)::text]))"
    t.check_constraint "status::text = ANY (ARRAY['queued'::character varying::text, 'running'::character varying::text, 'done'::character varying::text, 'failed'::character varying::text])", name: "plant_documentations_status_check"
  end

  create_table "plant_genera", force: :cascade do |t|
    t.datetime "audited_at"
    t.string "audited_by"
    t.string "common_name", default: "", null: false
    t.datetime "created_at", null: false
    t.text "description", default: "", null: false
    t.string "latin_name", null: false
    t.datetime "updated_at", null: false
    t.string "wikipedia_url", default: "", null: false
    t.index ["latin_name"], name: "index_plant_genera_on_latin_name", unique: true
  end

  create_table "plant_markers", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "diameter_cm"
    t.integer "number"
    t.bigint "palette_item_id"
    t.string "species_name"
    t.datetime "updated_at", null: false
    t.decimal "x", precision: 6, scale: 4, null: false
    t.decimal "y", precision: 6, scale: 4, null: false
  end

  create_table "plant_notes", force: :cascade do |t|
    t.text "content", null: false
    t.bigint "contributor_id"
    t.datetime "created_at", null: false
    t.string "language", default: "fr", null: false
    t.bigint "target_id", null: false
    t.string "target_type", null: false
    t.datetime "updated_at", null: false
    t.index ["contributor_id"], name: "index_plant_notes_on_contributor_id"
    t.index ["target_type", "target_id"], name: "index_plant_notes_on_target_type_and_target_id"
  end

  create_table "plant_palette_entries", force: :cascade do |t|
    t.bigint "added_by_id"
    t.datetime "created_at", null: false
    t.text "note", default: "", null: false
    t.bigint "palette_id", null: false
    t.integer "position", default: 0, null: false
    t.integer "quantity", default: 1, null: false
    t.bigint "species_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "variety_id"
    t.index ["added_by_id"], name: "index_plant_palette_entries_on_added_by_id"
    t.index ["palette_id", "species_id"], name: "index_palette_entries_on_bare_species", unique: true, where: "(variety_id IS NULL)"
    t.index ["palette_id", "variety_id"], name: "index_palette_entries_on_variety", unique: true, where: "(variety_id IS NOT NULL)"
    t.index ["palette_id"], name: "index_plant_palette_entries_on_palette_id"
    t.index ["species_id"], name: "index_plant_palette_entries_on_species_id"
    t.index ["variety_id"], name: "index_plant_palette_entries_on_variety_id"
  end

  create_table "plant_palette_shares", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "member_id", null: false
    t.bigint "palette_id", null: false
    t.bigint "shared_by_id"
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_plant_palette_shares_on_member_id"
    t.index ["palette_id", "member_id"], name: "index_plant_palette_shares_on_palette_id_and_member_id", unique: true
    t.index ["palette_id"], name: "index_plant_palette_shares_on_palette_id"
    t.index ["shared_by_id"], name: "index_plant_palette_shares_on_shared_by_id"
  end

  create_table "plant_palettes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "member_id", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_plant_palettes_on_member_id"
  end

  create_table "plant_photos", force: :cascade do |t|
    t.string "attribution_author"
    t.string "caption", default: "", null: false
    t.bigint "contributor_id"
    t.datetime "created_at", null: false
    t.string "license"
    t.string "role"
    t.string "source_platform"
    t.bigint "target_id", null: false
    t.string "target_type", null: false
    t.datetime "updated_at", null: false
    t.string "url", default: "", null: false
    t.index ["contributor_id"], name: "index_plant_photos_on_contributor_id"
    t.index ["target_type", "target_id"], name: "index_plant_photos_on_target_type_and_target_id"
  end

  create_table "plant_records", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "health_score", default: 100, null: false
    t.text "notes"
    t.bigint "palette_item_id"
    t.bigint "plant_marker_id"
    t.string "status", default: "alive", null: false
    t.datetime "updated_at", null: false
    t.index ["palette_item_id"], name: "index_plant_records_on_palette_item_id"
    t.index ["plant_marker_id"], name: "index_plant_records_on_plant_marker_id"
  end

  create_table "plant_references", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "reference_type", null: false
    t.string "source", default: "", null: false
    t.bigint "target_id", null: false
    t.string "target_type", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "url", null: false
    t.index ["target_type", "target_id"], name: "index_plant_references_on_target_type_and_target_id"
  end

  create_table "plant_species", force: :cascade do |t|
    t.text "additional_notes"
    t.string "allelopathy"
    t.datetime "audited_at"
    t.string "audited_by"
    t.string "common_names_fr", default: "", null: false
    t.datetime "created_at", null: false
    t.text "description", default: "", null: false
    t.jsonb "eco_services_needed", default: [], null: false
    t.jsonb "eco_services_provided", default: [], null: false
    t.jsonb "edible_parts", default: [], null: false
    t.integer "edible_rating"
    t.jsonb "exposures", default: [], null: false
    t.string "fertility", default: "self-fertile", null: false
    t.jsonb "flower_colors", default: [], null: false
    t.jsonb "flowering_months", default: [], null: false
    t.string "foliage_color", default: "green", null: false
    t.string "foliage_type", default: "deciduous", null: false
    t.string "forest_garden_zone", default: "edge", null: false
    t.jsonb "fruiting_months", default: [], null: false
    t.bigint "genus_id"
    t.string "growth_habit"
    t.string "growth_rate", default: "medium", null: false
    t.string "hardiness", default: "", null: false
    t.jsonb "harvest_months", default: [], null: false
    t.string "height_description", default: "", null: false
    t.integer "height_max_cm"
    t.integer "height_min_cm"
    t.boolean "is_drageonnant", default: false, null: false
    t.boolean "is_invasive", default: false, null: false
    t.boolean "is_native_belgium", default: false, null: false
    t.string "latin_name", null: false
    t.string "life_cycle", default: "perennial", null: false
    t.integer "lifespan_max_years"
    t.integer "lifespan_min_years"
    t.integer "maturity_years"
    t.integer "medicinal_rating"
    t.jsonb "native_countries", default: [], null: false
    t.string "origin", default: "", null: false
    t.string "plant_type", default: "shrub", null: false
    t.jsonb "planting_seasons", default: [], null: false
    t.integer "pollination_distance_m"
    t.string "pollination_type", default: "insect", null: false
    t.integer "production_start_year"
    t.jsonb "propagation_methods", default: [], null: false
    t.jsonb "pruning_months", default: [], null: false
    t.jsonb "resource_parts", default: {}, null: false
    t.string "root_system", default: "fibrous", null: false
    t.string "soil_moisture", default: "moist", null: false
    t.jsonb "soil_ph", default: [], null: false
    t.string "soil_richness", default: "moderate", null: false
    t.jsonb "soil_texture", default: [], null: false
    t.jsonb "soil_types", default: [], null: false
    t.jsonb "specific_pollinators", default: [], null: false
    t.string "spread_description", default: "", null: false
    t.integer "spread_max_cm"
    t.integer "spread_min_cm"
    t.string "strate"
    t.string "successional_role"
    t.text "therapeutic_properties"
    t.text "toxic_elements"
    t.jsonb "toxicity", default: {}, null: false
    t.jsonb "transformations", default: [], null: false
    t.datetime "updated_at", null: false
    t.string "watering_need", default: "3", null: false
    t.index ["genus_id"], name: "index_plant_species_on_genus_id"
    t.index ["latin_name"], name: "index_plant_species_on_latin_name", unique: true
    t.index ["plant_type"], name: "index_plant_species_on_plant_type"
    t.index ["strate"], name: "index_plant_species_on_strate"
  end

  create_table "plant_specimens", force: :cascade do |t|
    t.integer "altitude"
    t.datetime "created_at", null: false
    t.string "health_status", default: "", null: false
    t.string "legacy_id"
    t.string "location_name", default: "", null: false
    t.string "name", default: "", null: false
    t.text "notes", default: "", null: false
    t.string "nursery_source", default: "", null: false
    t.date "planted_on"
    t.integer "quantity"
    t.bigint "species_id", null: false
    t.string "status", default: "", null: false
    t.datetime "updated_at", null: false
    t.bigint "variety_id"
    t.string "zone_name", default: "", null: false
    t.index ["legacy_id"], name: "index_plant_specimens_on_legacy_id", unique: true
    t.index ["planted_on"], name: "index_plant_specimens_on_planted_on"
    t.index ["species_id"], name: "index_plant_specimens_on_species_id"
    t.index ["variety_id"], name: "index_plant_specimens_on_variety_id"
  end

  create_table "plant_suggestions", force: :cascade do |t|
    t.jsonb "alternatives", default: [], null: false
    t.decimal "confidence", precision: 4, scale: 3
    t.datetime "created_at", null: false
    t.bigint "documentation_id"
    t.text "excerpt"
    t.string "field", null: false
    t.string "kind", default: "fill", null: false
    t.jsonb "previous_value"
    t.bigint "proposed_by_id"
    t.datetime "reviewed_at"
    t.bigint "reviewed_by_id"
    t.text "source"
    t.string "source_url"
    t.string "status", default: "pending", null: false
    t.bigint "target_id", null: false
    t.string "target_type", null: false
    t.datetime "updated_at", null: false
    t.jsonb "value", null: false
    t.index ["documentation_id"], name: "index_plant_suggestions_on_documentation_id"
    t.index ["proposed_by_id"], name: "index_plant_suggestions_on_proposed_by_id"
    t.index ["reviewed_by_id"], name: "index_plant_suggestions_on_reviewed_by_id"
    t.index ["target_type", "target_id", "field"], name: "index_plant_suggestions_pending_unique", unique: true, where: "((status)::text = 'pending'::text)"
    t.index ["target_type", "target_id", "status"], name: "idx_on_target_type_target_id_status_d811425c0d"
    t.check_constraint "kind::text = ANY (ARRAY['fill'::character varying::text, 'correction'::character varying::text])", name: "plant_suggestions_kind_check"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying::text, 'accepted'::character varying::text, 'rejected'::character varying::text])", name: "plant_suggestions_status_check"
  end

  create_table "plant_thumbs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "member_id", null: false
    t.bigint "target_id", null: false
    t.string "target_type", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_plant_thumbs_on_member_id"
    t.index ["target_type", "target_id", "member_id"], name: "index_plant_thumbs_uniqueness", unique: true
    t.index ["target_type", "target_id"], name: "index_plant_thumbs_on_target"
  end

  create_table "plant_varieties", force: :cascade do |t|
    t.text "additional_notes", default: "", null: false
    t.datetime "audited_at"
    t.string "audited_by"
    t.jsonb "characteristics", default: [], null: false
    t.string "common_names_fr", default: "", null: false
    t.datetime "created_at", null: false
    t.text "description", default: "", null: false
    t.string "disease_resistance", default: "", null: false
    t.string "fertility", default: "", null: false
    t.string "fruit_size", default: "", null: false
    t.string "juice_quality", default: "", null: false
    t.jsonb "labels", default: [], null: false
    t.string "latin_name", null: false
    t.string "maturity", default: "", null: false
    t.integer "maturity_years"
    t.integer "production_start_year"
    t.string "productivity", default: "", null: false
    t.bigint "species_id"
    t.string "storage_life", default: "", null: false
    t.integer "taste_rating"
    t.datetime "updated_at", null: false
    t.index ["species_id"], name: "index_plant_varieties_on_species_id"
  end

  create_table "playbook_chapter_coauthors", force: :cascade do |t|
    t.bigint "playbook_chapter_id", null: false
    t.bigint "user_id", null: false
    t.bigint "granted_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["granted_by_id"], name: "index_playbook_chapter_coauthors_on_granted_by_id"
    t.index ["playbook_chapter_id", "user_id"], name: "idx_on_playbook_chapter_id_user_id_6d5c16e3e6", unique: true
    t.index ["playbook_chapter_id"], name: "index_playbook_chapter_coauthors_on_playbook_chapter_id"
    t.index ["user_id"], name: "index_playbook_chapter_coauthors_on_user_id"
  end

  create_table "playbook_chapters", force: :cascade do |t|
    t.integer "position", default: 0, null: false
    t.string "notion_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "playbook_page_authors", force: :cascade do |t|
    t.bigint "playbook_page_id", null: false
    t.bigint "user_id", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["playbook_page_id", "user_id"], name: "index_playbook_page_authors_on_playbook_page_id_and_user_id", unique: true
    t.index ["playbook_page_id"], name: "index_playbook_page_authors_on_playbook_page_id"
    t.index ["user_id"], name: "index_playbook_page_authors_on_user_id"
  end

  create_table "playbook_page_versions", force: :cascade do |t|
    t.bigint "playbook_page_id", null: false
    t.bigint "author_id", null: false
    t.string "title"
    t.text "body"
    t.datetime "created_at", null: false
    t.index ["author_id"], name: "index_playbook_page_versions_on_author_id"
    t.index ["playbook_page_id"], name: "index_playbook_page_versions_on_playbook_page_id"
  end

  create_table "playbook_pages", force: :cascade do |t|
    t.integer "position", default: 0, null: false
    t.string "status", default: "draft", null: false
    t.boolean "key_page", default: false, null: false
    t.date "review_on"
    t.date "review_reminded_on"
    t.string "notion_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "playbook_reads", force: :cascade do |t|
    t.bigint "playbook_page_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.index ["playbook_page_id", "user_id"], name: "index_playbook_reads_on_playbook_page_id_and_user_id", unique: true
    t.index ["playbook_page_id"], name: "index_playbook_reads_on_playbook_page_id"
    t.index ["user_id"], name: "index_playbook_reads_on_user_id"
  end

  create_table "poles", force: :cascade do |t|
    t.string "canonical_key"
    t.datetime "created_at", null: false
    t.boolean "enabled", default: true, null: false
    t.bigint "hub_id", null: false
    t.string "label", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id"], name: "index_poles_on_hub_id"
  end

  create_table "poll_answers", force: :cascade do |t|
    t.bigint "poll_response_id", null: false
    t.bigint "poll_item_id", null: false
    t.string "choice"
    t.text "text", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["poll_item_id"], name: "index_poll_answers_on_poll_item_id"
    t.index ["poll_response_id", "poll_item_id"], name: "index_poll_answers_on_poll_response_id_and_poll_item_id", unique: true
    t.index ["poll_response_id"], name: "index_poll_answers_on_poll_response_id"
    t.check_constraint "choice IS NULL OR (choice::text = ANY (ARRAY['yes'::character varying::text, 'maybe'::character varying::text, 'no'::character varying::text]))", name: "poll_answers_choice_check"
  end

  create_table "poll_invitations", force: :cascade do |t|
    t.bigint "poll_id", null: false
    t.bigint "member_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_poll_invitations_on_member_id"
    t.index ["poll_id", "member_id"], name: "index_poll_invitations_on_poll_id_and_member_id", unique: true
    t.index ["poll_id"], name: "index_poll_invitations_on_poll_id"
  end

  create_table "poll_items", force: :cascade do |t|
    t.bigint "poll_id", null: false
    t.integer "position", default: 0, null: false
    t.date "date"
    t.string "start_time", default: "", null: false
    t.string "end_time", default: "", null: false
    t.string "label", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["poll_id"], name: "index_poll_items_on_poll_id"
  end

  create_table "poll_responses", force: :cascade do |t|
    t.bigint "poll_id", null: false
    t.bigint "member_id"
    t.string "name", null: false
    t.string "edit_token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["edit_token"], name: "index_poll_responses_on_edit_token", unique: true
    t.index ["member_id"], name: "index_poll_responses_on_member_id"
    t.index ["poll_id", "member_id"], name: "index_poll_responses_on_poll_id_and_member_id", unique: true, where: "(member_id IS NOT NULL)"
    t.index ["poll_id"], name: "index_poll_responses_on_poll_id"
  end

  create_table "polls", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.string "kind", null: false
    t.string "title", null: false
    t.text "description", default: "", null: false
    t.string "token", null: false
    t.string "status", default: "open", null: false
    t.date "closes_on"
    t.datetime "closed_at"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_polls_on_created_by_id"
    t.index ["hub_id"], name: "index_polls_on_hub_id"
    t.index ["token"], name: "index_polls_on_token", unique: true
    t.check_constraint "kind::text = ANY (ARRAY['dates'::character varying::text, 'questions'::character varying::text])", name: "polls_kind_check"
    t.check_constraint "status::text = ANY (ARRAY['open'::character varying::text, 'closed'::character varying::text])", name: "polls_status_check"
  end

  create_table "project_groups", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "group_id", null: false
    t.bigint "project_id", null: false
    t.datetime "updated_at", null: false
    t.index ["group_id"], name: "index_project_groups_on_group_id"
    t.index ["project_id", "group_id"], name: "index_project_groups_on_project_id_and_group_id", unique: true
    t.index ["project_id"], name: "index_project_groups_on_project_id"
  end

  create_table "project_holders", force: :cascade do |t|
    t.bigint "contact_id", null: false
    t.datetime "created_at", null: false
    t.integer "position", default: 0, null: false
    t.boolean "primary", default: false, null: false
    t.bigint "project_id", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id"], name: "index_project_holders_on_contact_id"
    t.index ["project_id", "contact_id"], name: "index_project_holders_on_project_id_and_contact_id", unique: true
    t.index ["project_id"], name: "index_project_holders_on_project_id"
  end

  create_table "project_memberships", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "direct", default: true, null: false
    t.datetime "last_visited_at"
    t.boolean "notify", default: true, null: false
    t.bigint "project_id", null: false
    t.boolean "starred", default: false, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.string "role", default: "member", null: false
    t.index ["project_id", "user_id"], name: "index_project_memberships_on_project_id_and_user_id", unique: true
    t.index ["project_id"], name: "index_project_memberships_on_project_id"
    t.index ["user_id"], name: "index_project_memberships_on_user_id"
    t.check_constraint "role::text = ANY (ARRAY['admin'::character varying::text, 'member'::character varying::text])", name: "project_memberships_role_check"
  end

  create_table "project_visits", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "project_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.datetime "visited_at", null: false
    t.index ["project_id"], name: "index_project_visits_on_project_id"
    t.index ["user_id", "project_id"], name: "index_project_visits_on_user_id_and_project_id", unique: true
    t.index ["user_id", "visited_at"], name: "index_project_visits_on_user_id_and_visited_at"
    t.index ["user_id"], name: "index_project_visits_on_user_id"
  end

  create_table "projects", force: :cascade do |t|
    t.string "academy_status", default: "planned", null: false
    t.string "access", default: "invite_only", null: false
    t.jsonb "access_contact_ids", default: [], null: false
    t.text "activity_feedback", default: "", null: false
    t.jsonb "checklist", default: [], null: false
    t.string "color"
    t.text "coordinator_note", default: "", null: false
    t.datetime "created_at", null: false
    t.bigint "creator_id", null: false
    t.boolean "demo", default: false, null: false
    t.integer "deposit_cents", default: 0, null: false
    t.decimal "design_area_m2", precision: 10, scale: 1
    t.date "design_closed_on"
    t.string "design_kind"
    t.string "design_loss_alert_level"
    t.string "design_next_step", default: "", null: false
    t.string "design_on_hold_reason"
    t.date "design_on_hold_since"
    t.string "design_outcome"
    t.string "design_outcome_note"
    t.string "design_phase"
    t.date "design_planted_on"
    t.string "design_project_type"
    t.date "design_received_on"
    t.boolean "documents_sent", default: false, null: false
    t.date "ends_on"
    t.boolean "expenses_received", default: false, null: false
    t.jsonb "facilitator_ids", default: [], null: false
    t.boolean "featured", default: false, null: false
    t.bigint "folder_id"
    t.bigint "hub_id", null: false
    t.boolean "is_template", default: false, null: false
    t.string "kind", null: false
    t.integer "max_participants", default: 0, null: false
    t.string "name", null: false
    t.boolean "nova_watch", default: false, null: false
    t.datetime "nova_watch_ran_at"
    t.string "photo_album_url", default: "", null: false
    t.bigint "pole_id"
    t.integer "price_cents", default: 0, null: false
    t.string "registration_mode", default: "open", null: false
    t.boolean "requires_accommodation", default: false, null: false
    t.boolean "share_participant_directory", default: false, null: false
    t.date "starts_on"
    t.string "status", default: "active", null: false
    t.boolean "time_tracking_enabled", default: false, null: false
    t.bigint "training_location_id"
    t.bigint "training_type_id"
    t.datetime "trashed_at"
    t.datetime "updated_at", null: false
    t.decimal "vat_rate", precision: 5, scale: 2, default: "0.0", null: false
    t.integer "design_quote_cents"
    t.datetime "workflow_started_at"
    t.datetime "workflow_published_at"
    t.jsonb "workflow_roles", default: {}, null: false
    t.jsonb "price_estimate", default: {}, null: false
    t.boolean "installments_allowed", default: false, null: false
    t.boolean "program_shared", default: false, null: false
    t.bigint "terranova_map_id"
    t.bigint "idea_note_id"
    t.boolean "announce_to_interested", default: false, null: false
    t.index ["creator_id"], name: "index_projects_on_creator_id"
    t.index ["demo"], name: "index_projects_on_demo", where: "demo"
    t.index ["design_on_hold_since"], name: "index_projects_on_design_on_hold_since", where: "(design_on_hold_since IS NOT NULL)"
    t.index ["design_outcome"], name: "index_projects_on_design_outcome", where: "(design_outcome IS NOT NULL)"
    t.index ["folder_id"], name: "index_projects_on_folder_id"
    t.index ["hub_id", "status"], name: "index_projects_on_hub_id_and_status"
    t.index ["hub_id", "terranova_map_id"], name: "index_projects_on_hub_id_and_terranova_map_id", unique: true, where: "(terranova_map_id IS NOT NULL)"
    t.index ["hub_id"], name: "index_projects_on_hub_id"
    t.index ["hub_id"], name: "index_projects_single_hq_per_hub", unique: true, where: "((kind)::text = 'hq'::text)"
    t.index ["idea_note_id"], name: "index_projects_on_idea_note_id"
    t.index ["pole_id"], name: "index_projects_on_pole_id"
    t.index ["training_location_id"], name: "index_projects_on_training_location_id"
    t.index ["training_type_id"], name: "index_projects_on_training_type_id"
    t.index ["trashed_at"], name: "index_projects_on_trashed_at"
  end

  create_table "promo_code_activities", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "project_id", null: false
    t.bigint "promo_code_id", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id"], name: "index_promo_code_activities_on_project_id"
    t.index ["promo_code_id", "project_id"], name: "index_promo_code_activities_on_promo_code_id_and_project_id", unique: true
    t.index ["promo_code_id"], name: "index_promo_code_activities_on_promo_code_id"
  end

  create_table "promo_codes", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.integer "amount_cents"
    t.string "code", null: false
    t.datetime "created_at", null: false
    t.string "discount_kind", default: "percent", null: false
    t.date "ends_on"
    t.bigint "hub_id", null: false
    t.string "label", default: "", null: false
    t.integer "max_uses"
    t.integer "percent_off"
    t.date "starts_on"
    t.datetime "updated_at", null: false
    t.bigint "training_type_id"
    t.bigint "semos_redemption_id"
    t.bigint "gift_voucher_id"
    t.index "hub_id, lower((code)::text)", name: "index_promo_codes_on_hub_id_and_lower_code", unique: true
    t.index ["gift_voucher_id"], name: "index_promo_codes_on_gift_voucher_id"
    t.index ["hub_id"], name: "index_promo_codes_on_hub_id"
    t.index ["semos_redemption_id"], name: "index_promo_codes_on_semos_redemption_id"
    t.index ["training_type_id"], name: "index_promo_codes_on_training_type_id"
  end

  create_table "public_links", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.bigint "creator_id", null: false
    t.boolean "include_comments", default: false, null: false
    t.bigint "recording_id", null: false
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.index ["creator_id"], name: "index_public_links_on_creator_id"
    t.index ["recording_id"], name: "index_public_links_on_recording_id"
    t.index ["token"], name: "index_public_links_on_token", unique: true
  end

  create_table "push_subscriptions", force: :cascade do |t|
    t.string "auth_key"
    t.datetime "created_at", null: false
    t.string "endpoint", null: false
    t.string "p256dh_key"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["user_id"], name: "index_push_subscriptions_on_user_id"
  end

  create_table "question_participants", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "question_recording_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["question_recording_id", "user_id"], name: "idx_on_question_recording_id_user_id_5fddaa8a32", unique: true
    t.index ["question_recording_id"], name: "index_question_participants_on_question_recording_id"
    t.index ["user_id"], name: "index_question_participants_on_user_id"
  end

  create_table "questionnaires", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "questions", force: :cascade do |t|
    t.integer "ask_hour", default: 9, null: false
    t.datetime "created_at", null: false
    t.string "frequency", default: "weekly", null: false
    t.datetime "last_asked_at"
    t.boolean "paused", default: false, null: false
    t.datetime "updated_at", null: false
  end

  create_table "quote_lines", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "description", null: false
    t.integer "position", default: 0, null: false
    t.decimal "quantity", precision: 10, scale: 2, default: "1.0", null: false
    t.string "unit"
    t.integer "unit_price_cents", default: 0, null: false
    t.datetime "updated_at", null: false
  end

  create_table "quotes", force: :cascade do |t|
    t.string "accepted_by_name"
    t.date "accepted_on"
    t.string "accepted_via"
    t.text "client_comment"
    t.datetime "created_at", null: false
    t.integer "deposit_percent"
    t.integer "legacy_subtotal_cents"
    t.integer "legacy_total_cents"
    t.bigint "revenue_id"
    t.date "sent_on"
    t.string "status", default: "draft", null: false
    t.datetime "updated_at", null: false
    t.date "valid_until"
    t.string "vat_rate", default: "21", null: false
    t.integer "version", default: 1, null: false
    t.index ["revenue_id"], name: "index_quotes_on_revenue_id"
  end

  create_table "reads", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "read_at", null: false
    t.bigint "recording_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["recording_id"], name: "index_reads_on_recording_id"
    t.index ["user_id", "recording_id"], name: "index_reads_on_user_id_and_recording_id", unique: true
    t.index ["user_id"], name: "index_reads_on_user_id"
  end

  create_table "recording_references", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "source_recording_id", null: false
    t.bigint "target_recording_id", null: false
    t.datetime "updated_at", null: false
    t.index ["source_recording_id", "target_recording_id"], name: "index_recording_refs_unique", unique: true
    t.index ["source_recording_id"], name: "index_recording_references_on_source_recording_id"
    t.index ["target_recording_id"], name: "index_recording_references_on_target_recording_id"
  end

  create_table "recording_visits", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "recording_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.datetime "visited_at", null: false
    t.index ["recording_id"], name: "index_recording_visits_on_recording_id"
    t.index ["user_id", "recording_id"], name: "index_recording_visits_on_user_id_and_recording_id", unique: true
    t.index ["user_id", "visited_at"], name: "index_recording_visits_on_user_id_and_visited_at"
    t.index ["user_id"], name: "index_recording_visits_on_user_id"
  end

  create_table "recordings", force: :cascade do |t|
    t.datetime "archived_at"
    t.bigint "bucket_id", null: false
    t.datetime "comments_closed_at"
    t.datetime "created_at", null: false
    t.bigint "creator_id", null: false
    t.bigint "parent_id"
    t.integer "position"
    t.bigint "recordable_id", null: false
    t.string "recordable_type", null: false
    t.datetime "spotlighted_at"
    t.bigint "spotlighted_by_id"
    t.string "status", default: "active", null: false
    t.string "title"
    t.datetime "trashed_at"
    t.datetime "updated_at", null: false
    t.string "bucket_type", null: false
    t.index ["bucket_type", "bucket_id", "spotlighted_at"], name: "index_recordings_on_bucket_and_spotlighted_at", where: "(spotlighted_at IS NOT NULL)"
    t.index ["bucket_type", "bucket_id", "status"], name: "index_recordings_on_bucket_and_status"
    t.index ["bucket_type", "bucket_id"], name: "index_recordings_on_bucket"
    t.index ["creator_id"], name: "index_recordings_on_creator_id"
    t.index ["parent_id"], name: "index_recordings_on_parent_id"
    t.index ["recordable_type", "recordable_id"], name: "index_recordings_on_recordable_type_and_recordable_id", unique: true
    t.index ["spotlighted_by_id"], name: "index_recordings_on_spotlighted_by_id", where: "(spotlighted_by_id IS NOT NULL)"
  end

  create_table "registration_packs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "participant_id", null: false
    t.integer "price_cents", default: 0, null: false
    t.integer "quantity", default: 1, null: false
    t.bigint "training_pack_id", null: false
    t.datetime "updated_at", null: false
    t.index ["participant_id", "training_pack_id"], name: "index_registration_packs_on_participant_and_pack", unique: true
    t.index ["participant_id"], name: "index_registration_packs_on_participant_id"
    t.index ["training_pack_id"], name: "index_registration_packs_on_training_pack_id"
  end

  create_table "retro_notes", force: :cascade do |t|
    t.string "kind", null: false
    t.bigint "voter_ids", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "retrospective_boards", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "retrospectives", force: :cascade do |t|
    t.string "kind", default: "end_of_project", null: false
    t.date "held_on"
    t.bigint "facilitator_id"
    t.jsonb "project_sheet", default: {}, null: false
    t.string "client_rating"
    t.text "client_liked"
    t.text "client_wished"
    t.text "key_moments"
    t.text "tensions"
    t.jsonb "aar", default: {}, null: false
    t.jsonb "checklist", default: {}, null: false
    t.jsonb "follow_up_observations", default: {}, null: false
    t.date "follow_up_on"
    t.bigint "actions_list_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["facilitator_id"], name: "index_retrospectives_on_facilitator_id"
  end

  create_table "revenue_allocations", force: :cascade do |t|
    t.bigint "amount_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.string "note", default: "", null: false
    t.bigint "project_id", null: false
    t.bigint "revenue_id", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id"], name: "index_revenue_allocations_on_project_id"
    t.index ["revenue_id"], name: "index_revenue_allocations_on_revenue_id"
  end

  create_table "revenue_lines", force: :cascade do |t|
    t.bigint "amount_excl_vat_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.string "label", default: "", null: false
    t.bigint "revenue_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "vat_cents", default: 0, null: false
    t.string "vat_rate", default: "21", null: false
    t.index ["revenue_id"], name: "index_revenue_lines_on_revenue_id"
  end

  create_table "revenues", force: :cascade do |t|
    t.bigint "amount_excl_vat_cents", default: 0, null: false
    t.string "billit_order_id"
    t.bigint "cash_transaction_id"
    t.string "category", default: "", null: false
    t.bigint "contact_id"
    t.bigint "contribution_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.date "date"
    t.string "external_ref"
    t.bigint "hub_id", null: false
    t.string "name", default: "", null: false
    t.string "payment_method", default: "bank_transfer", null: false
    t.bigint "pole_id"
    t.bigint "project_id"
    t.date "received_at"
    t.boolean "registration_income", default: false, null: false
    t.bigint "shop_sale_id"
    t.string "status", default: "draft", null: false
    t.bigint "structure_id", null: false
    t.bigint "total_incl_vat_cents", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "vat_cents", default: 0, null: false
    t.string "vat_rate", default: "0", null: false
    t.integer "piece_year"
    t.integer "piece_number"
    t.boolean "vat_included", default: false, null: false
    t.string "legal_rubric", default: "autres", null: false
    t.string "origine_interne"
    t.bigint "subsidy_id"
    t.index ["cash_transaction_id"], name: "index_revenues_on_cash_transaction_id"
    t.index ["contact_id"], name: "index_revenues_on_contact_id"
    t.index ["hub_id", "billit_order_id"], name: "index_revenues_on_hub_id_and_billit_order_id", unique: true, where: "(billit_order_id IS NOT NULL)"
    t.index ["hub_id", "date"], name: "index_revenues_on_hub_id_and_date"
    t.index ["hub_id", "external_ref"], name: "index_revenues_unique_external_ref_per_hub", unique: true, where: "((external_ref IS NOT NULL) AND ((external_ref)::text <> ''::text))"
    t.index ["hub_id", "status"], name: "index_revenues_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_revenues_on_hub_id"
    t.index ["pole_id"], name: "index_revenues_on_pole_id"
    t.index ["project_id"], name: "index_revenues_on_project_id"
    t.index ["shop_sale_id"], name: "index_revenues_on_shop_sale_id"
    t.index ["structure_id", "piece_year", "piece_number"], name: "index_revenues_on_piece_number", unique: true, where: "(piece_number IS NOT NULL)"
    t.index ["structure_id"], name: "index_revenues_on_structure_id"
    t.index ["subsidy_id"], name: "index_revenues_on_subsidy_id"
    t.check_constraint "legal_rubric::text = ANY (ARRAY['cotisations'::character varying::text, 'dons_legs'::character varying::text, 'subsides'::character varying::text, 'autres'::character varying::text])", name: "revenues_legal_rubric_known"
  end

  create_table "sales_invoice_lines", force: :cascade do |t|
    t.bigint "sales_invoice_id", null: false
    t.integer "position", default: 0, null: false
    t.string "description", default: "", null: false
    t.decimal "quantity", precision: 12, scale: 3, default: "1.0", null: false
    t.bigint "unit_price_cents", default: 0, null: false
    t.string "vat_rate", default: "21", null: false
    t.bigint "amount_excl_vat_cents", default: 0, null: false
    t.bigint "vat_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "kind", default: "item", null: false
    t.bigint "advance_revenue_id"
    t.index ["advance_revenue_id"], name: "index_sales_invoice_lines_on_advance_revenue_id"
    t.index ["sales_invoice_id"], name: "index_sales_invoice_lines_on_sales_invoice_id"
  end

  create_table "sales_invoices", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "structure_id", null: false
    t.bigint "contact_id"
    t.bigint "revenue_id"
    t.bigint "pole_id"
    t.bigint "credited_invoice_id"
    t.bigint "created_by_id"
    t.bigint "issued_by_id"
    t.string "kind", default: "invoice", null: false
    t.string "status", default: "draft", null: false
    t.string "title", default: "", null: false
    t.integer "number"
    t.date "issue_date"
    t.date "due_date"
    t.datetime "issued_at"
    t.string "buyer_name", default: "", null: false
    t.string "buyer_vat_number", default: "", null: false
    t.string "buyer_street", default: "", null: false
    t.string "buyer_postal_code", default: "", null: false
    t.string "buyer_city", default: "", null: false
    t.string "buyer_country", default: "BE", null: false
    t.string "buyer_email", default: "", null: false
    t.string "buyer_reference", default: "", null: false
    t.text "note", default: "", null: false
    t.bigint "amount_excl_vat_cents", default: 0, null: false
    t.bigint "vat_cents", default: 0, null: false
    t.bigint "total_incl_vat_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "sent_at"
    t.bigint "sent_by_id"
    t.string "delivery_channel"
    t.string "delivery_address"
    t.string "delivery_status"
    t.jsonb "deliveries", default: [], null: false
    t.string "recommand_document_id"
    t.text "delivery_error"
    t.datetime "delivery_checked_at"
    t.boolean "prices_include_vat", default: false, null: false
    t.index ["contact_id"], name: "index_sales_invoices_on_contact_id"
    t.index ["created_by_id"], name: "index_sales_invoices_on_created_by_id"
    t.index ["credited_invoice_id"], name: "index_sales_invoices_on_credited_invoice_id"
    t.index ["hub_id", "status"], name: "index_sales_invoices_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_sales_invoices_on_hub_id"
    t.index ["issued_by_id"], name: "index_sales_invoices_on_issued_by_id"
    t.index ["pole_id"], name: "index_sales_invoices_on_pole_id"
    t.index ["recommand_document_id"], name: "index_sales_invoices_on_recommand_document_id", unique: true, where: "(recommand_document_id IS NOT NULL)"
    t.index ["revenue_id"], name: "index_sales_invoices_on_revenue_id"
    t.index ["sent_by_id"], name: "index_sales_invoices_on_sent_by_id"
    t.index ["structure_id", "number"], name: "index_sales_invoices_on_structure_id_and_number", unique: true, where: "(number IS NOT NULL)"
    t.index ["structure_id"], name: "index_sales_invoices_on_structure_id"
  end

  create_table "saved_messages", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "hub_id", null: false
    t.string "message_type", null: false
    t.bigint "message_id", null: false
    t.datetime "completed_at"
    t.bigint "personal_reminder_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id"], name: "index_saved_messages_on_hub_id"
    t.index ["message_type", "message_id"], name: "index_saved_messages_on_message_type_and_message_id"
    t.index ["personal_reminder_id"], name: "index_saved_messages_on_personal_reminder_id"
    t.index ["user_id", "hub_id", "completed_at"], name: "index_saved_messages_on_owner_and_state"
    t.index ["user_id", "message_type", "message_id"], name: "idx_saved_messages_unique", unique: true
    t.index ["user_id"], name: "index_saved_messages_on_user_id"
  end

  create_table "schedule_entries", force: :cascade do |t|
    t.boolean "all_day", default: false, null: false
    t.string "cancellation_reason"
    t.datetime "cancelled_at"
    t.bigint "cancelled_by_id"
    t.datetime "created_at", null: false
    t.bigint "current_agenda_item_id"
    t.datetime "current_agenda_item_since"
    t.datetime "ends_at"
    t.jsonb "facilitator_ids", default: [], null: false
    t.string "google_event_id"
    t.string "google_sync_error"
    t.datetime "google_sync_failed_at"
    t.string "location"
    t.datetime "meeting_ended_at"
    t.boolean "meeting_mode", default: true, null: false
    t.string "meeting_point"
    t.datetime "meeting_started_at"
    t.bigint "meeting_type_id"
    t.datetime "nova_minutes_at"
    t.string "nova_minutes_digest"
    t.string "nova_minutes_template"
    t.jsonb "packing_list", default: [], null: false
    t.string "photo_album_url"
    t.text "recap_summary"
    t.datetime "recap_summary_at"
    t.string "recurrence", default: "none", null: false
    t.jsonb "recurrence_config", default: {}, null: false
    t.date "recurrence_exceptions", default: [], null: false, array: true
    t.string "recurrence_role", default: "standalone", null: false
    t.date "recurrence_until"
    t.bigint "series_id"
    t.datetime "starts_at"
    t.datetime "topics_called_at"
    t.datetime "updated_at", null: false
    t.jsonb "nova_minutes_sources"
    t.bigint "minutes_edited_by_id"
    t.datetime "minutes_edited_at"
    t.bigint "pole_id"
    t.bigint "recap_summary_edited_by_id"
    t.datetime "recap_summary_edited_at"
    t.datetime "tasks_reminded_at"
    t.index ["cancelled_at"], name: "index_schedule_entries_on_cancelled_at", where: "(cancelled_at IS NOT NULL)"
    t.index ["cancelled_by_id"], name: "index_schedule_entries_on_cancelled_by_id"
    t.index ["current_agenda_item_id"], name: "index_schedule_entries_on_current_agenda_item_id"
    t.index ["google_event_id"], name: "index_schedule_entries_on_google_event_id", where: "(google_event_id IS NOT NULL)"
    t.index ["meeting_type_id"], name: "index_schedule_entries_on_meeting_type_id"
    t.index ["minutes_edited_by_id"], name: "index_schedule_entries_on_minutes_edited_by_id"
    t.index ["pole_id"], name: "index_schedule_entries_on_pole_id"
    t.index ["recap_summary_edited_by_id"], name: "index_schedule_entries_on_recap_summary_edited_by_id"
    t.index ["recurrence_role"], name: "index_schedule_entries_on_recurrence_role"
    t.index ["series_id"], name: "index_schedule_entries_on_series_id"
    t.index ["starts_at"], name: "index_schedule_entries_on_starts_at"
  end

  create_table "schedule_entry_organizers", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "reminded_at"
    t.bigint "schedule_entry_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["schedule_entry_id", "user_id"], name: "index_schedule_entry_organizers_uniqueness", unique: true
    t.index ["schedule_entry_id"], name: "index_schedule_entry_organizers_on_schedule_entry_id"
    t.index ["user_id"], name: "index_schedule_entry_organizers_on_user_id"
  end

  create_table "schedule_entry_participants", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "schedule_entry_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["schedule_entry_id", "user_id"], name: "idx_schedule_participants_unique", unique: true
    t.index ["schedule_entry_id"], name: "index_schedule_entry_participants_on_schedule_entry_id"
    t.index ["user_id"], name: "index_schedule_entry_participants_on_user_id"
  end

  create_table "schedules", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "semos_accounts", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.string "kind", null: false
    t.bigint "member_id"
    t.bigint "pole_id"
    t.string "status", default: "active", null: false
    t.datetime "activated_at"
    t.datetime "frozen_at"
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "kind"], name: "index_semos_accounts_one_system_account_per_kind", unique: true, where: "((kind)::text = ANY (ARRAY[('emission'::character varying)::text, ('community_pot'::character varying)::text, ('burn'::character varying)::text]))"
    t.index ["hub_id"], name: "index_semos_accounts_on_hub_id"
    t.index ["member_id"], name: "index_semos_accounts_on_member_id"
    t.index ["member_id"], name: "index_semos_accounts_one_open_wallet_per_member", unique: true, where: "((status)::text <> 'closed'::text)"
    t.index ["pole_id"], name: "index_semos_accounts_on_pole_id"
    t.index ["pole_id"], name: "index_semos_accounts_one_open_wallet_per_pole", unique: true, where: "((status)::text <> 'closed'::text)"
    t.check_constraint "(kind::text = 'member'::text) = (member_id IS NOT NULL) AND (kind::text = 'pole'::text) = (pole_id IS NOT NULL)", name: "semos_accounts_owner_matches_kind"
    t.check_constraint "kind::text = ANY (ARRAY['member'::character varying::text, 'pole'::character varying::text, 'emission'::character varying::text, 'community_pot'::character varying::text, 'burn'::character varying::text])", name: "semos_accounts_kind_known"
    t.check_constraint "status::text = ANY (ARRAY['active'::character varying::text, 'frozen'::character varying::text, 'closed'::character varying::text])", name: "semos_accounts_status_known"
  end

  create_table "semos_charter_acceptances", force: :cascade do |t|
    t.bigint "member_id", null: false
    t.bigint "hub_id", null: false
    t.integer "version", null: false
    t.text "body", null: false
    t.string "body_digest", null: false
    t.datetime "accepted_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id"], name: "index_semos_charter_acceptances_on_hub_id"
    t.index ["member_id", "version"], name: "index_semos_charter_acceptances_on_member_id_and_version", unique: true
    t.index ["member_id"], name: "index_semos_charter_acceptances_on_member_id"
  end

  create_table "semos_entries", force: :cascade do |t|
    t.bigint "sequence", null: false
    t.bigint "debit_account_id", null: false
    t.bigint "credit_account_id", null: false
    t.bigint "amount_cents", null: false
    t.string "kind", null: false
    t.date "occurred_on", null: false
    t.text "memo"
    t.string "source_type"
    t.bigint "source_id"
    t.string "source_label"
    t.bigint "policy_id"
    t.jsonb "policy_snapshot", default: {}, null: false
    t.bigint "reversed_entry_id"
    t.bigint "created_by_id"
    t.string "prev_hash", null: false
    t.string "entry_hash", null: false
    t.datetime "created_at", null: false
    t.index ["created_by_id"], name: "index_semos_entries_on_created_by_id"
    t.index ["credit_account_id"], name: "index_semos_entries_on_credit_account_id"
    t.index ["debit_account_id"], name: "index_semos_entries_on_debit_account_id"
    t.index ["entry_hash"], name: "index_semos_entries_on_entry_hash", unique: true
    t.index ["policy_id"], name: "index_semos_entries_on_policy_id"
    t.index ["reversed_entry_id"], name: "index_semos_entries_on_reversed_entry_id", unique: true
    t.index ["sequence"], name: "index_semos_entries_on_sequence", unique: true
    t.index ["source_type", "source_id"], name: "index_semos_entries_on_source_type_and_source_id"
    t.check_constraint "amount_cents > 0", name: "semos_entries_amount_positive"
    t.check_constraint "debit_account_id <> credit_account_id", name: "semos_entries_two_accounts"
  end

  create_table "semos_flags", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "timesheet_id"
    t.bigint "user_id"
    t.string "kind", null: false
    t.string "status", default: "pending", null: false
    t.date "worked_on"
    t.decimal "hours", precision: 5, scale: 2
    t.jsonb "data", default: {}, null: false
    t.text "review_note"
    t.bigint "reviewed_by_id"
    t.datetime "reviewed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "status"], name: "index_semos_flags_on_hub_id_and_status"
    t.index ["hub_id"], name: "index_semos_flags_one_open_chain_alert", unique: true, where: "(((kind)::text = 'chain_broken'::text) AND ((status)::text = 'pending'::text))"
    t.index ["reviewed_by_id"], name: "index_semos_flags_on_reviewed_by_id"
    t.index ["timesheet_id", "kind"], name: "index_semos_flags_on_timesheet_id_and_kind", unique: true, where: "(timesheet_id IS NOT NULL)"
    t.index ["timesheet_id"], name: "index_semos_flags_on_timesheet_id"
    t.index ["user_id"], name: "index_semos_flags_on_user_id"
  end

  create_table "semos_outlets", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "pole_id", null: false
    t.string "title", null: false
    t.text "description"
    t.integer "price_cents", null: false
    t.integer "member_yearly_cap"
    t.boolean "pole_wide_cap", default: false, null: false
    t.integer "stock"
    t.date "available_from"
    t.date "available_until"
    t.boolean "active", default: true, null: false
    t.integer "position", default: 0, null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "training_type_id"
    t.integer "promo_amount_cents"
    t.index ["created_by_id"], name: "index_semos_outlets_on_created_by_id"
    t.index ["hub_id"], name: "index_semos_outlets_on_hub_id"
    t.index ["pole_id"], name: "index_semos_outlets_on_pole_id"
    t.index ["training_type_id"], name: "index_semos_outlets_on_training_type_id"
    t.check_constraint "member_yearly_cap IS NULL OR member_yearly_cap > 0", name: "semos_outlets_cap_positive"
    t.check_constraint "price_cents > 0", name: "semos_outlets_price_positive"
    t.check_constraint "stock IS NULL OR stock >= 0", name: "semos_outlets_stock_not_negative"
  end

  create_table "semos_policies", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.date "effective_from", null: false
    t.integer "demurrage_rate_bp", null: false
    t.integer "invoice_fee_rate_bp", null: false
    t.integer "supplies_fee_rate_bp", null: false
    t.integer "client_share_rate_bp", null: false
    t.integer "initial_credit_cents", null: false
    t.integer "member_floor_cents", null: false
    t.integer "reference_hourly_rate_cents", null: false
    t.integer "history_spread_months", null: false
    t.date "history_cutoff_on"
    t.text "note"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_semos_policies_on_created_by_id"
    t.index ["hub_id", "effective_from"], name: "index_semos_policies_on_hub_id_and_effective_from", unique: true
    t.index ["hub_id"], name: "index_semos_policies_on_hub_id"
    t.check_constraint "demurrage_rate_bp >= 0 AND demurrage_rate_bp <= 10000 AND invoice_fee_rate_bp >= 0 AND invoice_fee_rate_bp <= 10000 AND supplies_fee_rate_bp >= 0 AND supplies_fee_rate_bp <= 10000 AND client_share_rate_bp >= 0 AND client_share_rate_bp <= 10000", name: "semos_policies_rates_in_range"
    t.check_constraint "member_floor_cents <= 0", name: "semos_policies_floor_not_positive"
  end

  create_table "semos_redemptions", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "outlet_id", null: false
    t.bigint "member_id", null: false
    t.bigint "account_id", null: false
    t.bigint "entry_id"
    t.string "code", null: false
    t.string "title", null: false
    t.integer "quantity", null: false
    t.integer "unit_price_cents", null: false
    t.integer "amount_cents", null: false
    t.string "status", default: "pending", null: false
    t.datetime "honored_at"
    t.bigint "honored_by_id"
    t.datetime "cancelled_at"
    t.bigint "cancelled_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_semos_redemptions_on_account_id"
    t.index ["cancelled_by_id"], name: "index_semos_redemptions_on_cancelled_by_id"
    t.index ["code"], name: "index_semos_redemptions_on_code", unique: true
    t.index ["entry_id"], name: "index_semos_redemptions_on_entry_id", unique: true
    t.index ["honored_by_id"], name: "index_semos_redemptions_on_honored_by_id"
    t.index ["hub_id"], name: "index_semos_redemptions_on_hub_id"
    t.index ["member_id", "created_at"], name: "index_semos_redemptions_on_member_id_and_created_at"
    t.index ["member_id"], name: "index_semos_redemptions_on_member_id"
    t.index ["outlet_id"], name: "index_semos_redemptions_on_outlet_id"
    t.check_constraint "quantity > 0", name: "semos_redemptions_quantity_positive"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying::text, 'honored'::character varying::text, 'cancelled'::character varying::text])", name: "semos_redemptions_status_known"
  end

  create_table "semos_transfer_requests", force: :cascade do |t|
    t.bigint "member_id", null: false
    t.string "key", null: false
    t.bigint "semos_entry_id", null: false
    t.datetime "created_at", null: false
    t.index ["member_id", "key"], name: "index_semos_transfer_requests_on_member_id_and_key", unique: true
    t.index ["semos_entry_id"], name: "index_semos_transfer_requests_on_semos_entry_id", unique: true
  end

  create_table "session_feedbacks", force: :cascade do |t|
    t.text "comment", default: "", null: false
    t.bigint "contact_id"
    t.datetime "created_at", null: false
    t.integer "rating", null: false
    t.bigint "schedule_entry_id", null: false
    t.datetime "updated_at", null: false
    t.boolean "would_recommend"
    t.index ["contact_id"], name: "index_session_feedbacks_on_contact_id"
    t.index ["schedule_entry_id", "contact_id"], name: "index_session_feedbacks_on_session_and_contact", unique: true, where: "(contact_id IS NOT NULL)"
    t.index ["schedule_entry_id"], name: "index_session_feedbacks_on_schedule_entry_id"
  end

  create_table "session_program_items", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.date "day", null: false
    t.string "starts", limit: 5
    t.string "ends", limit: 5
    t.string "title", null: false
    t.jsonb "facilitator_ids", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "day"], name: "index_session_program_items_on_project_id_and_day"
  end

  create_table "sessions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.bigint "user_id", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "shop_products", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.bigint "hub_id", null: false
    t.string "name", null: false
    t.integer "price_cents", default: 0, null: false
    t.string "sku"
    t.string "stock_kind", default: "owned", null: false
    t.integer "stock_quantity", default: 0, null: false
    t.datetime "updated_at", null: false
    t.string "vat_rate", default: "6", null: false
    t.index ["hub_id"], name: "index_shop_products_on_hub_id"
  end

  create_table "shop_sale_items", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "product_name", null: false
    t.integer "quantity", null: false
    t.bigint "shop_product_id"
    t.bigint "shop_sale_id", null: false
    t.integer "total_cents", default: 0, null: false
    t.integer "unit_price_cents", null: false
    t.datetime "updated_at", null: false
    t.string "vat_rate", null: false
    t.index ["shop_product_id"], name: "index_shop_sale_items_on_shop_product_id"
    t.index ["shop_sale_id"], name: "index_shop_sale_items_on_shop_sale_id"
  end

  create_table "shop_sales", force: :cascade do |t|
    t.bigint "contact_id"
    t.datetime "created_at", null: false
    t.string "customer_label"
    t.bigint "hub_id", null: false
    t.text "note"
    t.string "payment_method", default: "cash", null: false
    t.date "sold_at", null: false
    t.integer "total_cents", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id"], name: "index_shop_sales_on_contact_id"
    t.index ["hub_id", "sold_at"], name: "index_shop_sales_on_hub_id_and_sold_at"
    t.index ["hub_id"], name: "index_shop_sales_on_hub_id"
  end

  create_table "site_analyses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "sections", default: {}, null: false
    t.datetime "updated_at", null: false
    t.boolean "water_access"
  end

  create_table "sketch_layers", force: :cascade do |t|
    t.string "client_uid"
    t.datetime "created_at", null: false
    t.string "kind", default: "sketch", null: false
    t.string "name", null: false
    t.jsonb "strokes", default: [], null: false
    t.datetime "updated_at", null: false
    t.index ["client_uid"], name: "index_sketch_layers_on_client_uid", unique: true
  end

  create_table "soil_samples", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "depth_cm"
    t.string "lab_status", default: "pending", null: false
    t.string "location_label"
    t.boolean "pollutant_flag", default: false, null: false
    t.jsonb "results", default: {}, null: false
    t.datetime "updated_at", null: false
  end

  create_table "structures", force: :cascade do |t|
    t.text "address", default: "", null: false
    t.datetime "created_at", null: false
    t.boolean "default", default: false, null: false
    t.string "email", default: "", null: false
    t.string "enterprise_number", default: "", null: false
    t.bigint "hub_id", null: false
    t.string "iban", default: "", null: false
    t.string "name", null: false
    t.string "phone", default: "", null: false
    t.integer "position", default: 0, null: false
    t.string "terms_url", default: "", null: false
    t.datetime "updated_at", null: false
    t.string "vat_regime", default: "normal", null: false
    t.string "website", default: "", null: false
    t.date "ubo_confirmed_on"
    t.integer "next_invoice_number", default: 1, null: false
    t.string "recommand_company_id", default: "", null: false
    t.index ["hub_id", "name"], name: "index_structures_on_hub_id_and_name", unique: true
    t.index ["hub_id"], name: "index_structures_on_hub_id"
  end

  create_table "subscriptions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "subscribable_id", null: false
    t.string "subscribable_type", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["subscribable_type", "subscribable_id", "user_id"], name: "idx_subscriptions_unique", unique: true
    t.index ["subscribable_type", "subscribable_id"], name: "index_subscriptions_on_subscribable"
    t.index ["user_id"], name: "index_subscriptions_on_user_id"
  end

  create_table "subsidies", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "structure_id", null: false
    t.bigint "funder_id"
    t.string "funder_name", default: "", null: false
    t.string "title", null: false
    t.string "reference", default: "", null: false
    t.bigint "project_id"
    t.bigint "pole_id"
    t.string "status", default: "granted", null: false
    t.bigint "granted_cents", default: 0, null: false
    t.date "decided_on"
    t.date "period_starts_on"
    t.date "period_ends_on"
    t.date "report_due_on"
    t.date "reported_on"
    t.text "notes", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["funder_id"], name: "index_subsidies_on_funder_id"
    t.index ["hub_id"], name: "index_subsidies_on_hub_id"
    t.index ["pole_id"], name: "index_subsidies_on_pole_id"
    t.index ["project_id"], name: "index_subsidies_on_project_id"
    t.index ["structure_id"], name: "index_subsidies_on_structure_id"
    t.check_constraint "granted_cents >= 0", name: "subsidies_granted_check"
    t.check_constraint "status::text = ANY (ARRAY['requested'::character varying::text, 'granted'::character varying::text, 'refused'::character varying::text, 'closed'::character varying::text])", name: "subsidies_status_check"
  end

  create_table "tags", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "hub_id", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "name"], name: "index_tags_on_hub_id_and_name", unique: true
    t.index ["hub_id"], name: "index_tags_on_hub_id"
  end

  create_table "terranova_links", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "connected_by_id"
    t.text "key_ciphertext", null: false
    t.string "team_name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["connected_by_id"], name: "index_terranova_links_on_connected_by_id"
    t.index ["hub_id"], name: "index_terranova_links_on_hub_id", unique: true
  end

  create_table "thread_reads", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "read_at", null: false
    t.bigint "root_id", null: false
    t.string "root_type", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["root_type", "root_id"], name: "index_thread_reads_on_root"
    t.index ["user_id", "root_type", "root_id"], name: "idx_thread_reads_unique", unique: true
    t.index ["user_id"], name: "index_thread_reads_on_user_id"
  end

  create_table "thread_unfollows", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "root_type", null: false
    t.bigint "root_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["root_type", "root_id"], name: "index_thread_unfollows_on_root_type_and_root_id"
    t.index ["user_id", "root_type", "root_id"], name: "idx_thread_unfollows_unique", unique: true
    t.index ["user_id"], name: "index_thread_unfollows_on_user_id"
  end

  create_table "timesheets", force: :cascade do |t|
    t.boolean "beyond_package", default: false, null: false
    t.boolean "billable", default: true, null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.decimal "hours", precision: 5, scale: 2, null: false
    t.integer "kilometers", default: 0, null: false
    t.bigint "mileage_claim_id"
    t.string "phase"
    t.integer "rate_cents"
    t.bigint "schedule_entry_id"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.date "worked_on", null: false
    t.index ["mileage_claim_id"], name: "index_timesheets_on_mileage_claim_id"
    t.index ["schedule_entry_id"], name: "index_timesheets_on_schedule_entry_id"
    t.index ["user_id"], name: "index_timesheets_on_user_id"
    t.check_constraint "NOT beyond_package OR billable", name: "timesheets_beyond_package_requires_billable"
  end

  create_table "todo_assignments", force: :cascade do |t|
    t.bigint "assigner_id"
    t.datetime "created_at", null: false
    t.bigint "todo_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["assigner_id"], name: "index_todo_assignments_on_assigner_id"
    t.index ["todo_id", "user_id"], name: "index_todo_assignments_on_todo_id_and_user_id", unique: true
    t.index ["todo_id"], name: "index_todo_assignments_on_todo_id"
    t.index ["user_id"], name: "index_todo_assignments_on_user_id"
  end

  create_table "todo_completion_watchers", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "todo_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["todo_id", "user_id"], name: "index_todo_completion_watchers_on_todo_id_and_user_id", unique: true
    t.index ["todo_id"], name: "index_todo_completion_watchers_on_todo_id"
    t.index ["user_id"], name: "index_todo_completion_watchers_on_user_id"
  end

  create_table "todo_groups", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "todolist_group_grants", force: :cascade do |t|
    t.bigint "recording_id", null: false
    t.bigint "group_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["group_id"], name: "index_todolist_group_grants_on_group_id"
    t.index ["recording_id", "group_id"], name: "index_todolist_group_grants_uniqueness", unique: true
    t.index ["recording_id"], name: "index_todolist_group_grants_on_recording_id"
  end

  create_table "todolist_template_items", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "due_offset_days"
    t.text "notes"
    t.integer "position", default: 0, null: false
    t.string "title", null: false
    t.bigint "todolist_template_id", null: false
    t.datetime "updated_at", null: false
    t.index ["todolist_template_id", "position"], name: "idx_on_todolist_template_id_position_2fe9b6120b"
    t.index ["todolist_template_id"], name: "index_todolist_template_items_on_todolist_template_id"
  end

  create_table "todolist_templates", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "creator_id", null: false
    t.text "description"
    t.bigint "hub_id", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["creator_id"], name: "index_todolist_templates_on_creator_id"
    t.index ["hub_id", "name"], name: "index_todolist_templates_on_hub_id_and_name"
    t.index ["hub_id"], name: "index_todolist_templates_on_hub_id"
  end

  create_table "todolists", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "hill_color"
    t.integer "hill_position"
    t.boolean "loose", default: false, null: false
    t.bigint "schedule_entry_id"
    t.boolean "tracked_on_hill", default: false, null: false
    t.datetime "updated_at", null: false
    t.boolean "mini_project", default: false, null: false
    t.string "objective"
    t.date "ends_on"
    t.bigint "responsible_id"
    t.index ["responsible_id"], name: "index_todolists_on_responsible_id"
    t.index ["schedule_entry_id"], name: "index_todolists_on_schedule_entry_id_unique", unique: true, where: "(schedule_entry_id IS NOT NULL)"
  end

  create_table "todos", force: :cascade do |t|
    t.boolean "completed", default: false, null: false
    t.datetime "completed_at"
    t.bigint "completer_id"
    t.datetime "created_at", null: false
    t.date "due_on"
    t.string "recurrence", default: "none", null: false
    t.jsonb "recurrence_config", default: {}, null: false
    t.string "recurrence_role", default: "standalone", null: false
    t.date "recurrence_until"
    t.bigint "series_id"
    t.date "starts_on"
    t.datetime "updated_at", null: false
    t.index ["completer_id"], name: "index_todos_on_completer_id"
    t.index ["recurrence_role"], name: "index_todos_on_recurrence_role"
    t.index ["series_id"], name: "index_todos_on_series_id"
  end

  create_table "todosets", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "tools", force: :cascade do |t|
    t.integer "column", default: 0, null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.boolean "enabled", default: true, null: false
    t.string "kind", null: false
    t.string "name"
    t.integer "position", default: 0, null: false
    t.bigint "project_id", null: false
    t.bigint "root_recording_id"
    t.jsonb "settings", default: {}, null: false
    t.datetime "updated_at", null: false
    t.string "url"
    t.index ["project_id", "column", "position"], name: "index_tools_on_project_id_and_column_and_position"
    t.index ["project_id", "position"], name: "index_tools_on_project_id_and_position"
    t.index ["project_id"], name: "index_tools_on_project_id"
    t.index ["root_recording_id"], name: "index_tools_on_root_recording_id"
  end

  create_table "training_documents", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "schedule_entry_id"
    t.datetime "updated_at", null: false
    t.datetime "uploaded_at", null: false
    t.string "uploaded_by", default: "team", null: false
    t.index ["schedule_entry_id"], name: "index_training_documents_on_schedule_entry_id"
  end

  create_table "training_holidays", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.bigint "hub_id", null: false
    t.string "label", default: "", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id", "date"], name: "index_training_holidays_on_hub_id_and_date", unique: true
    t.index ["hub_id"], name: "index_training_holidays_on_hub_id"
  end

  create_table "training_location_photos", force: :cascade do |t|
    t.bigint "training_location_id", null: false
    t.string "caption", default: "", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["training_location_id"], name: "index_training_location_photos_on_training_location_id"
  end

  create_table "training_locations", force: :cascade do |t|
    t.string "address", default: "", null: false
    t.integer "capacity"
    t.jsonb "compatible_training_type_ids", default: [], null: false
    t.string "country", default: "", null: false
    t.datetime "created_at", null: false
    t.text "description", default: "", null: false
    t.boolean "has_accommodation"
    t.bigint "hub_id", null: false
    t.decimal "latitude", precision: 10, scale: 6
    t.string "location_type", default: "", null: false
    t.decimal "longitude", precision: 10, scale: 6
    t.string "name", null: false
    t.jsonb "photo_gallery", default: [], null: false
    t.datetime "updated_at", null: false
    t.string "website_url", default: "", null: false
    t.boolean "has_room"
    t.boolean "has_forest_garden"
    t.boolean "has_kitchen"
    t.boolean "has_public_transport"
    t.string "room_details", default: "", null: false
    t.string "forest_garden_details", default: "", null: false
    t.string "accommodation_details", default: "", null: false
    t.string "kitchen_details", default: "", null: false
    t.string "public_transport_details", default: "", null: false
    t.text "pricing", default: "", null: false
    t.string "booking_contact", default: "", null: false
    t.index ["hub_id", "name"], name: "index_training_locations_on_hub_id_and_name", unique: true
    t.index ["hub_id"], name: "index_training_locations_on_hub_id"
  end

  create_table "training_message_recipients", force: :cascade do |t|
    t.bigint "training_message_id", null: false
    t.bigint "participant_id", null: false
    t.string "email"
    t.boolean "excluded", default: false, null: false
    t.boolean "catch_up", default: false, null: false
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["participant_id"], name: "index_training_message_recipients_on_participant_id"
    t.index ["training_message_id", "participant_id"], name: "index_training_message_recipients_unique", unique: true
    t.index ["training_message_id"], name: "index_training_message_recipients_on_training_message_id"
  end

  create_table "training_messages", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "project_id", null: false
    t.bigint "author_id", null: false
    t.bigint "source_message_id"
    t.string "subject", null: false
    t.string "recipients_mode", default: "bcc", null: false
    t.string "cc_addresses", default: [], null: false, array: true
    t.string "status", default: "sending", null: false
    t.string "channel"
    t.string "gmail_message_id"
    t.text "error"
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "workflow_run_id"
    t.index ["author_id"], name: "index_training_messages_on_author_id"
    t.index ["hub_id"], name: "index_training_messages_on_hub_id"
    t.index ["project_id", "created_at"], name: "index_training_messages_on_project_id_and_created_at"
    t.index ["project_id"], name: "index_training_messages_on_project_id"
    t.index ["source_message_id"], name: "index_training_messages_on_source_message_id"
    t.index ["workflow_run_id"], name: "index_training_messages_on_workflow_run_id"
  end

  create_table "training_pack_items", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "participant_category_id", null: false
    t.integer "quantity", default: 1, null: false
    t.bigint "training_pack_id", null: false
    t.datetime "updated_at", null: false
    t.index ["participant_category_id"], name: "index_training_pack_items_on_participant_category_id"
    t.index ["training_pack_id", "participant_category_id"], name: "index_pack_items_on_pack_and_category", unique: true
    t.index ["training_pack_id"], name: "index_training_pack_items_on_training_pack_id"
  end

  create_table "training_packs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "deposit_cents", default: 0, null: false
    t.string "name", null: false
    t.integer "position"
    t.integer "price_cents", default: 0, null: false
    t.datetime "updated_at", null: false
  end

  create_table "training_types", force: :cascade do |t|
    t.string "color", default: "#6B7280", null: false
    t.datetime "created_at", null: false
    t.jsonb "default_categories", default: [], null: false
    t.jsonb "default_packs", default: [], null: false
    t.text "description", default: "", null: false
    t.jsonb "email_settings", default: {}, null: false
    t.bigint "hub_id", null: false
    t.string "name", null: false
    t.jsonb "trainer_ids", default: [], null: false
    t.datetime "updated_at", null: false
    t.string "website_url", default: "", null: false
    t.boolean "experience", default: false, null: false
    t.string "registration_question", default: "", null: false
    t.boolean "registration_question_required", default: false, null: false
    t.jsonb "workflow_roles", default: {}, null: false
    t.jsonb "cost_model", default: {}, null: false
    t.index ["hub_id", "name"], name: "index_training_types_on_hub_id_and_name", unique: true
    t.index ["hub_id"], name: "index_training_types_on_hub_id"
  end

  create_table "transactions", force: :cascade do |t|
    t.bigint "amount_cents", default: 0, null: false
    t.bigint "cash_account_id", null: false
    t.string "category", default: "", null: false
    t.string "counterpart", default: "", null: false
    t.datetime "created_at", null: false
    t.string "currency", default: "EUR", null: false
    t.date "date", null: false
    t.text "memo"
    t.bigint "reconciled_document_id"
    t.string "reconciled_document_type"
    t.string "source", default: "manual", null: false
    t.string "status", default: "unmatched", null: false
    t.datetime "updated_at", null: false
    t.string "bank_ref"
    t.bigint "coda_import_id"
    t.index ["cash_account_id", "bank_ref"], name: "index_transactions_on_cash_account_id_and_bank_ref", unique: true, where: "(bank_ref IS NOT NULL)"
    t.index ["cash_account_id", "date"], name: "index_transactions_on_cash_account_id_and_date"
    t.index ["cash_account_id"], name: "index_transactions_on_cash_account_id"
    t.index ["coda_import_id"], name: "index_transactions_on_coda_import_id"
    t.index ["reconciled_document_type", "reconciled_document_id"], name: "index_transactions_on_reconciled_document"
  end

  create_table "up_next_items", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "position", default: 0, null: false
    t.bigint "recording_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["recording_id"], name: "index_up_next_items_on_recording_id"
    t.index ["user_id", "position"], name: "index_up_next_items_on_user_id_and_position"
    t.index ["user_id", "recording_id"], name: "index_up_next_items_on_user_id_and_recording_id", unique: true
    t.index ["user_id"], name: "index_up_next_items_on_user_id"
  end

  create_table "upload_transcriptions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "created_by_id", null: false
    t.bigint "document_id"
    t.integer "duration_seconds"
    t.string "error_code"
    t.text "error_detail"
    t.jsonb "lines", default: [], null: false
    t.integer "processing_seconds"
    t.datetime "processing_started_at"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.bigint "upload_id", null: false
    t.jsonb "work", default: {}, null: false
    t.index ["created_by_id"], name: "index_upload_transcriptions_on_created_by_id"
    t.index ["document_id"], name: "index_upload_transcriptions_on_document_id"
    t.index ["status"], name: "index_upload_transcriptions_on_status"
    t.index ["upload_id"], name: "index_upload_transcriptions_on_upload_id"
  end

  create_table "upload_versions", force: :cascade do |t|
    t.bigint "author_id", null: false
    t.datetime "created_at", null: false
    t.string "filename"
    t.datetime "updated_at", null: false
    t.bigint "upload_id", null: false
    t.index ["author_id"], name: "index_upload_versions_on_author_id"
    t.index ["upload_id"], name: "index_upload_versions_on_upload_id"
  end

  create_table "uploads", force: :cascade do |t|
    t.string "caption"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "pdf_conversion_requested_at"
    t.datetime "pdf_conversion_failed_at"
  end

  create_table "user_email_aliases", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email_address", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["email_address"], name: "index_user_email_aliases_on_email_address", unique: true
    t.index ["user_id"], name: "index_user_email_aliases_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.date "away_from"
    t.string "away_message"
    t.date "away_until"
    t.string "background_tint"
    t.integer "birthday_day"
    t.integer "birthday_month"
    t.boolean "boost_notifications", default: false, null: false
    t.datetime "created_at", null: false
    t.boolean "daily_digest_enabled", default: false, null: false
    t.boolean "deadline_reminders", default: true, null: false
    t.string "email_address", null: false
    t.boolean "event_reminders", default: true, null: false
    t.string "first_name"
    t.boolean "keep_folders_open", default: false, null: false
    t.string "kind", default: "human", null: false
    t.string "last_name"
    t.datetime "last_seen_at"
    t.string "locale", default: "fr", null: false
    t.bigint "member_id"
    t.jsonb "muted_notification_kinds", default: [], null: false
    t.string "name"
    t.string "notification_scope", default: "all", null: false
    t.datetime "notifications_silenced_at"
    t.string "password_digest", null: false
    t.jsonb "quiet_hours_days", default: [0, 1, 2, 3, 4, 5, 6], null: false
    t.boolean "quiet_hours_enabled", default: false, null: false
    t.time "quiet_hours_end", default: "2000-01-01 07:00:00", null: false
    t.time "quiet_hours_start", default: "2000-01-01 22:00:00", null: false
    t.boolean "superadmin", default: false, null: false
    t.string "time_format", default: "24h", null: false
    t.string "timezone"
    t.datetime "updated_at", null: false
    t.jsonb "view_preferences", default: {}, null: false
    t.boolean "web_push_enabled", default: true, null: false
    t.boolean "weekly_tasks_email_enabled", default: false, null: false
    t.boolean "email_unproven", default: false, null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
    t.index ["member_id"], name: "index_users_on_member_id"
  end

  create_table "vat_adjustments", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "structure_id", null: false
    t.integer "year", null: false
    t.integer "quarter", null: false
    t.string "grid", null: false
    t.bigint "amount_cents", null: false
    t.text "reason", default: "", null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_vat_adjustments_on_created_by_id"
    t.index ["hub_id"], name: "index_vat_adjustments_on_hub_id"
    t.index ["structure_id", "year", "quarter"], name: "index_vat_adjustments_on_structure_id_and_year_and_quarter"
    t.index ["structure_id"], name: "index_vat_adjustments_on_structure_id"
    t.check_constraint "amount_cents > 0", name: "vat_adjustments_amount_check"
    t.check_constraint "grid::text = ANY (ARRAY['61'::character varying::text, '62'::character varying::text])", name: "vat_adjustments_grid_check"
    t.check_constraint "quarter >= 1 AND quarter <= 4", name: "vat_adjustments_quarter_check"
  end

  create_table "vat_declarations", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "structure_id", null: false
    t.integer "year", null: false
    t.integer "quarter", null: false
    t.date "filed_on", null: false
    t.date "paid_on"
    t.jsonb "grids", default: {}, null: false
    t.bigint "balance_cents", default: 0, null: false
    t.boolean "restitution_requested", default: false, null: false
    t.bigint "filed_by_id"
    t.text "notes", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["filed_by_id"], name: "index_vat_declarations_on_filed_by_id"
    t.index ["hub_id"], name: "index_vat_declarations_on_hub_id"
    t.index ["structure_id", "year", "quarter"], name: "index_vat_declarations_on_structure_id_and_year_and_quarter", unique: true
    t.index ["structure_id"], name: "index_vat_declarations_on_structure_id"
    t.check_constraint "quarter >= 1 AND quarter <= 4", name: "vat_declarations_quarter_check"
  end

  create_table "vault_group_grants", force: :cascade do |t|
    t.bigint "recording_id", null: false
    t.bigint "group_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["group_id"], name: "index_vault_group_grants_on_group_id"
    t.index ["recording_id", "group_id"], name: "index_vault_group_grants_uniqueness", unique: true
    t.index ["recording_id"], name: "index_vault_group_grants_on_recording_id"
  end

  create_table "vaults", force: :cascade do |t|
    t.datetime "archive_requested_at"
    t.string "color"
    t.datetime "created_at", null: false
    t.boolean "shared_with_trainers", default: false, null: false
    t.datetime "updated_at", null: false
  end

  create_table "voice_prints", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "dimensions", null: false
    t.jsonb "embedding", null: false
    t.bigint "hub_id", null: false
    t.datetime "last_enrolled_at"
    t.integer "samples_count", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["hub_id"], name: "index_voice_prints_on_hub_id"
    t.index ["user_id", "hub_id"], name: "index_voice_prints_on_user_id_and_hub_id", unique: true
  end

  create_table "volunteer_allowances", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "structure_id", null: false
    t.bigint "user_id"
    t.string "volunteer_name"
    t.string "volunteer_email"
    t.date "on", null: false
    t.integer "days", default: 1, null: false
    t.bigint "amount_cents", null: false
    t.boolean "special_category", default: false, null: false
    t.text "purpose"
    t.bigint "expense_id"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_volunteer_allowances_on_created_by_id"
    t.index ["expense_id"], name: "index_volunteer_allowances_on_expense_id"
    t.index ["hub_id"], name: "index_volunteer_allowances_on_hub_id"
    t.index ["structure_id"], name: "index_volunteer_allowances_on_structure_id"
    t.index ["user_id"], name: "index_volunteer_allowances_on_user_id"
    t.check_constraint "days > 0 AND amount_cents > 0", name: "volunteer_allowances_positifs"
    t.check_constraint "user_id IS NOT NULL OR volunteer_name IS NOT NULL", name: "volunteer_allowances_a_un_volontaire"
  end

  create_table "workflow_actions", force: :cascade do |t|
    t.bigint "workflow_step_id", null: false
    t.string "kind", null: false
    t.integer "position", default: 0, null: false
    t.string "title", null: false
    t.string "assignee_role"
    t.integer "due_offset_days"
    t.string "auto_check"
    t.string "recipients", default: [], null: false, array: true
    t.string "subject"
    t.string "send_mode", default: "auto", null: false
    t.boolean "catch_up", default: true, null: false
    t.integer "duration_minutes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workflow_step_id", "position"], name: "index_workflow_actions_on_workflow_step_id_and_position"
    t.index ["workflow_step_id"], name: "index_workflow_actions_on_workflow_step_id"
  end

  create_table "workflow_runs", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "project_id", null: false
    t.bigint "workflow_step_id"
    t.bigint "workflow_action_id"
    t.string "kind", null: false
    t.string "occurrence_key", null: false
    t.date "occurrence_on"
    t.datetime "due_at"
    t.integer "shift_days", default: 0, null: false
    t.string "status", default: "planned", null: false
    t.string "title", null: false
    t.bigint "todo_recording_id"
    t.bigint "schedule_recording_id"
    t.datetime "executed_at"
    t.text "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id"], name: "index_workflow_runs_on_hub_id"
    t.index ["project_id", "workflow_action_id", "occurrence_key"], name: "index_workflow_runs_unique_occurrence", unique: true
    t.index ["project_id"], name: "index_workflow_runs_on_project_id"
    t.index ["status", "due_at"], name: "index_workflow_runs_on_status_and_due_at"
    t.index ["workflow_action_id"], name: "index_workflow_runs_on_workflow_action_id"
    t.index ["workflow_step_id"], name: "index_workflow_runs_on_workflow_step_id"
  end

  create_table "workflow_steps", force: :cascade do |t|
    t.bigint "hub_id", null: false
    t.bigint "training_type_id", null: false
    t.string "phase", null: false
    t.integer "position", default: 0, null: false
    t.string "title", null: false
    t.string "anchor", default: "first_day", null: false
    t.integer "offset_days", default: 0, null: false
    t.string "at_time", default: "09:00", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["hub_id"], name: "index_workflow_steps_on_hub_id"
    t.index ["training_type_id", "phase", "position"], name: "idx_on_training_type_id_phase_position_d31aeb7369"
    t.index ["training_type_id"], name: "index_workflow_steps_on_training_type_id"
  end

  create_table "worksite_photo_links", force: :cascade do |t|
    t.string "asset_id", null: false
    t.datetime "created_at", null: false
    t.bigint "subject_recording_id", null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id"], name: "index_worksite_photo_links_on_asset_id"
    t.index ["subject_recording_id", "asset_id"], name: "index_worksite_photo_links_on_subject_and_asset"
    t.index ["subject_recording_id"], name: "index_worksite_photo_links_on_subject_recording_id"
  end

  add_foreign_key "academy_email_deliveries", "participants"
  add_foreign_key "academy_email_deliveries", "payment_installments", on_delete: :nullify
  add_foreign_key "academy_email_deliveries", "schedule_entries"
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "administrative_deadlines", "hubs"
  add_foreign_key "administrative_deadlines", "structures"
  add_foreign_key "administrative_deadlines", "users", column: "done_by_id"
  add_foreign_key "agenda_items", "schedule_entries"
  add_foreign_key "agenda_items", "users", column: "covered_by_id"
  add_foreign_key "agenda_items", "users", column: "owner_id"
  add_foreign_key "agenda_notes", "agenda_items", on_delete: :cascade
  add_foreign_key "agenda_notes", "users", column: "updated_by_id"
  add_foreign_key "agenda_proposal_supports", "agenda_proposals", on_delete: :cascade
  add_foreign_key "agenda_proposal_supports", "users", on_delete: :cascade
  add_foreign_key "agenda_proposals", "schedule_entries", column: "postponed_from_id", on_delete: :nullify
  add_foreign_key "agenda_proposals", "schedule_entries", on_delete: :cascade
  add_foreign_key "agenda_proposals", "users", column: "author_id"
  add_foreign_key "agenda_proposals", "users", column: "refused_by_id", on_delete: :nullify
  add_foreign_key "agenda_slide_decks", "agenda_items", on_delete: :cascade
  add_foreign_key "agenda_slide_decks", "users", column: "moved_by_id"
  add_foreign_key "agenda_slide_decks", "users", column: "projector_id"
  add_foreign_key "agenda_slide_decks", "users", column: "uploaded_by_id"
  add_foreign_key "api_tokens", "hubs"
  add_foreign_key "api_tokens", "users"
  add_foreign_key "attendances", "participants"
  add_foreign_key "attendances", "schedule_entries"
  add_foreign_key "billit_invoices", "expenses", on_delete: :nullify
  add_foreign_key "billit_invoices", "hubs"
  add_foreign_key "billit_invoices", "revenues", on_delete: :nullify
  add_foreign_key "billit_invoices", "users", column: "processed_by_id", on_delete: :nullify
  add_foreign_key "board_mandates", "general_assemblies", column: "appointed_by_assembly_id"
  add_foreign_key "board_mandates", "hubs"
  add_foreign_key "board_mandates", "members"
  add_foreign_key "board_mandates", "structures"
  add_foreign_key "bookmarks", "users"
  add_foreign_key "boosts", "users", column: "booster_id"
  add_foreign_key "budget_lines", "budgets"
  add_foreign_key "budget_lines", "poles"
  add_foreign_key "budgets", "general_assemblies", column: "approved_by_assembly_id"
  add_foreign_key "budgets", "hubs"
  add_foreign_key "budgets", "structures"
  add_foreign_key "campfire_lines", "campfire_lines", column: "reply_to_id", on_delete: :nullify
  add_foreign_key "campfire_lines", "campfire_lines", column: "thread_parent_id", on_delete: :nullify
  add_foreign_key "campfire_lines", "campfires"
  add_foreign_key "campfire_lines", "chatbots"
  add_foreign_key "campfire_lines", "link_previews", on_delete: :nullify
  add_foreign_key "campfire_lines", "users", column: "creator_id"
  add_foreign_key "campfire_reads", "campfires"
  add_foreign_key "campfire_reads", "users"
  add_foreign_key "card_assignments", "users", column: "assigner_id"
  add_foreign_key "carnet_authors", "carnets"
  add_foreign_key "carnet_authors", "members"
  add_foreign_key "carnet_reads", "carnets"
  add_foreign_key "carnet_reads", "members"
  add_foreign_key "carnet_request_votes", "carnet_requests"
  add_foreign_key "carnet_request_votes", "members"
  add_foreign_key "carnet_requests", "carnets", on_delete: :nullify
  add_foreign_key "carnet_requests", "hubs"
  add_foreign_key "carnet_requests", "members"
  add_foreign_key "carnet_team_members", "hubs"
  add_foreign_key "carnet_team_members", "members"
  add_foreign_key "carnet_thanks", "carnets"
  add_foreign_key "carnet_thanks", "members"
  add_foreign_key "carnets", "hubs"
  add_foreign_key "carnets", "members", column: "proposed_by_id"
  add_foreign_key "carnets", "users", column: "created_by_id"
  add_foreign_key "cash_accounts", "hubs"
  add_foreign_key "cash_accounts", "structures"
  add_foreign_key "channel_favorites", "users", on_delete: :cascade
  add_foreign_key "channel_mutes", "users"
  add_foreign_key "chatbots", "campfires"
  add_foreign_key "checkin_optouts", "recordings", column: "question_recording_id"
  add_foreign_key "checkin_optouts", "users"
  add_foreign_key "coda_imports", "cash_accounts"
  add_foreign_key "coda_imports", "hubs"
  add_foreign_key "coda_imports", "users", column: "imported_by_id"
  add_foreign_key "collab_updates", "collab_docs", on_delete: :cascade
  add_foreign_key "concept_backgrounds", "concepts"
  add_foreign_key "concepts", "concept_backgrounds", column: "default_background_id", on_delete: :nullify
  add_foreign_key "contact_emails", "contacts", on_delete: :cascade
  add_foreign_key "contact_interactions", "contact_requests", on_delete: :nullify
  add_foreign_key "contact_interactions", "contacts", on_delete: :cascade
  add_foreign_key "contact_interactions", "schedule_entries", on_delete: :nullify
  add_foreign_key "contact_interactions", "users", column: "author_id", on_delete: :nullify
  add_foreign_key "contact_links", "contacts", column: "organisation_contact_id"
  add_foreign_key "contact_links", "contacts", column: "person_contact_id"
  add_foreign_key "contact_list_entries", "contact_lists", on_delete: :cascade
  add_foreign_key "contact_list_entries", "contacts", on_delete: :cascade
  add_foreign_key "contact_lists", "hubs", on_delete: :cascade
  add_foreign_key "contact_nova_summaries", "contacts"
  add_foreign_key "contact_nova_summaries", "users", column: "asker_id", on_delete: :nullify
  add_foreign_key "contact_request_interests", "contact_requests", on_delete: :cascade
  add_foreign_key "contact_request_interests", "users", on_delete: :cascade
  add_foreign_key "contact_requests", "contacts", on_delete: :cascade
  add_foreign_key "contact_requests", "hubs", on_delete: :cascade
  add_foreign_key "contact_requests", "poles", on_delete: :nullify
  add_foreign_key "contact_requests", "users", column: "creator_id", on_delete: :nullify
  add_foreign_key "contact_requests", "users", column: "owner_id", on_delete: :nullify
  add_foreign_key "contact_suggestions", "contacts", column: "organisation_id", on_delete: :cascade
  add_foreign_key "contact_suggestions", "contacts", on_delete: :cascade
  add_foreign_key "contact_suggestions", "hubs", on_delete: :cascade
  add_foreign_key "contact_suggestions", "mailboxes", on_delete: :cascade
  add_foreign_key "contact_suggestions", "users", column: "decided_by_id", on_delete: :nullify
  add_foreign_key "contact_tags", "contacts"
  add_foreign_key "contact_tags", "tags"
  add_foreign_key "contact_tasks", "contacts", on_delete: :cascade
  add_foreign_key "contact_tasks", "personal_reminders", on_delete: :cascade
  add_foreign_key "contact_tasks", "recordings", on_delete: :cascade
  add_foreign_key "contact_tasks", "users", column: "author_id", on_delete: :nullify
  add_foreign_key "contacts", "hubs"
  add_foreign_key "contacts", "members"
  add_foreign_key "contacts", "users", column: "referent_id", on_delete: :nullify
  add_foreign_key "contribution_closings", "contribution_rules"
  add_foreign_key "contribution_closings", "experience_share_rules"
  add_foreign_key "contribution_closings", "hubs"
  add_foreign_key "contribution_closings", "poles"
  add_foreign_key "contribution_closings", "projects"
  add_foreign_key "contribution_closings", "projects", column: "pot_project_id"
  add_foreign_key "contribution_closings", "users", column: "closed_by_id"
  add_foreign_key "contribution_rules", "hubs"
  add_foreign_key "contribution_rules", "poles"
  add_foreign_key "contribution_rules", "users", column: "created_by_id"
  add_foreign_key "document_versions", "documents"
  add_foreign_key "document_versions", "users", column: "author_id"
  add_foreign_key "drafts", "hubs"
  add_foreign_key "drafts", "message_categories"
  add_foreign_key "drafts", "recordings", column: "message_board_recording_id"
  add_foreign_key "drafts", "recordings", column: "vault_recording_id"
  add_foreign_key "drafts", "users"
  add_foreign_key "effectif_requests", "hubs"
  add_foreign_key "effectif_requests", "member_enrollments"
  add_foreign_key "event_registration_forms", "schedule_entries"
  add_foreign_key "event_registrations", "event_registration_forms"
  add_foreign_key "events", "impersonation_sessions"
  add_foreign_key "events", "projects", column: "bucket_id"
  add_foreign_key "events", "users", column: "actor_id"
  add_foreign_key "expense_allocations", "expenses"
  add_foreign_key "expense_allocations", "projects"
  add_foreign_key "expense_lines", "expenses"
  add_foreign_key "expense_poles", "expenses"
  add_foreign_key "expense_poles", "poles"
  add_foreign_key "expenses", "contacts", column: "beneficiary_contact_id", on_delete: :nullify
  add_foreign_key "expenses", "contacts", column: "supplier_contact_id"
  add_foreign_key "expenses", "experience_trainers", on_delete: :nullify
  add_foreign_key "expenses", "hubs"
  add_foreign_key "expenses", "poles"
  add_foreign_key "expenses", "projects"
  add_foreign_key "expenses", "structures"
  add_foreign_key "expenses", "subsidies"
  add_foreign_key "expenses", "transactions", column: "cash_transaction_id", on_delete: :nullify
  add_foreign_key "expenses", "users", column: "requested_by_id", on_delete: :nullify
  add_foreign_key "experience_agreements", "hubs"
  add_foreign_key "experience_agreements", "users", column: "published_by_id"
  add_foreign_key "experience_broadcasts", "experience_trainers"
  add_foreign_key "experience_broadcasts", "hubs"
  add_foreign_key "experience_broadcasts", "projects"
  add_foreign_key "experience_messages", "experience_relays"
  add_foreign_key "experience_messages", "hubs"
  add_foreign_key "experience_messages", "users", column: "author_id", on_delete: :nullify
  add_foreign_key "experience_proposals", "experience_agreements"
  add_foreign_key "experience_proposals", "experience_slots"
  add_foreign_key "experience_proposals", "experience_trainers"
  add_foreign_key "experience_proposals", "hubs"
  add_foreign_key "experience_proposals", "projects"
  add_foreign_key "experience_proposals", "users", column: "decided_by_id"
  add_foreign_key "experience_relays", "hubs"
  add_foreign_key "experience_relays", "participants"
  add_foreign_key "experience_relays", "projects"
  add_foreign_key "experience_share_rules", "hubs"
  add_foreign_key "experience_share_rules", "projects", column: "pot_project_id"
  add_foreign_key "experience_share_rules", "users", column: "created_by_id"
  add_foreign_key "experience_slots", "hubs"
  add_foreign_key "experience_slots", "projects"
  add_foreign_key "experience_slots", "training_locations"
  add_foreign_key "experience_slots", "training_types"
  add_foreign_key "experience_trainers", "contacts"
  add_foreign_key "experience_trainers", "hubs"
  add_foreign_key "experience_trainers", "users", column: "invited_by_id"
  add_foreign_key "finance_categories", "hubs"
  add_foreign_key "fiscal_years", "general_assemblies", column: "approved_by_assembly_id"
  add_foreign_key "fiscal_years", "hubs"
  add_foreign_key "fiscal_years", "structures"
  add_foreign_key "fiscal_years", "users", column: "closed_by_id"
  add_foreign_key "folder_expansions", "recordings"
  add_foreign_key "folder_expansions", "users"
  add_foreign_key "folders", "hubs"
  add_foreign_key "forward_message_ids", "recordings"
  add_foreign_key "general_assemblies", "hubs"
  add_foreign_key "general_assemblies", "structures"
  add_foreign_key "gift_voucher_kinds", "hubs"
  add_foreign_key "gift_voucher_kinds", "training_types"
  add_foreign_key "gift_voucher_orders", "contacts", on_delete: :nullify
  add_foreign_key "gift_voucher_orders", "hubs"
  add_foreign_key "gift_voucher_orders", "sales_invoices", on_delete: :nullify
  add_foreign_key "gift_vouchers", "gift_voucher_kinds"
  add_foreign_key "gift_vouchers", "gift_voucher_orders"
  add_foreign_key "gift_vouchers", "hubs"
  add_foreign_key "group_memberships", "groups"
  add_foreign_key "group_memberships", "users"
  add_foreign_key "groups", "hubs"
  add_foreign_key "hero_month_votes", "hubs"
  add_foreign_key "hero_month_votes", "members", column: "candidate_id", on_delete: :cascade
  add_foreign_key "hero_month_votes", "members", column: "voter_id", on_delete: :cascade
  add_foreign_key "hub_exports", "hubs"
  add_foreign_key "hub_exports", "users", column: "requester_id"
  add_foreign_key "idea_notes", "hubs"
  add_foreign_key "idea_notes", "training_locations", on_delete: :nullify
  add_foreign_key "idea_notes", "training_types", on_delete: :nullify
  add_foreign_key "idea_notes", "users", column: "owner_id", on_delete: :nullify
  add_foreign_key "impersonation_sessions", "hubs"
  add_foreign_key "impersonation_sessions", "users", column: "superadmin_id"
  add_foreign_key "impersonation_sessions", "users", column: "target_user_id"
  add_foreign_key "interest_answers", "interest_tests", on_delete: :cascade
  add_foreign_key "interest_tests", "idea_notes", on_delete: :cascade
  add_foreign_key "interface_grants", "hubs"
  add_foreign_key "interface_grants", "hubs", column: "source_hub_id"
  add_foreign_key "interface_grants", "users"
  add_foreign_key "interface_grants", "users", column: "granted_by_id"
  add_foreign_key "invoice_email_templates", "hubs"
  add_foreign_key "invoice_email_templates", "poles"
  add_foreign_key "invoice_email_templates", "structures"
  add_foreign_key "libraries", "hubs"
  add_foreign_key "libraries", "recordings", column: "message_board_recording_id", on_delete: :nullify
  add_foreign_key "libraries", "recordings", column: "root_recording_id", on_delete: :nullify
  add_foreign_key "libraries", "recordings", column: "todoset_recording_id", on_delete: :nullify
  add_foreign_key "login_codes", "members"
  add_foreign_key "login_codes", "users", on_delete: :cascade
  add_foreign_key "mail_attachments", "mail_messages", on_delete: :cascade
  add_foreign_key "mail_comments", "mail_conversations", on_delete: :cascade
  add_foreign_key "mail_comments", "mail_reviews", on_delete: :cascade
  add_foreign_key "mail_comments", "users", column: "creator_id", on_delete: :nullify
  add_foreign_key "mail_conversations", "mail_conversations", column: "issue_of_id", on_delete: :nullify
  add_foreign_key "mail_conversations", "mail_newsletters", on_delete: :nullify
  add_foreign_key "mail_conversations", "mailboxes", on_delete: :cascade
  add_foreign_key "mail_conversations", "users", column: "assignee_id", on_delete: :nullify
  add_foreign_key "mail_conversations", "users", column: "binned_by_id", on_delete: :nullify
  add_foreign_key "mail_deliveries", "mail_conversations", on_delete: :cascade
  add_foreign_key "mail_deliveries", "mail_drafts", on_delete: :nullify
  add_foreign_key "mail_deliveries", "mail_messages", column: "last_seen_id", on_delete: :nullify
  add_foreign_key "mail_deliveries", "mail_reviews", on_delete: :nullify
  add_foreign_key "mail_deliveries", "mailboxes", on_delete: :cascade
  add_foreign_key "mail_deliveries", "users", column: "author_id", on_delete: :nullify
  add_foreign_key "mail_drafts", "mail_conversations", on_delete: :cascade
  add_foreign_key "mail_drafts", "mailboxes", column: "gmail_mailbox_id", on_delete: :cascade
  add_foreign_key "mail_drafts", "mailboxes", on_delete: :cascade
  add_foreign_key "mail_drafts", "users", column: "author_id", on_delete: :nullify
  add_foreign_key "mail_invitations", "mail_messages", on_delete: :nullify
  add_foreign_key "mail_invitations", "mailboxes", on_delete: :cascade
  add_foreign_key "mail_invitations", "users", column: "answered_by_id", on_delete: :nullify
  add_foreign_key "mail_messages", "mail_conversations", on_delete: :cascade
  add_foreign_key "mail_messages", "mail_messages", column: "forwards_id", on_delete: :nullify
  add_foreign_key "mail_messages", "mailboxes", on_delete: :cascade
  add_foreign_key "mail_messages", "users", column: "author_id", on_delete: :nullify
  add_foreign_key "mail_newsletters", "hubs", on_delete: :cascade
  add_foreign_key "mail_newsletters", "users", column: "author_id", on_delete: :nullify
  add_foreign_key "mail_newsletters", "users", column: "unsubscribed_by_id", on_delete: :nullify
  add_foreign_key "mail_nova_drafts", "mail_conversations", on_delete: :cascade
  add_foreign_key "mail_nova_drafts", "mail_messages", column: "last_seen_id", on_delete: :nullify
  add_foreign_key "mail_nova_drafts", "users", column: "asker_id", on_delete: :nullify
  add_foreign_key "mail_presences", "mail_conversations", on_delete: :cascade
  add_foreign_key "mail_presences", "users", on_delete: :cascade
  add_foreign_key "mail_reads", "mail_conversations", on_delete: :cascade
  add_foreign_key "mail_reads", "users", on_delete: :cascade
  add_foreign_key "mail_reviews", "mail_conversations", on_delete: :cascade
  add_foreign_key "mail_reviews", "mailboxes", on_delete: :cascade
  add_foreign_key "mail_reviews", "users", column: "author_id", on_delete: :nullify
  add_foreign_key "mail_reviews", "users", column: "reviewer_id", on_delete: :nullify
  add_foreign_key "mail_signatures", "hubs"
  add_foreign_key "mail_signatures", "users"
  add_foreign_key "mail_tasks", "mail_conversations", on_delete: :cascade
  add_foreign_key "mail_tasks", "personal_reminders", on_delete: :cascade
  add_foreign_key "mail_tasks", "recordings", on_delete: :cascade
  add_foreign_key "mail_tasks", "users", column: "author_id", on_delete: :nullify
  add_foreign_key "mail_templates", "mailboxes", on_delete: :cascade
  add_foreign_key "mail_transfers", "mail_conversations", on_delete: :cascade
  add_foreign_key "mail_transfers", "mailboxes", column: "from_mailbox_id", on_delete: :cascade
  add_foreign_key "mail_transfers", "mailboxes", column: "to_mailbox_id", on_delete: :cascade
  add_foreign_key "mail_transfers", "users", column: "author_id", on_delete: :nullify
  add_foreign_key "mailboxes", "hubs"
  add_foreign_key "mailboxes", "users", column: "connected_by_id", on_delete: :nullify
  add_foreign_key "mailboxes", "users", column: "owner_id", on_delete: :cascade
  add_foreign_key "marketplace_listings", "hubs"
  add_foreign_key "marketplace_listings", "members"
  add_foreign_key "marketplace_listings", "members", column: "validated_by_id"
  add_foreign_key "marketplace_listings", "members", column: "withdrawn_by_id"
  add_foreign_key "marketplace_moderators", "hubs"
  add_foreign_key "marketplace_moderators", "members"
  add_foreign_key "marketplace_orders", "hubs"
  add_foreign_key "marketplace_orders", "marketplace_listings"
  add_foreign_key "marketplace_orders", "members", column: "buyer_id"
  add_foreign_key "marketplace_orders", "members", column: "cancelled_by_id"
  add_foreign_key "marketplace_orders", "members", column: "seller_id"
  add_foreign_key "marketplace_orders", "semos_entries"
  add_foreign_key "marketplace_rewards", "hubs"
  add_foreign_key "marketplace_rewards", "marketplace_listings"
  add_foreign_key "marketplace_rewards", "members"
  add_foreign_key "marketplace_rewards", "semos_entries"
  add_foreign_key "meeting_action_suggestions", "meeting_actions", on_delete: :nullify
  add_foreign_key "meeting_action_suggestions", "schedule_entries", on_delete: :cascade
  add_foreign_key "meeting_action_suggestions", "users", column: "resolved_by_id"
  add_foreign_key "meeting_actions", "meeting_actions", column: "carried_from_id", on_delete: :nullify
  add_foreign_key "meeting_actions", "recordings", column: "todo_recording_id", on_delete: :nullify
  add_foreign_key "meeting_actions", "schedule_entries", on_delete: :cascade
  add_foreign_key "meeting_actions", "users", column: "abandoned_by_id", on_delete: :nullify
  add_foreign_key "meeting_actions", "users", column: "created_by_id"
  add_foreign_key "meeting_actions", "users", column: "owner_id"
  add_foreign_key "meeting_decisions", "meeting_decisions", column: "superseded_by_id", on_delete: :nullify
  add_foreign_key "meeting_decisions", "poles", on_delete: :nullify
  add_foreign_key "meeting_decisions", "schedule_entries", on_delete: :cascade
  add_foreign_key "meeting_decisions", "users", column: "created_by_id"
  add_foreign_key "meeting_decisions", "users", column: "owner_id", on_delete: :nullify
  add_foreign_key "meeting_notes", "schedule_entries"
  add_foreign_key "meeting_notes", "users"
  add_foreign_key "meeting_presences", "schedule_entries", on_delete: :cascade
  add_foreign_key "meeting_presences", "users"
  add_foreign_key "meeting_transcript_speakers", "contacts", on_delete: :nullify
  add_foreign_key "meeting_transcript_speakers", "meeting_transcripts", on_delete: :cascade
  add_foreign_key "meeting_transcript_speakers", "users"
  add_foreign_key "meeting_transcripts", "schedule_entries", on_delete: :cascade
  add_foreign_key "meeting_transcripts", "users", column: "created_by_id"
  add_foreign_key "meeting_type_links", "meeting_types", on_delete: :cascade
  add_foreign_key "meeting_types", "hubs"
  add_foreign_key "member_badges", "members", column: "awarded_by_id", on_delete: :nullify
  add_foreign_key "member_badges", "members", on_delete: :cascade
  add_foreign_key "member_emails", "members"
  add_foreign_key "member_enrollments", "hubs"
  add_foreign_key "member_enrollments", "members"
  add_foreign_key "member_enrollments", "structures"
  add_foreign_key "members", "members", column: "welcome_met_by_id", on_delete: :nullify
  add_foreign_key "membership_applications", "hubs"
  add_foreign_key "membership_applications", "member_enrollments"
  add_foreign_key "membership_applications", "membership_fees"
  add_foreign_key "membership_applications", "structures"
  add_foreign_key "membership_fee_rates", "hubs"
  add_foreign_key "membership_fee_rates", "structures"
  add_foreign_key "membership_fees", "hubs"
  add_foreign_key "membership_fees", "member_enrollments"
  add_foreign_key "membership_fees", "participants"
  add_foreign_key "membership_fees", "structures"
  add_foreign_key "membership_type_changes", "member_enrollments"
  add_foreign_key "memberships", "hubs"
  add_foreign_key "memberships", "users"
  add_foreign_key "mentions", "users", column: "mentioned_user_id"
  add_foreign_key "mentions", "users", column: "mentioner_id"
  add_foreign_key "message_group_grants", "groups", on_delete: :cascade
  add_foreign_key "message_group_grants", "recordings", on_delete: :cascade
  add_foreign_key "messages", "message_categories"
  add_foreign_key "mileage_claims", "expenses"
  add_foreign_key "mileage_claims", "hubs"
  add_foreign_key "mileage_claims", "structures"
  add_foreign_key "mileage_claims", "users"
  add_foreign_key "mileage_claims", "users", column: "decided_by_id"
  add_foreign_key "mission_assignments", "members"
  add_foreign_key "mission_assignments", "members", column: "assigned_by_id"
  add_foreign_key "mission_assignments", "members", column: "ended_by_id", on_delete: :nullify
  add_foreign_key "mission_assignments", "members", column: "mentor_id", on_delete: :nullify
  add_foreign_key "mission_assignments", "missions", on_delete: :cascade
  add_foreign_key "mission_indicators", "missions", on_delete: :cascade
  add_foreign_key "mission_interests", "members"
  add_foreign_key "mission_interests", "missions", on_delete: :cascade
  add_foreign_key "mission_outcomes", "missions", on_delete: :cascade
  add_foreign_key "mission_photos", "missions", on_delete: :cascade
  add_foreign_key "mission_thanks", "members", column: "from_member_id", on_delete: :cascade
  add_foreign_key "mission_thanks", "members", column: "to_member_id", on_delete: :cascade
  add_foreign_key "mission_thanks", "missions", on_delete: :cascade
  add_foreign_key "mission_updates", "members", column: "author_id", on_delete: :nullify
  add_foreign_key "mission_updates", "missions", on_delete: :cascade
  add_foreign_key "mission_votes", "members", on_delete: :cascade
  add_foreign_key "mission_votes", "missions", on_delete: :cascade
  add_foreign_key "missions", "hubs"
  add_foreign_key "missions", "members", column: "created_by_id"
  add_foreign_key "missions", "members", column: "referent_id"
  add_foreign_key "missions", "projects", on_delete: :nullify
  add_foreign_key "missions", "users", column: "envelope_raised_by_id", on_delete: :nullify
  add_foreign_key "mutes", "users", column: "muted_id"
  add_foreign_key "mutes", "users", column: "muter_id"
  add_foreign_key "needle_updates", "projects"
  add_foreign_key "needle_updates", "users", column: "person_id"
  add_foreign_key "notes", "hubs"
  add_foreign_key "notes", "users"
  add_foreign_key "notifications", "hubs"
  add_foreign_key "notifications", "mail_conversations", on_delete: :cascade
  add_foreign_key "notifications", "mail_reviews", on_delete: :cascade
  add_foreign_key "notifications", "recordings"
  add_foreign_key "notifications", "users", column: "actor_id"
  add_foreign_key "notifications", "users", column: "recipient_id"
  add_foreign_key "nova_sharing_rules", "projects"
  add_foreign_key "nova_sharing_rules", "users", column: "shared_by_id"
  add_foreign_key "nova_skill_repos", "hubs"
  add_foreign_key "nova_skills", "hubs"
  add_foreign_key "nova_skills", "meeting_types", on_delete: :cascade
  add_foreign_key "nova_skills", "users", column: "proposed_by_id"
  add_foreign_key "nova_usage_events", "hubs"
  add_foreign_key "nova_usage_events", "ping_conversations"
  add_foreign_key "nova_usage_events", "projects"
  add_foreign_key "nova_usage_events", "users"
  add_foreign_key "nursery_cart_items", "nursery_carts", column: "cart_id"
  add_foreign_key "nursery_cart_items", "nursery_stock_batches", column: "stock_batch_id"
  add_foreign_key "nursery_carts", "members"
  add_foreign_key "nursery_containers", "hubs"
  add_foreign_key "nursery_order_lines", "nursery_orders", column: "order_id"
  add_foreign_key "nursery_order_lines", "nursery_sites", column: "site_id"
  add_foreign_key "nursery_order_lines", "nursery_stock_batches", column: "stock_batch_id"
  add_foreign_key "nursery_orders", "hubs"
  add_foreign_key "nursery_orders", "members"
  add_foreign_key "nursery_orders", "nursery_sites", column: "pickup_site_id"
  add_foreign_key "nursery_plant_lists", "hubs"
  add_foreign_key "nursery_plant_lists", "members", column: "contact_member_id", on_delete: :nullify
  add_foreign_key "nursery_sites", "hubs"
  add_foreign_key "nursery_stock_batches", "nursery_containers", column: "container_id"
  add_foreign_key "nursery_stock_batches", "nursery_sites", column: "site_id"
  add_foreign_key "nursery_stock_batches", "plant_species", column: "species_id"
  add_foreign_key "nursery_stock_batches", "plant_varieties", column: "variety_id"
  add_foreign_key "oauth_authorization_codes", "hubs"
  add_foreign_key "oauth_authorization_codes", "users"
  add_foreign_key "palette_items", "plant_species", column: "species_id"
  add_foreign_key "palette_items", "plant_varieties", column: "variety_id"
  add_foreign_key "participants", "contacts"
  add_foreign_key "participants", "participant_categories"
  add_foreign_key "participants", "participants", column: "companion_of_participant_id", on_delete: :nullify
  add_foreign_key "participants", "promo_codes"
  add_foreign_key "patch_items", "palette_items"
  add_foreign_key "payment_installments", "payment_plans"
  add_foreign_key "payment_installments", "payments", on_delete: :nullify
  add_foreign_key "payment_plans", "participants"
  add_foreign_key "payments", "participants"
  add_foreign_key "personal_reminders", "hubs"
  add_foreign_key "personal_reminders", "users"
  add_foreign_key "piece_sequences", "structures"
  add_foreign_key "ping_conversations", "hubs"
  add_foreign_key "ping_messages", "link_previews", on_delete: :nullify
  add_foreign_key "ping_messages", "ping_conversations"
  add_foreign_key "ping_messages", "ping_messages", column: "reply_to_id"
  add_foreign_key "ping_messages", "ping_messages", column: "thread_parent_id", on_delete: :nullify
  add_foreign_key "ping_messages", "users", column: "creator_id"
  add_foreign_key "ping_participants", "ping_conversations"
  add_foreign_key "ping_participants", "users"
  add_foreign_key "plant_comments", "members"
  add_foreign_key "plant_documentation_batches", "users", column: "requested_by_id"
  add_foreign_key "plant_documentations", "plant_documentation_batches", column: "batch_id"
  add_foreign_key "plant_documentations", "plant_species", column: "species_id"
  add_foreign_key "plant_documentations", "users", column: "requested_by_id"
  add_foreign_key "plant_notes", "plant_contributors", column: "contributor_id"
  add_foreign_key "plant_palette_entries", "members", column: "added_by_id"
  add_foreign_key "plant_palette_entries", "plant_palettes", column: "palette_id"
  add_foreign_key "plant_palette_entries", "plant_species", column: "species_id"
  add_foreign_key "plant_palette_entries", "plant_varieties", column: "variety_id"
  add_foreign_key "plant_palette_shares", "members"
  add_foreign_key "plant_palette_shares", "members", column: "shared_by_id"
  add_foreign_key "plant_palette_shares", "plant_palettes", column: "palette_id"
  add_foreign_key "plant_palettes", "members"
  add_foreign_key "plant_photos", "plant_contributors", column: "contributor_id"
  add_foreign_key "plant_species", "plant_genera", column: "genus_id"
  add_foreign_key "plant_specimens", "plant_species", column: "species_id"
  add_foreign_key "plant_specimens", "plant_varieties", column: "variety_id"
  add_foreign_key "plant_suggestions", "plant_documentations", column: "documentation_id", on_delete: :nullify
  add_foreign_key "plant_suggestions", "users", column: "proposed_by_id"
  add_foreign_key "plant_suggestions", "users", column: "reviewed_by_id"
  add_foreign_key "plant_thumbs", "members"
  add_foreign_key "plant_varieties", "plant_species", column: "species_id"
  add_foreign_key "playbook_chapter_coauthors", "playbook_chapters"
  add_foreign_key "playbook_chapter_coauthors", "users"
  add_foreign_key "playbook_chapter_coauthors", "users", column: "granted_by_id"
  add_foreign_key "playbook_page_authors", "playbook_pages"
  add_foreign_key "playbook_page_authors", "users"
  add_foreign_key "playbook_page_versions", "playbook_pages"
  add_foreign_key "playbook_page_versions", "users", column: "author_id"
  add_foreign_key "playbook_reads", "playbook_pages"
  add_foreign_key "playbook_reads", "users"
  add_foreign_key "poles", "hubs"
  add_foreign_key "poll_answers", "poll_items"
  add_foreign_key "poll_answers", "poll_responses"
  add_foreign_key "poll_invitations", "members"
  add_foreign_key "poll_invitations", "polls"
  add_foreign_key "poll_items", "polls"
  add_foreign_key "poll_responses", "members"
  add_foreign_key "poll_responses", "polls"
  add_foreign_key "polls", "hubs"
  add_foreign_key "polls", "users", column: "created_by_id"
  add_foreign_key "project_groups", "groups"
  add_foreign_key "project_groups", "projects"
  add_foreign_key "project_holders", "contacts"
  add_foreign_key "project_holders", "projects"
  add_foreign_key "project_memberships", "projects"
  add_foreign_key "project_memberships", "users"
  add_foreign_key "project_visits", "projects"
  add_foreign_key "project_visits", "users"
  add_foreign_key "projects", "folders"
  add_foreign_key "projects", "hubs"
  add_foreign_key "projects", "idea_notes", on_delete: :nullify
  add_foreign_key "projects", "poles"
  add_foreign_key "projects", "training_locations"
  add_foreign_key "projects", "training_types"
  add_foreign_key "projects", "users", column: "creator_id"
  add_foreign_key "promo_code_activities", "projects"
  add_foreign_key "promo_code_activities", "promo_codes"
  add_foreign_key "promo_codes", "gift_vouchers"
  add_foreign_key "promo_codes", "hubs"
  add_foreign_key "promo_codes", "semos_redemptions"
  add_foreign_key "promo_codes", "training_types"
  add_foreign_key "public_links", "recordings"
  add_foreign_key "public_links", "users", column: "creator_id"
  add_foreign_key "push_subscriptions", "users"
  add_foreign_key "question_participants", "recordings", column: "question_recording_id"
  add_foreign_key "question_participants", "users"
  add_foreign_key "reads", "recordings"
  add_foreign_key "reads", "users"
  add_foreign_key "recording_references", "recordings", column: "source_recording_id"
  add_foreign_key "recording_references", "recordings", column: "target_recording_id"
  add_foreign_key "recording_visits", "recordings"
  add_foreign_key "recording_visits", "users"
  add_foreign_key "recordings", "recordings", column: "parent_id"
  add_foreign_key "recordings", "users", column: "creator_id"
  add_foreign_key "recordings", "users", column: "spotlighted_by_id"
  add_foreign_key "registration_packs", "participants", on_delete: :cascade
  add_foreign_key "registration_packs", "training_packs"
  add_foreign_key "retrospectives", "users", column: "facilitator_id"
  add_foreign_key "revenue_allocations", "projects"
  add_foreign_key "revenue_allocations", "revenues"
  add_foreign_key "revenue_lines", "revenues"
  add_foreign_key "revenues", "contacts"
  add_foreign_key "revenues", "hubs"
  add_foreign_key "revenues", "poles"
  add_foreign_key "revenues", "projects"
  add_foreign_key "revenues", "shop_sales", on_delete: :nullify
  add_foreign_key "revenues", "structures"
  add_foreign_key "revenues", "subsidies"
  add_foreign_key "revenues", "transactions", column: "cash_transaction_id", on_delete: :nullify
  add_foreign_key "sales_invoice_lines", "revenues", column: "advance_revenue_id"
  add_foreign_key "sales_invoice_lines", "sales_invoices"
  add_foreign_key "sales_invoices", "contacts"
  add_foreign_key "sales_invoices", "hubs"
  add_foreign_key "sales_invoices", "poles"
  add_foreign_key "sales_invoices", "revenues"
  add_foreign_key "sales_invoices", "sales_invoices", column: "credited_invoice_id"
  add_foreign_key "sales_invoices", "structures"
  add_foreign_key "sales_invoices", "users", column: "created_by_id"
  add_foreign_key "sales_invoices", "users", column: "issued_by_id"
  add_foreign_key "sales_invoices", "users", column: "sent_by_id"
  add_foreign_key "saved_messages", "hubs"
  add_foreign_key "saved_messages", "personal_reminders", on_delete: :nullify
  add_foreign_key "saved_messages", "users"
  add_foreign_key "schedule_entries", "agenda_items", column: "current_agenda_item_id", on_delete: :nullify
  add_foreign_key "schedule_entries", "meeting_types"
  add_foreign_key "schedule_entries", "poles", on_delete: :nullify
  add_foreign_key "schedule_entries", "users", column: "cancelled_by_id"
  add_foreign_key "schedule_entries", "users", column: "minutes_edited_by_id", on_delete: :nullify
  add_foreign_key "schedule_entries", "users", column: "recap_summary_edited_by_id", on_delete: :nullify
  add_foreign_key "schedule_entry_organizers", "schedule_entries"
  add_foreign_key "schedule_entry_organizers", "users"
  add_foreign_key "schedule_entry_participants", "schedule_entries"
  add_foreign_key "schedule_entry_participants", "users"
  add_foreign_key "semos_accounts", "hubs"
  add_foreign_key "semos_accounts", "members"
  add_foreign_key "semos_accounts", "poles"
  add_foreign_key "semos_charter_acceptances", "hubs"
  add_foreign_key "semos_charter_acceptances", "members"
  add_foreign_key "semos_entries", "semos_accounts", column: "credit_account_id"
  add_foreign_key "semos_entries", "semos_accounts", column: "debit_account_id"
  add_foreign_key "semos_entries", "semos_entries", column: "reversed_entry_id"
  add_foreign_key "semos_entries", "semos_policies", column: "policy_id"
  add_foreign_key "semos_entries", "users", column: "created_by_id"
  add_foreign_key "semos_flags", "hubs"
  add_foreign_key "semos_flags", "timesheets", on_delete: :nullify
  add_foreign_key "semos_flags", "users"
  add_foreign_key "semos_flags", "users", column: "reviewed_by_id"
  add_foreign_key "semos_outlets", "hubs"
  add_foreign_key "semos_outlets", "poles"
  add_foreign_key "semos_outlets", "training_types"
  add_foreign_key "semos_outlets", "users", column: "created_by_id"
  add_foreign_key "semos_policies", "hubs"
  add_foreign_key "semos_policies", "users", column: "created_by_id"
  add_foreign_key "semos_redemptions", "hubs"
  add_foreign_key "semos_redemptions", "members"
  add_foreign_key "semos_redemptions", "semos_accounts", column: "account_id"
  add_foreign_key "semos_redemptions", "semos_entries", column: "entry_id"
  add_foreign_key "semos_redemptions", "semos_outlets", column: "outlet_id"
  add_foreign_key "semos_redemptions", "users", column: "cancelled_by_id"
  add_foreign_key "semos_redemptions", "users", column: "honored_by_id"
  add_foreign_key "semos_transfer_requests", "members"
  add_foreign_key "semos_transfer_requests", "semos_entries"
  add_foreign_key "session_feedbacks", "contacts"
  add_foreign_key "session_feedbacks", "schedule_entries"
  add_foreign_key "session_program_items", "projects", on_delete: :cascade
  add_foreign_key "sessions", "users"
  add_foreign_key "shop_products", "hubs"
  add_foreign_key "shop_sale_items", "shop_products", on_delete: :nullify
  add_foreign_key "shop_sale_items", "shop_sales"
  add_foreign_key "shop_sales", "contacts", on_delete: :nullify
  add_foreign_key "shop_sales", "hubs"
  add_foreign_key "structures", "hubs"
  add_foreign_key "subscriptions", "users"
  add_foreign_key "subsidies", "contacts", column: "funder_id"
  add_foreign_key "subsidies", "hubs"
  add_foreign_key "subsidies", "poles"
  add_foreign_key "subsidies", "projects"
  add_foreign_key "subsidies", "structures"
  add_foreign_key "tags", "hubs"
  add_foreign_key "terranova_links", "hubs", on_delete: :cascade
  add_foreign_key "terranova_links", "users", column: "connected_by_id", on_delete: :nullify
  add_foreign_key "thread_reads", "users"
  add_foreign_key "thread_unfollows", "users"
  add_foreign_key "timesheets", "mileage_claims"
  add_foreign_key "timesheets", "schedule_entries", on_delete: :nullify
  add_foreign_key "timesheets", "users"
  add_foreign_key "todo_assignments", "todos"
  add_foreign_key "todo_assignments", "users"
  add_foreign_key "todo_assignments", "users", column: "assigner_id"
  add_foreign_key "todo_completion_watchers", "todos"
  add_foreign_key "todo_completion_watchers", "users"
  add_foreign_key "todolist_group_grants", "groups", on_delete: :cascade
  add_foreign_key "todolist_group_grants", "recordings", on_delete: :cascade
  add_foreign_key "todolist_template_items", "todolist_templates"
  add_foreign_key "todolist_templates", "hubs"
  add_foreign_key "todolist_templates", "users", column: "creator_id"
  add_foreign_key "todolists", "schedule_entries", on_delete: :nullify
  add_foreign_key "todolists", "users", column: "responsible_id", on_delete: :nullify
  add_foreign_key "todos", "todos", column: "series_id"
  add_foreign_key "todos", "users", column: "completer_id"
  add_foreign_key "tools", "projects"
  add_foreign_key "tools", "recordings", column: "root_recording_id", on_delete: :nullify
  add_foreign_key "training_holidays", "hubs"
  add_foreign_key "training_location_photos", "training_locations"
  add_foreign_key "training_locations", "hubs"
  add_foreign_key "training_message_recipients", "participants"
  add_foreign_key "training_message_recipients", "training_messages"
  add_foreign_key "training_messages", "hubs"
  add_foreign_key "training_messages", "projects"
  add_foreign_key "training_messages", "training_messages", column: "source_message_id"
  add_foreign_key "training_messages", "users", column: "author_id"
  add_foreign_key "training_messages", "workflow_runs", on_delete: :nullify
  add_foreign_key "training_pack_items", "participant_categories", on_delete: :cascade
  add_foreign_key "training_pack_items", "training_packs", on_delete: :cascade
  add_foreign_key "training_types", "hubs"
  add_foreign_key "transactions", "cash_accounts"
  add_foreign_key "transactions", "coda_imports", on_delete: :nullify
  add_foreign_key "up_next_items", "recordings"
  add_foreign_key "up_next_items", "users"
  add_foreign_key "upload_transcriptions", "documents", on_delete: :nullify
  add_foreign_key "upload_transcriptions", "uploads"
  add_foreign_key "upload_transcriptions", "users", column: "created_by_id"
  add_foreign_key "upload_versions", "uploads"
  add_foreign_key "upload_versions", "users", column: "author_id"
  add_foreign_key "user_email_aliases", "users"
  add_foreign_key "users", "members"
  add_foreign_key "vat_adjustments", "hubs"
  add_foreign_key "vat_adjustments", "structures"
  add_foreign_key "vat_adjustments", "users", column: "created_by_id"
  add_foreign_key "vat_declarations", "hubs"
  add_foreign_key "vat_declarations", "structures"
  add_foreign_key "vat_declarations", "users", column: "filed_by_id"
  add_foreign_key "vault_group_grants", "groups"
  add_foreign_key "vault_group_grants", "recordings"
  add_foreign_key "voice_prints", "hubs"
  add_foreign_key "voice_prints", "users"
  add_foreign_key "volunteer_allowances", "expenses", on_delete: :nullify
  add_foreign_key "volunteer_allowances", "hubs"
  add_foreign_key "volunteer_allowances", "structures"
  add_foreign_key "volunteer_allowances", "users"
  add_foreign_key "volunteer_allowances", "users", column: "created_by_id"
  add_foreign_key "workflow_actions", "workflow_steps", on_delete: :cascade
  add_foreign_key "workflow_runs", "hubs"
  add_foreign_key "workflow_runs", "projects", on_delete: :cascade
  add_foreign_key "workflow_runs", "workflow_actions", on_delete: :nullify
  add_foreign_key "workflow_runs", "workflow_steps", on_delete: :nullify
  add_foreign_key "workflow_steps", "hubs"
  add_foreign_key "workflow_steps", "training_types", on_delete: :cascade
  add_foreign_key "worksite_photo_links", "recordings", column: "subject_recording_id"
end
