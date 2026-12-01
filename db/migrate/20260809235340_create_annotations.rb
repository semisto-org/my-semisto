# 7b.4-V1 T7a (ISC-501) — les commentaires ancrés au plan : successeur direct
# du legacy design_annotations (auteur, texte, x/y, résolu). L'auteur et
# l'horodatage vivent sur le Recording ; le fil de réponses est la spine
# standard (Comments) — rien de parallèle.
class CreateAnnotations < ActiveRecord::Migration[8.1]
  def change
    create_table :annotations do |t|
      t.text :body, null: false
      t.decimal :x, precision: 6, scale: 5, null: false
      t.decimal :y, precision: 6, scale: 5, null: false
      t.boolean :resolved, default: false, null: false
      t.timestamps
    end
  end
end
