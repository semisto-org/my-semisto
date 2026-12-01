# 2026-10-28 (Michael) — la date d'anniversaire, jour et mois SANS année :
# on la fête sur le calendrier du hub, on ne calcule l'âge de personne.
class AddBirthdayToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :birthday_day, :integer
    add_column :users, :birthday_month, :integer
  end
end
