# Refonte, étape 4 — LES DEUX ACCUEILS. Une personne qui a un rôle de travail a
# deux accueils (membre et travail) et choisit dans son profil celui qui
# s'ouvre par défaut. La préférence vit sur le membre : c'est son identité de
# base, et l'accueil membre est le sien avant d'être celui d'un compte.
class AddAccueilToMembers < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :accueil, :string, null: false, default: "membre"
    add_check_constraint :members, "accueil IN ('membre', 'travail')", name: "members_accueil_connu"
  end
end
