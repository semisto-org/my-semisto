# ISC-1147/1150 (#1183) — LES DEUX JOINTURES DE « RÉAGIR ET TRIER ».
#
# `builder_votes` porte le « Moi aussi » : UNE ligne par personne et par demande
# (index unique), comptée par `votes_count` (la colonne existe depuis B1). C'est
# ce qui le distingue du boost, qui n'a aucune unicité par personne — le boost
# est une réaction, le vote est une voix.
#
# `builder_request_tags` relie une demande aux `Tag` du hub produit. Une
# jointure PAR USAGE, comme `contact_tags` : pas de tagging polymorphe (décision
# de la tranche). L'index unique empêche le même tag deux fois sur la même
# demande — sinon la pastille se dédoublerait à l'écran sans que rien ne le dise.
#
# `created_at` de `builder_votes` est INDEXÉ avec la demande : le tri
# « Tendance » compte les voix des sept derniers jours, et c'est la seule
# requête du Builder qui lit cette table autrement que par sa clé.
class CreateBuilderVotesAndTags < ActiveRecord::Migration[8.1]
  def change
    create_table :builder_votes do |t|
      t.references :builder_request, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.timestamps
      t.index %i[builder_request_id user_id], unique: true,
              name: "index_builder_votes_on_request_and_user"
      t.index %i[builder_request_id created_at],
              name: "index_builder_votes_on_request_and_created_at"
    end

    create_table :builder_request_tags do |t|
      t.references :builder_request, null: false, foreign_key: true
      t.references :tag, null: false, foreign_key: true
      t.timestamps
      t.index %i[builder_request_id tag_id], unique: true,
              name: "index_builder_request_tags_on_request_and_tag"
    end
  end
end
