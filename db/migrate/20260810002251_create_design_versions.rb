# 7b.4-V1 T7c (ISC-504, D9) — une version du plan : snapshot jsonb (géométrie +
# données métier — patches, compositions, marqueurs, palette, calques,
# calibration — jamais les commentaires ni la caméra), métriques figées au
# moment de la sauvegarde. Le NOM vit sur le Recording (title) — le renommage
# est un update de titre, comme partout.
class CreateDesignVersions < ActiveRecord::Migration[8.1]
  def change
    create_table :design_versions do |t|
      t.string :kind, null: false, default: "named"
      t.text :note
      t.jsonb :snapshot, null: false, default: {}
      t.jsonb :metrics, null: false, default: {}
      t.timestamps
    end
  end
end
