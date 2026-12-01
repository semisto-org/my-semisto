# 2026-10-28 (Michael) — l'Espace formateur de My Semisto : un dossier des Docs et
# fichiers du projet Academy (modèle PowerPoint, logos…) que les formateur·rices
# voient, en lecture, depuis le portail.
class AddSharedWithTrainersToVaults < ActiveRecord::Migration[8.1]
  def change
    add_column :vaults, :shared_with_trainers, :boolean, default: false, null: false
  end
end
