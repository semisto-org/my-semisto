# Colonnes du tableau botanique choisies par le membre, et date du dernier audit
# des fiches par Nova.
#
# La configuration de colonnes vit en BASE et non dans le navigateur : un
# concepteur ouvre la base depuis son bureau puis depuis son portable sur le
# terrain, et retrouver ses colonnes fait partie de « c'est mon outil ».
class AddDatabasePreferencesToMembers < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :plant_table_columns, :jsonb, default: [], null: false
    # `audited_at` existe déjà sur les trois fiches (héritage de l'import) ; on
    # ajoute seulement de quoi dire QUI a audité, pour que la fiche puisse
    # l'annoncer sans deviner.
    add_column :plant_species, :audited_by, :string
    add_column :plant_genera, :audited_by, :string
    add_column :plant_varieties, :audited_by, :string
  end
end
