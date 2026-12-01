# Écran « Demandes » de Conceptio — deux champs du pipeline design, dénormalisés
# sur le projet comme les autres design_* :
#   - design_next_step : la prochaine étape en toutes lettres (« relance par
#     Éric », « visite à planifier ») — l'info que la table Notion des demandes
#     portait et que rien ne portait ici ;
#   - design_received_on : la date d'ARRIVÉE de la demande. `created_at` ment
#     pour tout design importé (il date de l'import, pas de la demande).
class AddDesignPipelineFieldsToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :design_next_step, :string, null: false, default: ""
    add_column :projects, :design_received_on, :date
  end
end
