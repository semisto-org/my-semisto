# Veille de Nova — chaque lundi, Nova relit les projets qui l'ont activée et
# signale ce qui coince. `nova_watch` est le réglage du projet ;
# `nova_watch_ran_at` est le dernier passage, qui rend le job idempotent sur la
# semaine (un rejeu le même jour ne reposte rien).
#
# Renumérotée 060000 → 060100 le 2026-10-07 : #1469 avait pris la même version
# (registration_income), et le db:prepare de prod refusait de booter.
# `if_not_exists:` parce qu'une base a pu la recevoir sous l'ancien numéro.
class AddNovaWatchToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :nova_watch, :boolean, default: false, null: false, if_not_exists: true
    add_column :projects, :nova_watch_ran_at, :datetime, if_not_exists: true
  end
end
