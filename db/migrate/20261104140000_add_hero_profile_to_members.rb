# 2026-11-04 — FOOD FOREST HEROES, étape 9 : « Mon positionnement ». Les
# réponses du membre au questionnaire (le même que le formulaire Tally du
# Welcome Day), le choix d'être prévenu des missions de ses chantiers, et la
# date à laquelle une mission a été annoncée (une seule fois).
class AddHeroProfileToMembers < ActiveRecord::Migration[8.1]
  def change
    change_table :members, bulk: true do |t|
      t.jsonb :hero_profile, null: false, default: {}
      t.boolean :hero_alerts, null: false, default: false
    end
    add_column :missions, :alerted_at, :datetime
  end
end
