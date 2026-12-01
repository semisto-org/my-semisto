# Academio — inscription publique : chaque liste de participants porte un jeton
# d'inscription tokenisé (has_secure_token). L'URL publique /inscription/:token rend le
# formulaire ; le jeton ne donne PAS accès au viewer générique (pas de fuite de la liste
# des inscrits). Distinct de PublicLink (lecture seule) — c'est un chemin d'ÉCRITURE dédié.
class AddRegistrationTokenToParticipantLists < ActiveRecord::Migration[8.1]
  def change
    add_column :participant_lists, :registration_token, :string
    add_index :participant_lists, :registration_token, unique: true
  end
end
