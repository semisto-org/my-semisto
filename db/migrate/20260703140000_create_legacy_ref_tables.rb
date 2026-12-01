# ISC-226/227 — socle commun de la migration en étrangleur depuis l'ancienne app.
# `legacy_refs` = mapping idempotent (ancienne clé → nouvel enregistrement) ;
# `legacy_unresolved_refs` = FK vers un domaine pas encore importé, gardées pour
# la passe de réconciliation (ISC-227) — jamais perdues silencieusement.
#
# Réversibilité : le `down` ne supprime QUE ces tables de mapping (schéma). Il
# n'annule PAS les données enrichies dans les tables de domaine (prod vivante) —
# un merge appliqué en prod n'est pas réversible par construction.
class CreateLegacyRefTables < ActiveRecord::Migration[8.1]
  def change
    create_table :legacy_refs do |t|
      t.string :legacy_table, null: false
      t.string :legacy_id, null: false
      t.string :new_type, null: false
      t.bigint :new_id, null: false
      t.timestamps
    end
    add_index :legacy_refs, %i[legacy_table legacy_id], unique: true, name: "index_legacy_refs_uniqueness"
    add_index :legacy_refs, %i[new_type new_id]

    create_table :legacy_unresolved_refs do |t|
      t.string :from_table, null: false       # table legacy qui porte la FK
      t.string :from_legacy_id, null: false    # ligne legacy source
      t.string :fk_column, null: false         # colonne FK non résolue
      t.string :target_table, null: false      # table legacy cible (pas encore importée)
      t.string :target_legacy_id, null: false  # clé legacy cible attendue
      t.timestamps
    end
    add_index :legacy_unresolved_refs,
              %i[from_table from_legacy_id fk_column],
              unique: true, name: "index_legacy_unresolved_uniqueness"
  end
end
