class AddCreatedAtIdIndexToEvents < ActiveRecord::Migration[8.1]
  # #802 — le fil d'activité se lit par CURSEUR : « les événements strictement
  # avant (created_at, id) », triés décroissants. C'est exactement la forme que
  # cet index sert. Il n'y en avait aucun sur `created_at` seul — seulement
  # `(bucket_id, created_at)`, qui ne sert pas un fil tous-projets.
  #
  # `(created_at DESC, id DESC)` et non `(created_at, id)` : la comparaison de
  # rangée `(created_at, id) < (?, ?)` combinée au `ORDER BY … DESC` se lit d'un
  # seul balayage dans ce sens-là.
  def change
    add_index :events, [ :created_at, :id ], order: { created_at: :desc, id: :desc },
              name: "index_events_on_created_at_and_id_desc"
  end
end
