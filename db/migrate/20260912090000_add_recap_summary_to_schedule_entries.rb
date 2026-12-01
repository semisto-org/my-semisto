# ISC-1091 (#1173) — LE RÉSUMÉ NARRATIF de « La dernière fois ».
#
# Deux colonnes, sur le modèle exact des `nova_minutes_*` déjà là : le texte, et
# quand il a été produit. Nullable, et c'est le point — toutes les réunions
# antérieures à cette issue n'en ont pas, et `MeetingRecap#summary` sait s'en
# passer (repli déterministe sur les deux premiers paragraphes du compte rendu).
# Aucune reprise de données, donc, et rien de destructif.
class AddRecapSummaryToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :schedule_entries, :recap_summary, :text
    add_column :schedule_entries, :recap_summary_at, :datetime
  end
end
