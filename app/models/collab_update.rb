# ISC-1440 — une mise à jour Yjs OPAQUE, numérotée par document. Voir
# `CollabDoc` pour le pourquoi du `seq` par document.
class CollabUpdate < ApplicationRecord
  belongs_to :collab_doc

  validates :seq, presence: true
  validates :payload, presence: true
end
