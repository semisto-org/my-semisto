# #1062 (ISC-960) — « Mis en avant » : n'importe quel élément d'un projet se hisse
# sur la page de son projet. Le geste est COLLECTIF (une seule mise en avant par
# élément, visible de tout le monde) — d'où deux colonnes sur la SPINE plutôt
# qu'une table de jointure par personne, qui est le dessin du marque-page.
#
# `spotlighted_at` porte l'ORDRE d'affichage (ancienneté croissante, même
# convention que `Message#pinned_at`) autant que l'état. `spotlighted_by_id` dit
# qui l'a hissé : la trace vit dans l'activité, mais la mise en avant doit
# pouvoir nommer son auteur sans relire le journal — et c'est LUI que la
# validation d'appartenance au projet interroge.
#
# L'index de lecture est PARTIEL : la question posée est « les mis en avant de CE
# projet » — une poignée de lignes sur des centaines de milliers. Indexer la
# colonne entière ferait porter à chaque recording le coût d'un état que la quasi
# totalité n'a pas.
#
# `add_reference` plutôt qu'un `add_column` + `add_foreign_key` écrits à la main :
# le second ne se REVIENT pas (`remove_foreign_key :recordings, :users, column:`
# lève « Table 'recordings' has no foreign key for users » — mesuré). La référence
# se retire d'un bloc, colonne, index et clé étrangère compris.
class AddSpotlightToRecordings < ActiveRecord::Migration[8.1]
  def change
    add_column :recordings, :spotlighted_at, :datetime
    add_index :recordings, %i[bucket_id spotlighted_at],
              where: "spotlighted_at IS NOT NULL",
              name: "index_recordings_on_bucket_and_spotlighted_at"
    add_reference :recordings, :spotlighted_by, type: :bigint, null: true,
                  index: { where: "spotlighted_by_id IS NOT NULL" },
                  foreign_key: { to_table: :users }
  end
end
