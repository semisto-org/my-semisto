class AddArchiveRequestedAtToVaults < ActiveRecord::Migration[8.1]
  # ISC-158 — l'état « archive en préparation » doit être une VÉRITÉ du modèle,
  # pas un message de flash. Sans horodatage de la demande, la page ne peut pas
  # distinguer « aucune archive n'a jamais été demandée » de « une archive est en
  # train de se construire » — et c'est exactement ce qui rendait l'attente
  # muette : on annonçait une préparation que rien ne pouvait plus démentir.
  def change
    add_column :vaults, :archive_requested_at, :datetime
  end
end
