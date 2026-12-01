# Phase 6b (parité Academy, inc. 2) — les champs RICHES de l'activité de formation,
# repris de legacy `academy_trainings`. L'activité EST le projet kind:academy
# (invariant ISA) → ses attributs vivent sur `projects`, nullable/à défaut (n'ont de
# sens que pour kind:academy, comme training_type_id/location_id déjà en place).
# Métier uniquement — EXCLUS : notion_*, punchpass_url, public/private_page_url,
# stripe_payment_intent_id (scories d'intégration, décision Michael 2026-07-04).
class AddAcademyFieldsToProjects < ActiveRecord::Migration[8.1]
  def change
    change_table :projects, bulk: true do |t|
      t.string  :academy_status, default: "idea", null: false            # idea→planned→confirmed→done→cancelled
      t.integer :price_cents, default: 0, null: false
      t.integer :deposit_cents, default: 0, null: false
      t.decimal :vat_rate, precision: 5, scale: 2, default: "0.0", null: false
      t.integer :max_participants, default: 0, null: false               # 0 = illimité
      t.string  :registration_mode, default: "open", null: false         # open/invite/closed
      t.boolean :requires_accommodation, default: false, null: false
      t.boolean :share_participant_directory, default: false, null: false
      t.jsonb   :checklist, default: [], null: false                     # [{ "label", "done" }]
      t.text    :coordinator_note, default: "", null: false
      t.text    :activity_feedback, default: "", null: false             # bilan post-activité
      t.jsonb   :facilitator_ids, default: [], null: false               # animateurs de CETTE activité
      t.boolean :documents_sent, default: false, null: false
      t.boolean :expenses_received, default: false, null: false
      t.string  :photo_album_url, default: "", null: false
    end
  end
end
