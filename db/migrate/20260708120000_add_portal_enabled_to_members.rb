# P.0 (décision Michael 2026-07-08) — accès My Semisto en OPT-IN. Chaque Member
# porte un drapeau `portal_enabled` (défaut OFF) : le portail ne s'ouvre qu'aux
# membres explicitement activés (toggle admin, inscription publique, import legacy).
# `portal_enabled_at` horodate la (dernière) activation, nullable tant que jamais
# activé.
class AddPortalEnabledToMembers < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :portal_enabled, :boolean, null: false, default: false
    add_column :members, :portal_enabled_at, :datetime
  end
end
