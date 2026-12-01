class Subscription < ApplicationRecord
  # ISC-1072 (#1170) — s'abonner écrit sur le projet (et fera sonner d'autres
  # boîtes) : c'est un geste de membre. Refusé au modèle sur un projet qu'on ne
  # fait que lire, jamais seulement à l'écran.
  include ProjectWriteGuarded

  belongs_to :subscribable, polymorphic: true
  belongs_to :user

  validates :user_id, uniqueness: { scope: [ :subscribable_type, :subscribable_id ] }

  def projet_garde_ecriture
    subscribable.respond_to?(:bucket) ? subscribable.bucket : nil
  end
end
