# ISC-1147 (#1183) — « MOI AUSSI » : UNE VOIX PAR PERSONNE.
#
# Ce n'est PAS un boost, et la différence est dans la table plutôt que dans un
# commentaire : `boosts` n'a aucune unicité par personne (on peut poser dix
# emojis), `builder_votes` en a une. Un boost dit « ça me parle » ; une voix dit
# « moi aussi j'en ai besoin », et on ne le dit qu'une fois.
#
# Le vote ABONNE : c'est `BuilderRequest#vote!` qui pose l'abonnement, pas ce
# modèle — la table ne fait que garantir l'unicité et tenir le compteur. Rien
# ici ne notifie ni ne journalise : le silence d'une voix est voulu (D3), c'est
# l'abonnement qui tiendra la personne au courant en B4.
class BuilderVote < ApplicationRecord
  belongs_to :builder_request, counter_cache: :votes_count
  belongs_to :user

  # La garde applicative DOUBLE l'index unique : l'index empêche la ligne,
  # la validation donne le message — et `vote!` s'appuie sur `find_or_create_by!`
  # pour rester idempotent sans jamais lever.
  validates :user_id, uniqueness: { scope: :builder_request_id }

  # Les voix des N derniers jours — la matière du tri « Tendance ». Le scope vit
  # ici plutôt que dans la requête de la lentille : l'API trie de la même façon,
  # et une fenêtre recopiée aurait divergé à la première correction.
  scope :depuis, ->(instant) { where(created_at: instant..) }
end
