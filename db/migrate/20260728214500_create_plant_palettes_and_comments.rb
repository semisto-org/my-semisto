# Base de données botanique côté portail membre : palettes végétales personnelles
# (partageables) et commentaires de membres sur les fiches.
#
# Les palettes sont MEMBER-scopées et cross-hub : la botanique est globale (Planto,
# `scope_regime :global`), un membre compose donc sans notion de hub. Ne pas
# confondre avec `Palette`/`PaletteItem` (recordables d'un projet design, Conceptio) :
# ce sont deux objets différents — l'un est l'outil personnel d'un concepteur, l'autre
# la palette d'un projet client. D'où le préfixe `plant_`.
class CreatePlantPalettesAndComments < ActiveRecord::Migration[8.1]
  def change
    create_table :plant_palettes do |t|
      t.references :member, null: false, foreign_key: true
      t.string :name, null: false
      t.timestamps
    end

    create_table :plant_palette_entries do |t|
      t.references :palette, null: false, foreign_key: { to_table: :plant_palettes }
      t.references :species, null: false, foreign_key: { to_table: :plant_species }
      # Qui a ajouté l'espèce — une palette partagée garde la trace de chaque main.
      t.references :added_by, foreign_key: { to_table: :members }
      t.text :note, null: false, default: ""
      t.integer :position, null: false, default: 0
      t.timestamps
      t.index %i[palette_id species_id], unique: true
    end

    # Partage : le destinataire a les pleines permissions (exigence Michael) — la
    # seule chose qu'il ne peut pas faire est retirer le propriétaire.
    create_table :plant_palette_shares do |t|
      t.references :palette, null: false, foreign_key: { to_table: :plant_palettes }
      t.references :member, null: false, foreign_key: true
      t.references :shared_by, foreign_key: { to_table: :members }
      t.timestamps
      t.index %i[palette_id member_id], unique: true
    end

    # Commentaire d'un membre sur une espèce OU une variété (polymorphe, comme les
    # annexes botaniques existantes). Partagé et attribué : la base est un bien
    # commun de concepteurs, un retour d'expérience profite à tous.
    create_table :plant_comments do |t|
      t.references :target, polymorphic: true, null: false
      t.references :member, null: false, foreign_key: true
      t.text :body, null: false
      t.timestamps
    end
  end
end
