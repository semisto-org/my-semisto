# 2026-10-24 (Michael) — le dernier seuil d'alerte « projet qui glisse vers une
# perte » pour lequel un ping est parti (watch / loss), pour ne pinguer qu'une
# fois par franchissement.
class AddDesignLossAlertLevelToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :design_loss_alert_level, :string
  end
end
