# #1021 (ISC-860) — LA LIAISON projet ↔ groupe.
#
# On MATÉRIALISE, on ne calcule pas : la liaison PRODUIT et RETIRE des
# `ProjectMembership`, elle ne remplace pas l'appartenance. `project.members`
# est lu à 88 endroits hors vues, et `ProjectMembership` porte de l'état propre
# (étoile, notifications, dernière visite, abonnement aux salons) — une personne
# qui n'existerait que par calcul n'aurait rien de tout ça.
#
# La table ne porte donc que le lien lui-même, avec son unicité : lier deux fois
# le même groupe au même projet n'a aucun sens, et la base le dit avant le modèle.
class CreateProjectGroups < ActiveRecord::Migration[8.1]
  def change
    create_table :project_groups do |t|
      t.references :project, null: false, foreign_key: true
      t.references :group, null: false, foreign_key: true
      t.timestamps
    end
    add_index :project_groups, [ :project_id, :group_id ], unique: true
  end
end
