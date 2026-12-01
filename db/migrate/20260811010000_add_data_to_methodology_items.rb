class AddDataToMethodologyItems < ActiveRecord::Migration[8.1]
  def change
    # 7b.4-V1.x T2 (ISC-517) — le legacy porte `design_analysis_sections` :
    # des DONNÉES structurées libres attachées à une sous-section de la
    # méthodologie (tri des données, échelle de temps, ressources, systémique…).
    # Leur place naturelle est le nœud de trame lui-même, pas une table à part :
    # une donnée sans son point de méthode est une donnée sans contexte.
    add_column :methodology_items, :data, :jsonb, null: false, default: {}
  end
end
