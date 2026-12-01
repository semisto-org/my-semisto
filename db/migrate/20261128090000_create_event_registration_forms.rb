# 2026-11-27 (Michael) — l'INSCRIPTION PUBLIQUE à un événement : chantiers
# participatifs, journées ouvertes aux bénévoles. Un formulaire par événement,
# activable, avec son titre, son descriptif, des champs personnalisés et sa page
# de remerciement ; puis les inscriptions elles-mêmes.
class CreateEventRegistrationForms < ActiveRecord::Migration[8.1]
  def change
    create_table :event_registration_forms do |t|
      t.references :schedule_entry, null: false, foreign_key: true, index: { unique: true }
      t.boolean :enabled, default: false, null: false
      t.string :token, null: false
      t.string :title
      t.string :phone_requirement, default: "optional", null: false
      t.jsonb :fields, default: [], null: false
      t.string :submit_label
      t.string :thank_you_title
      t.timestamps
    end
    add_index :event_registration_forms, :token, unique: true

    create_table :event_registrations do |t|
      t.references :event_registration_form, null: false, foreign_key: true
      t.string :first_name, null: false
      t.string :last_name, null: false
      t.string :email, null: false
      t.string :phone
      t.jsonb :answers, default: {}, null: false
      t.string :token, null: false
      t.datetime :cancelled_at
      t.datetime :confirmation_sent_at
      t.datetime :reminder_sent_at
      t.datetime :checked_in_at
      t.datetime :excused_at
      t.datetime :thanked_at
      t.timestamps
    end
    add_index :event_registrations, :token, unique: true
    add_index :event_registrations, "event_registration_form_id, lower(email)",
              unique: true, where: "cancelled_at IS NULL", name: "index_event_registrations_active_email"
  end
end
