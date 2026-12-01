class CreatePlanPublications < ActiveRecord::Migration[8.1]
  def change
    create_table :plan_publications do |t|
      # L'URL publique. UNIQUE GLOBALEMENT (tous hubs confondus) : une adresse
      # `design.semisto.org/:slug` ne porte aucun hub, elle ne peut donc pas
      # être désambiguïsée après coup.
      t.string :slug, null: false
      # La version PUBLIÉE — un `DesignVersion` nommé. Republier en change la
      # valeur ; le slug, lui, ne bouge pas (décision Michael 2026-09-19).
      t.bigint :design_version_id, null: false
      # Le projet design. Dénormalisé depuis la spine pour qu'un index PARTIEL
      # puisse tenir l'invariant « au plus une publication active par design »
      # dans PostgreSQL, et pas seulement dans Ruby.
      t.bigint :design_project_id, null: false
      # Réglages de la carte : fond, caméra, patches, titre, intro.
      t.jsonb :settings, null: false, default: {}
      # Les slugs abandonnés, horodatés : un flyer imprimé ne meurt pas d'un
      # renommage — l'ancienne adresse redirige 301 pendant 30 jours.
      t.jsonb :previous_slugs, null: false, default: []
      t.datetime :published_at
      t.datetime :unpublished_at

      t.timestamps
    end

    add_index :plan_publications, :slug, unique: true
    add_index :plan_publications, :design_version_id
    add_index :plan_publications, :previous_slugs, using: :gin
    add_index :plan_publications, :design_project_id, unique: true,
              where: "unpublished_at IS NULL", name: "index_plan_publications_one_active_per_design"
  end
end
