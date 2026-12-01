# ISC-1150 (#1183) — L'ÉTIQUETTE D'UNE DEMANDE.
#
# Une jointure PAR USAGE, comme `contact_tags` : le `Tag` existe déjà, il est
# hub-scopé, et les tags du Builder sont ceux du HUB PRODUIT (`Hub.product!`).
# Pas de tagging polymorphe — la décision de la tranche est explicite, et une
# table `taggings` universelle aurait obligé chaque lecture à filtrer par type
# là où une jointure dédiée répond par sa clé.
class BuilderRequestTag < ApplicationRecord
  belongs_to :builder_request
  belongs_to :tag

  validates :tag_id, uniqueness: { scope: :builder_request_id }
end
