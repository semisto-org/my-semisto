# ISC-1564 — les « Liens utiles » d'un type de réunion.
#
# Rattachés au TYPE, jamais à une édition : c'est ce qui fait qu'un lien posé
# une fois dans les Réglages du hub apparaît sur toutes les réunions de ce type,
# passées et à venir. Pas de `hub_id` : le hub est atteint par le type (même
# régime que les lignes d'une dépense), et un lien ne change jamais de type.
#
# `on_delete: :cascade` en plus du `dependent: :destroy` du modèle : un lien
# sans type n'a plus d'endroit où s'afficher, la base ne doit pas pouvoir le
# garder orphelin.
class CreateMeetingTypeLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :meeting_type_links do |t|
      t.references :meeting_type, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :label, null: false
      t.string :url, null: false
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :meeting_type_links, [ :meeting_type_id, :position ]
  end
end
