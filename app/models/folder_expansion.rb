# #569 — un dossier du coffre ouvert par UN lecteur. Calque de ColumnCollapse
# (ISC-131.4) : la présence de la ligne porte tout le sens, et l'état est privé —
# ouvrir un dossier ne change rien pour les autres membres du projet.
class FolderExpansion < ApplicationRecord
  belongs_to :user
  belongs_to :recording

  validates :user_id, uniqueness: { scope: :recording_id }
end
