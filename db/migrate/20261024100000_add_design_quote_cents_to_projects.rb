# 2026-10-24 (Michael) — les offres se font désormais dans Semisto Terranova
# (le Designer), mais un projet de design doit TOUJOURS pouvoir porter le
# montant de son devis pour le reporting, même sans carte du Designer. Montant
# HT, en cents ; nul = rien de saisi (l'offre acceptée lue ailleurs fait foi).
class AddDesignQuoteCentsToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :design_quote_cents, :integer
  end
end
