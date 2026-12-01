class CreateConceptioSiteAnalysis < ActiveRecord::Migration[8.1]
  def change
    # 7b.4-V1.x T1 (ISC-512→516) — l'amont : ce qu'on observe avant de dessiner.
    # Cinq recordables, tous rattachés au projet design par la spine (le
    # `bucket_id` du Recording) : aucune FK projet ici.

    # ISC-512 — l'analyse de site, une par projet. Les 12 sections vivent dans un
    # seul JSONB (`sections`) au lieu de 12 colonnes comme le legacy : la trame
    # évolue par référentiel (SiteAnalysisSections), pas par migration.
    create_table :site_analyses do |t|
      t.jsonb :sections, null: false, default: {}
      t.boolean :water_access
      t.timestamps
    end

    # ISC-513 — un item de la trame méthodologique Semisto, coché par projet.
    # `node_key` = chemin ("etape/sous-section/item"), stable par contrat.
    create_table :methodology_items do |t|
      t.string :node_key, null: false
      t.string :status, null: false, default: "todo"
      t.text :notes
      t.timestamps
    end

    # ISC-514 — l'entrevue du porteur, une par projet.
    create_table :interviews do |t|
      t.jsonb :responses, null: false, default: {}
      t.text :notes
      t.timestamps
    end

    # ISC-515 — une note d'observation prise sur le terrain, géolocalisée.
    create_table :observation_notes do |t|
      t.text :body
      t.datetime :captured_at
      t.decimal :latitude, precision: 10, scale: 6
      t.decimal :longitude, precision: 10, scale: 6
      t.timestamps
    end

    # ISC-516 — un échantillon de sol prélevé sur le site.
    create_table :soil_samples do |t|
      t.integer :depth_cm
      t.string :lab_status, null: false, default: "pending"
      t.string :location_label
      t.boolean :pollutant_flag, null: false, default: false
      t.jsonb :results, null: false, default: {}
      t.timestamps
    end
  end
end
