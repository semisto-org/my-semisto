# 2026-10-21 — d'où vient une recette quand l'app EST sa pièce justificative :
# « comptoir » (vente du shop), « inscription » (paiement d'une inscription
# Academy), « cotisation » (paiement d'une cotisation). Vide = pièce externe,
# qui attend un justificatif. Reprise depuis les marqueurs existants.
class AddOrigineInterneToRevenues < ActiveRecord::Migration[8.1]
  def up
    add_column :revenues, :origine_interne, :string
    execute <<~SQL
      UPDATE revenues SET origine_interne = CASE
        WHEN shop_sale_id IS NOT NULL THEN 'comptoir'
        WHEN registration_income THEN 'inscription'
        WHEN category = 'Cotisations' AND name LIKE 'Cotisation %' THEN 'cotisation'
      END
    SQL
  end

  def down
    remove_column :revenues, :origine_interne
  end
end
