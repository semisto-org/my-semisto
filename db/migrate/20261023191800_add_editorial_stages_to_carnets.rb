# 2026-10-23 — Carnets : le CIRCUIT ÉDITORIAL (Michael). Une proposition de
# membre n'est plus un PDF fini mais un SUJET, qui avance par étapes :
#   topic_proposed → topic_approved → manuscript_submitted ⇄ changes_requested
#   → in_design → published (ou declined)
# Le manuscrit de l'auteur (`manuscript`, remplacé à chaque nouvelle version)
# est distinct du carnet mis en forme (`pdf`), que le graphiste dépose.
# L'équipe éditoriale du hub : des relecteurs (un binôme) et un graphiste.
class AddEditorialStagesToCarnets < ActiveRecord::Migration[8.1]
  def up
    add_column :carnets, :stage, :string
    add_column :carnets, :review_note, :text
    add_column :carnets, :manuscript_version, :integer, null: false, default: 0
    add_column :carnets, :stage_changed_at, :datetime

    create_table :carnet_team_members do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true
      # reviewer (relecteur) · designer (graphiste)
      t.string :role, null: false
      t.timestamps
    end
    add_index :carnet_team_members, %i[hub_id role member_id], unique: true

    # Les propositions déjà envoyées (#1641, un PDF joint) : en ligne, déclinées,
    # ou leur PDF devient le manuscrit à relire.
    execute <<~SQL
      UPDATE carnets SET stage = 'published', stage_changed_at = published_at
        WHERE proposed_by_id IS NOT NULL AND published_at IS NOT NULL;
      UPDATE carnets SET stage = 'declined', stage_changed_at = declined_at
        WHERE proposed_by_id IS NOT NULL AND published_at IS NULL AND declined_at IS NOT NULL;
      UPDATE active_storage_attachments SET name = 'manuscript'
        WHERE record_type = 'Carnet' AND name = 'pdf' AND record_id IN (
          SELECT id FROM carnets WHERE proposed_by_id IS NOT NULL AND published_at IS NULL AND declined_at IS NULL);
      UPDATE carnets SET stage = 'manuscript_submitted', manuscript_version = 1, stage_changed_at = updated_at
        WHERE proposed_by_id IS NOT NULL AND published_at IS NULL AND declined_at IS NULL;
    SQL
  end

  def down
    drop_table :carnet_team_members
    remove_column :carnets, :stage
    remove_column :carnets, :review_note
    remove_column :carnets, :manuscript_version
    remove_column :carnets, :stage_changed_at
  end
end
