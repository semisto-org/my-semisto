# ISC-618 (#775) — les savoirs de Nova vivent EN BASE.
#
# Jusqu'ici ils ne vivaient que dans des dépôts GitHub (ISC-34), avec deux
# conséquences que Michael a tranchées le 2026-08-20 : les membres de Semisto ne
# sont pas informaticiens — corriger un tarif ne peut pas passer par une pull
# request — et le chargement était un appel réseau PAR MESSAGE.
#
# `hub_id` NULLABLE : même régime que `nova_skill_repos`. NULL = savoir GLOBAL,
# hérité par tous les hubs ; une ligne de hub s'y ajoute pour ce hub-là.
#
# Pas de colonne `body` : le corps est un ActionText, pour être édité en Lexxy
# dans les écrans à venir (décision de l'issue, ne pas réarbitrer).
#
# Pas de colonne `position` non plus : tri par titre. Un ordre manuel serait une
# affordance de plus à construire dans chaque écran, pour un catalogue qu'on lit
# rarement en entier.
class CreateNovaSkills < ActiveRecord::Migration[8.1]
  def change
    create_table :nova_skills do |t|
      t.references :hub, null: true, foreign_key: true
      t.string :title, null: false
      # « Quand l'utiliser », une phrase. Stocké et injecté DÈS MAINTENANT même
      # s'il ne sert pas encore au routage : c'est lui qui permettra plus tard de
      # ne charger qu'un sommaire, sans rien réécrire.
      t.string :usage
      t.boolean :enabled, null: false, default: true
      t.timestamps
    end
  end
end
