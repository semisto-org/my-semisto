# 7b.4-V1 T3 (ISC-494/497) — le statut par specimen (Proposé/Validé/Écarté,
# PRD §6.2) nourrit la règle d'alerte `Statut` et filtre le rail Concept ; la
# densité cible (/m²) pré-remplit la quantité au drop (D5 : quantité maître,
# densité calculée — la cible n'est qu'une aide de saisie, jamais la vérité).
class AddCompositionFieldsToPaletteItems < ActiveRecord::Migration[8.1]
  def change
    add_column :palette_items, :status, :string, default: "proposed", null: false
    add_column :palette_items, :target_density, :decimal, precision: 6, scale: 2
  end
end
