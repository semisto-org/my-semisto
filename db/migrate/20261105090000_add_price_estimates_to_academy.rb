# 2026-11-04 (Michael et Mohammad) — le CALCUL DU PRIX d'une activité Academy :
# les coûts prévus d'une session (`projects.price_estimate`) et le modèle de coûts
# de son type d'activité (`training_types.cost_model`), qui pré-remplit chaque
# nouvelle session. Même forme des deux côtés, lue par `PriceEstimate`.
class AddPriceEstimatesToAcademy < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :price_estimate, :jsonb, default: {}, null: false
    add_column :training_types, :cost_model, :jsonb, default: {}, null: false
  end
end
