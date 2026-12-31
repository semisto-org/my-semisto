# ISC-618 (#775) — UN SAVOIR DE NOVA, écrit dans Terranova plutôt que dans un
# dépôt GitHub.
#
# `hub_id` NULL = savoir GLOBAL, hérité par tous les hubs — même régime que
# `NovaSkillRepo`, et pour la même raison : « comment fonctionne Terranova » ne
# se réécrit pas hub par hub, alors qu'un tarif de pépinière, si.
class NovaSkill < ApplicationRecord
  # La borne du CORPS. 20 000 caractères, c'est déjà très long pour un savoir —
  # au-delà, ce n'est plus un savoir mais un document, et il vaut mieux le
  # découper que de le pousser en entier dans chaque prompt.
  MAX_BODY = 20_000

  # T8 Réunions (ISC-835/D4) — à quoi sert ce savoir.
  #   • `savoir` — le catalogue collé au prompt système de Nova (régime ISC-618,
  #     inchangé) ;
  #   • `minutes_template` — un GABARIT DE COMPTE RENDU, appliqué au moment de
  #     rédiger le CR d'une réunion et JAMAIS collé au système : il n'a rien à
  #     dire au reste de la conversation, et il encombrerait chaque message.
  KNOWLEDGE = "savoir".freeze
  MINUTES_TEMPLATE = "minutes_template".freeze
  KINDS = [ KNOWLEDGE, MINUTES_TEMPLATE ].freeze

  belongs_to :hub, optional: true
  scope_regime :hub, optional: true # ISC-204 — hub_id NULL = savoir global hérité par tous les hubs
  # Nul = le gabarit PAR DÉFAUT du hub ; renseigné = celui de CE type de réunion.
  belongs_to :meeting_type, optional: true
  # Mémoire d'équipe — la personne qui parlait à Nova quand elle a PROPOSÉ ce
  # savoir. Nul pour un savoir écrit à la main.
  belongs_to :proposed_by, class_name: "User", optional: true

  has_rich_text :body

  validates :title, presence: true
  validates :kind, inclusion: { in: KINDS }
  validate :clamped_body
  validate :consistent_template
  validate :cut_proposal

  scope :enabled, -> { where(enabled: true) }
  scope :knowledge, -> { where(kind: KNOWLEDGE) }
  scope :templates, -> { where(kind: MINUTES_TEMPLATE) }

  # ── LA MÉMOIRE D'ÉQUIPE ──────────────────────────────────────────────────────
  # Nova PROPOSE un savoir quand une décision, une préférence, un tarif ou une
  # procédure durable passe dans une conversation (`NovaTools#propose_knowledge`).
  # Il naît `pending` et coupé : il n'entre dans aucun prompt tant qu'un admin du
  # hub ne l'a pas validé (Réglages → Nova). Refuser, c'est le retirer.
  #
  # La borne du nombre en attente : Nova ne doit pas pouvoir remplir l'écran
  # plus vite que les admins ne le relisent.
  MAX_PROPOSALS = 20

  scope :proposed, -> { where(pending: true) }
  scope :valid, -> { where(pending: false) }

  # Les savoirs GLOBAUX d'abord, puis ceux du hub — comme `NovaSkillRepo.for_hub`.
  # L'ordre compte : ce qui vient après précise ce qui vient avant, et un hub doit
  # pouvoir nuancer un savoir global sans avoir à le réécrire.
  #
  # Les GABARITS en sont exclus par construction : ce ne sont pas des savoirs
  # généraux, et Nova n'a pas à porter le plan d'un compte rendu dans chaque
  # message de chat. Ils entrent dans le prompt du seul job qui les applique.
  scope :for_hub, ->(hub) {
    enabled.valid.knowledge.where(hub_id: [ nil, hub&.id ]).order(Arel.sql("hub_id NULLS FIRST"), :title)
  }

  # ISC-835 — LE RÉSOLVEUR : le gabarit de CR qui s'applique à cette réunion.
  # Le gabarit du TYPE prime quand il existe ; à défaut, celui du hub ; à défaut,
  # rien — et le job rédige alors au plan par défaut écrit dans son prompt.
  # Aucun repli sur un gabarit global (`hub_id` nul) : un compte rendu est la
  # forme qu'UNE équipe s'est donnée, pas une norme du réseau.
  def self.minutes_template_for(hub, meeting_type = nil)
    return nil if hub.nil?

    reach = enabled.templates.where(hub_id: hub.id)
    (meeting_type && reach.find_by(meeting_type_id: meeting_type.id)) ||
      reach.find_by(meeting_type_id: nil)
  end

  # Le corps tel qu'il part dans le prompt. `to_plain_text` suffit : les marqueurs
  # de titre disparaissent, la STRUCTURE EN LIGNES survit — et c'est tout ce dont
  # un prompt a besoin. (Décision de l'issue : ne pas écrire un convertisseur
  # HTML → markdown pour gagner des dièses.)
  def plain_body = body.to_plain_text.strip

  def template? = kind == MINUTES_TEMPLATE

  # Valider une proposition : elle devient un savoir ordinaire, actif.
  def mark_valid! = update!(pending: false, enabled: true)

  private

  # Deux incohérences, refusées au MODÈLE plutôt qu'au formulaire : un savoir
  # ordinaire ne vise aucun type de réunion, et un gabarit de type appartient au
  # hub qui porte ce type (l'isolation ne se délègue pas au select de l'écran).
  def consistent_template
    if meeting_type_id.present? && !template?
      errors.add(:meeting_type, :invalid)
    elsif meeting_type_id.present? && meeting_type&.hub_id != hub_id
      errors.add(:meeting_type, :invalid)
    end
  end

  # Une proposition n'entre dans aucun prompt avant validation : l'activer sans
  # la valider serait la faire passer par la porte de côté.
  def cut_proposal
    errors.add(:enabled, :invalid) if pending && enabled
  end

  def clamped_body
    return if body.blank? || plain_body.length <= MAX_BODY

    errors.add(:body, "dépasse #{MAX_BODY} caractères (#{plain_body.length}) : découpe ce savoir en plusieurs")
  end
end
