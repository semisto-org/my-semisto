# Reprise du legacy `revenues.contribution_semisto_amount` : la part d'une recette
# reversée au fonctionnement de Semisto ASBL. Simple montant porté par la recette —
# aucune écriture comptable dérivée (pas de transaction générée), c'est un indicateur.
# Le backfill des valeurs legacy vit dans script/backfill_legacy_contribution.rb
# (dry-run par défaut, lancé à la main).
class AddContributionToRevenues < ActiveRecord::Migration[8.1]
  def change
    add_column :revenues, :contribution_cents, :bigint, null: false, default: 0
  end
end
