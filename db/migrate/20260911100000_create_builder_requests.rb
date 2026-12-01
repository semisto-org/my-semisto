# Terranova Builder — B1 (#1181, ISC-1131/1132). La table d'une DEMANDE, et le
# singleton du projet qui les héberge.
#
# UNE SEULE migration de structure pour tout l'epic (#1180) : les colonnes que
# B3→B6 consommeront (votes, fusion, résolution de l'auteur, liens GitHub,
# import Tally) naissent ici. Découper le schéma en six morceaux ferait porter à
# chaque tranche un `ALTER TABLE` en production pour une colonne dont personne ne
# discute — le coût est réel, le bénéfice nul.
#
# Le titre n'est PAS ici : il vit sur le `Recording`, comme pour tout recordable
# de la spine. La description non plus : c'est un rich text ActionText (pièces
# jointes comprises), tout comme `builder_notes`.
class CreateBuilderRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :builder_requests do |t|
      # Ce qu'on demande (🐛 bug, 🎯 besoin, 💡 idée, ❓ question) et où ça en est.
      t.string :kind, null: false
      t.string :status, null: false, default: "new"
      t.datetime :status_changed_at

      # Le contexte de capture (rempli par la modale de B2 ; l'API l'accepte dès
      # maintenant, à la création seulement).
      t.text :page_url
      t.string :route      # "controller#action"
      t.string :screen     # l'écran NOMMÉ (B2)
      t.string :interface  # la lentille d'où part la demande
      t.references :origin_hub, null: true, foreign_key: { to_table: :hubs }
      t.text :user_agent
      t.string :viewport

      # « Moi aussi » (B3) — compteur dénormalisé, alimenté par `BuilderVote`.
      t.integer :votes_count, null: false, default: 0

      # Le refus est MOTIVÉ (B4) ; la fusion pointe la demande qui survit (B3).
      t.text :declined_reason
      t.references :merged_into, null: true, foreign_key: { to_table: :builder_requests }

      # « Résolu pour toi ? » (B4) — la réponse de l'auteur, et quand.
      t.string :author_resolution # confirmed | rejected | nil
      t.datetime :resolved_at

      # La livraison (B6) : quand, et sur quelle révision déployée.
      t.datetime :delivered_at
      t.string :delivered_revision

      # La boucle GitHub (B6).
      t.integer :github_issue_number
      t.string :github_issue_url
      t.integer :github_pr_number
      t.datetime :github_synced_at

      # Le triage de Nova (B5).
      t.datetime :triaged_at

      # L'import Tally (B2) : idempotent par construction — deux passages de
      # l'import ne peuvent pas créer deux fois la même soumission.
      t.string :tally_submission_id

      t.timestamps
    end

    add_index :builder_requests, :status
    add_index :builder_requests, :kind
    add_index :builder_requests, :tally_submission_id, unique: true,
              where: "tally_submission_id IS NOT NULL",
              name: "index_builder_requests_on_tally_submission_id"

    # ISC-1131 — le projet builder est un SINGLETON GLOBAL, pas un singleton par
    # hub : il n'y a qu'un seul produit, donc une seule feuille de route. Même
    # patron que le QG (`index_projects_single_hq_per_hub`), sans la colonne de
    # hub — l'index partiel porte sur une expression constante.
    #
    # La validation modèle (`Project#single_builder`) dit la même chose en
    # français ; l'index est ce qui tient quand deux écritures se croisent.
    add_index :projects, :kind, unique: true, where: "kind = 'builder'",
              name: "index_projects_single_builder"
  end
end
