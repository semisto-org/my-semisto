# T8 Réunions (ISC-815, #997) — le CR reste dans `minutes` (D3) ; ce qui manque,
# c'est de savoir QUI l'a écrit et QUAND, pour le badge « Rédigé par Nova » et
# pour PROTÉGER un compte rendu écrit à la main.
#
#   • `nova_minutes_at` — l'horodatage de rédaction (nul = le CR n'est pas de
#     Nova, ou il n'y en a pas). C'est lui qui allume le badge.
#   • `nova_minutes_template` — le TITRE du gabarit appliqué, recopié : le
#     mockup l'affiche (« gabarit "Compte rendu Semisto" »), et un gabarit
#     renommé ou supprimé six mois plus tard ne doit pas réécrire l'histoire.
#   • `nova_minutes_digest` — l'empreinte du texte que Nova a écrit. Elle répond
#     à une question qu'aucun horodatage ne sait poser : « ce qui est là est-il
#     TOUJOURS ce que Nova a écrit, ou quelqu'un l'a-t-il retouché depuis ? ».
#     Une retouche humaine est du travail humain : re-rédiger par-dessus exige
#     alors la même confirmation qu'un CR entièrement écrit à la main.
class AddNovaMinutesToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :schedule_entries, :nova_minutes_at, :datetime
    add_column :schedule_entries, :nova_minutes_template, :string
    add_column :schedule_entries, :nova_minutes_digest, :string
  end
end
