# G1 Phase 14 (ISC-1083, #1172) — LE MIROIR GOOGLE d'un événement.
#
# Trois colonnes, et une seule porte l'idempotence : `google_event_id`. C'est
# elle qui fait qu'un second push MET À JOUR au lieu de créer un doublon dans
# l'agenda du compte `google@semisto.org` — sans elle, corriger une heure
# fabriquerait une seconde réunion. Les deux autres portent l'ÉCHEC, pour que la
# fiche puisse dire « la synchronisation a échoué » et le geste à refaire plutôt
# que de mentir en silence (ISC-1085).
class AddGoogleCalendarSyncToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :schedule_entries, :google_event_id, :string
    add_column :schedule_entries, :google_sync_failed_at, :datetime
    add_column :schedule_entries, :google_sync_error, :string
    add_index :schedule_entries, :google_event_id, where: "google_event_id IS NOT NULL"
  end
end
