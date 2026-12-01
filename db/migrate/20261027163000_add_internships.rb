# 2026-10-27 (Michael) — les stagiaires du Design Labs. Sur le CONTACT, la porte
# qu'on ouvre à une personne précise (« Activer la possibilité de marquer son
# intérêt pour un stage ») ; sur le MEMBRE, ce qu'elle en fait depuis son profil
# My Semisto (disponible ou non, et depuis quand).
class AddInternships < ActiveRecord::Migration[8.1]
  def change
    add_column :contacts, :internship_invited, :boolean, default: false, null: false
    add_column :members, :internship_available, :boolean, default: false, null: false
    add_column :members, :internship_available_since, :datetime
  end
end
