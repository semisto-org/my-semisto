# #1018 (ISC-856/857) — LE JOURNAL DISTINGUE L'AUTOMATIQUE DU MANUEL.
#
# Jusqu'ici une ligne du journal ne pouvait vouloir dire qu'une chose : « le
# cycle de vie a envoyé cet email, une fois pour toutes ». Le lien de paiement
# envoyé à la main n'y figurait pas, et le renvoi d'une confirmation n'avait
# nulle part où s'écrire — un envoi manuel se REPÈTE, alors que l'idempotence
# des envois automatiques interdit justement la répétition.
#
# `manual` (défaut false) porte cette différence. Additif : toutes les lignes
# existantes sont des envois automatiques, et le sont restées.
class AddManualToAcademyEmailDeliveries < ActiveRecord::Migration[8.1]
  def change
    add_column :academy_email_deliveries, :manual, :boolean, default: false, null: false
  end
end
