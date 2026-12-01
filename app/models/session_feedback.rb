# Phase 6b.2 — retour « à chaud » sur une séance de formation (Academy).
#
# SessionFeedback est un RECORDABLE project-scopé (« Tout est un Recording ») :
# son Recording porte le bucket (le projet `kind: academy`) et le parent (la séance
# notée). Il hérite donc, PAR CONSTRUCTION, de toute la couche spine — commentaires,
# @mentions, boosts, abonnements, activité, corbeille, recherche ET API polymorphe —
# sans aucune architecture parallèle.
#
# Champs repris du legacy (`academy/session_feedback`) : `rating` (note 1–5),
# `comment` (libre), `would_recommend`. La séance est reliée par `schedule_entry_id` ;
# l'auteur (`contact`) est optionnel — voir la migration.
#
# PÉRIMÈTRE : côté INTERNE seulement (le staff granté `academio` crée/consulte). La
# SOUMISSION PAR LE MEMBRE (qui bindera l'auteur et l'unicité séance × participant)
# est la Phase 9 (My Semisto) — HORS PÉRIMÈTRE ici.
class SessionFeedback < ApplicationRecord
  # ISC-1072 (#1170) — « aucune action qui crée des données sur le projet ».
  # Cette annexe hors-spine vit dans un projet comme le reste : elle passe donc
  # par la même garde, et un lecteur non membre s'y voit refuser au MODÈLE.
  include ProjectWriteGuarded

  include Recordable

  RATING_RANGE = 1..5

  belongs_to :schedule_entry
  belongs_to :contact, optional: true

  validates :rating, inclusion: { in: RATING_RANGE }
  # ISC-270 — un seul avis par séance × auteur pour les avis SIGNÉS (soumission
  # membre). Les retours internes sans auteur (contact_id nil) ne sont pas contraints.
  validates :schedule_entry_id, uniqueness: { scope: :contact_id }, if: -> { contact_id.present? }

  # Le LIEN PERSONNEL de l'email « Comment c'était ? » (2026-10-19) : il ouvre le
  # formulaire d'avis sans connexion, pour UN inscrit et UNE séance. Signé, il
  # expire au bout de 90 jours ; il ne révèle rien d'autre que ce couple.
  PUBLIC_TOKEN_TTL = 90.days

  def self.public_token(participant, session)
    verifier.generate({ "p" => participant.id, "s" => session.id }, purpose: :session_feedback, expires_in: PUBLIC_TOKEN_TTL)
  end

  # [participant, séance] ou nil si le jeton est faux, expiré ou ne pointe plus rien.
  def self.from_public_token(token)
    data = verifier.verified(token.to_s, purpose: :session_feedback)
    return nil unless data.is_a?(Hash)

    participant = Participant.find_by(id: data["p"])
    session = ScheduleEntry.find_by(id: data["s"])
    participant && session ? [ participant, session ] : nil
  end

  # url_safe : le jeton voyage dans le chemin de l'URL.
  def self.verifier
    ActiveSupport::MessageVerifier.new(Rails.application.key_generator.generate_key("session_feedback"), url_safe: true)
  end
  private_class_method :verifier

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  def projet_garde_ecriture = schedule_entry&.bucket || recording&.bucket
end
