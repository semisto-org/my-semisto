# 7b.4-V1 T5 (ISC-505/509, D1/D2) — le cycle de vie d'un design : la phase
# COURANTE dénormalisée sur le projet (lister/filtrer sans jointure — la vérité
# historique vit dans les recordables PhaseTransition), la surface du terrain
# (badge du header éditeur + chiffres de la fiche), et la table des transitions.
class AddDesignLifecycleToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :design_phase, :string
    add_column :projects, :design_area_m2, :decimal, precision: 10, scale: 1

    create_table :phase_transitions do |t|
      t.string :from_phase
      t.string :to_phase, null: false
      t.text :note
      t.timestamps
    end

    # D1 — tout design vivant démarre en Réception ; l'import legacy (T9)
    # posera les vraies phases mappées.
    reversible do |dir|
      dir.up { execute "UPDATE projects SET design_phase = 'reception' WHERE kind = 'design' AND is_template = FALSE" }
    end
  end
end
