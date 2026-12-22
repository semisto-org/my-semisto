# ISC-1574→1588 — UNE PROPOSITION DE POINT pour l'ordre du jour d'une réunion.
#
# Michael, 2026-09-29 : « Les participants à une réunion doivent pouvoir
# proposer des points à l'ordre du jour. Leurs propositions doivent se trouver à
# part des points de l'ordre du jour, et l'organisateur peut valider un point,
# ce qui l'ajoute à l'ordre du jour, le supprimer ou le déplacer à la prochaine
# réunion du même type. »
#
# ── Pourquoi un modèle à part, et pas un état d'`AgendaItem` ─────────────────
# L'ordre du jour appartient aux ORGANISATEURS (D2) : sa garde, au modèle, refuse
# toute écriture de qui n'organise pas. Une proposition, elle, s'écrit par les
# PARTICIPANTS. Loger les deux dans la même table aurait obligé à trouer la garde
# d'`AgendaItem` d'un « sauf si c'est une proposition » — et chaque lecteur de
# l'ODJ (total prévu, jauge « traités », curseur de réunion, mur, compte rendu,
# rappel J-5, API) à filtrer les propositions pour ne pas les compter. Deux
# gardes, deux moments, deux surfaces : deux modèles. Valider une proposition
# COMPOSE un vrai point par la porte de l'ODJ, jamais en contournant sa garde.
#
# ── Les gardes, AU MODÈLE (règle spine #876) ─────────────────────────────────
# L'écran, l'API et la console passent tous par ici :
#   • DÉPOSER — participants et organisateurs (`ScheduleEntry#proposable_by?`),
#     jamais sur un événement annulé, jamais hors mode réunion ;
#   • VALIDER — la garde de l'ODJ elle-même (`agenda_editable_by?`, donc
#     `organized_by?` #1010 et pas d'événement annulé) ;
#   • REPORTER, SUPPRIMER — `organized_by?` : sur une réunion annulée, reporter
#     ses propositions à la suivante est justement le geste utile ;
#   • RETIRER — l'auteur, sa propre proposition.
# Hors requête (`Current.user` nul : console, import, seed), les gardes d'acteur
# s'effacent — même régime qu'`AgendaItem`. Celle du mode réunion, non.
class AgendaProposal < ApplicationRecord
  # ISC-1072 (#1170) — une proposition est une donnée écrite DANS le projet de
  # la réunion : qui n'y est que lecteur ne l'écrit pas, comme un commentaire —
  # SAUF le participant désigné, pour SA proposition (décision Michael du
  # 2026-09-29, voir `exception_du_participant?`).
  include ProjectWriteGuarded

  # Les refus NOMMÉS — l'API les traduit chacun en son code, l'écran en 403/422.
  class NotProposer < StandardError; end        # 403 participants_only
  class NotOrganizer < StandardError; end       # 403 organizers_only
  class NotAuthor < StandardError; end          # 403 author_or_organizers_only
  class EventCancelled < StandardError; end     # 409 event_cancelled
  class Closed < StandardError; end             # 409 proposals_closed (réunion terminée ou passée)
  class NotSupporter < StandardError; end       # 403 supporters_only (pas participant, ou son propre point)
  class NotRefused < StandardError; end         # 409 not_refused (note d'un point qui n'est pas refusé)

  # ISC-1580 — « s'il n'y a pas encore de réunion du même type dans le futur,
  # l'utilisateur doit être prévenu de l'impossibilité de déplacer ». Le refus
  # porte son message, prêt à être lu tel quel par l'écran et par l'API.
  class NoNextMeeting < StandardError
    attr_reader :meeting_type

    def initialize(meeting_type)
      @meeting_type = meeting_type
      super(
        if meeting_type
          I18n.t("agenda_proposals.report_impossible", type: meeting_type.name)
        else
          I18n.t("agenda_proposals.report_sans_type")
        end
      )
    end
  end

  TITLE_MAX = 200
  DESCRIPTION_MAX = 2000
  REFUSAL_NOTE_MAX = 2000

  belongs_to :schedule_entry
  belongs_to :author, class_name: "User"
  belongs_to :postponed_from, class_name: "ScheduleEntry", optional: true
  belongs_to :refused_by, class_name: "User", optional: true
  has_many :supports, class_name: "AgendaProposalSupport", dependent: :delete_all
  has_many :supporters, through: :supports, source: :user

  validates :title, presence: true, length: { maximum: TITLE_MAX }
  validates :description, length: { maximum: DESCRIPTION_MAX }, allow_blank: true
  validates :refusal_note, length: { maximum: REFUSAL_NOTE_MAX }, allow_blank: true
  normalizes :title, with: ->(t) { t.to_s.squish }
  normalizes :description, with: ->(d) { d.to_s.strip.presence }
  normalizes :refusal_note, with: ->(d) { d.to_s.strip.presence }

  scope :ordered, -> { order(:created_at, :id) }

  # Une CASCADE (l'événement lui-même est détruit, corbeille purgée) n'est pas
  # un geste sur la proposition : ni garde d'acteur ni garde de mode — sinon
  # supprimer un événement hors mode réunion, ou par quelqu'un qui n'organise
  # pas, buterait sur ses propositions.
  before_destroy :garde_mode_reunion!, unless: :destroyed_by_association
  # `prepend` : ces deux gardes passent AVANT celle du projet (#1170), pour que
  # le refus porte son vrai nom — « tu ne participes pas », « tu n'organises
  # pas » — plutôt qu'un « projet en lecture seule » qui dirait autre chose.
  before_save :garde_organisateur!, prepend: true, unless: :new_record?
  before_save :garde_depot!, prepend: true, if: :new_record?
  # Et le mode réunion avant tout (déclaré en DERNIER : `prepend` empile en tête).
  before_save :garde_mode_reunion!, prepend: true
  before_destroy :garde_retrait!, unless: :destroyed_by_association

  after_create_commit :prevenir_les_organisateurs
  after_commit :diffuser, on: [ :create, :update, :destroy ]

  # ── VALIDER (ISC-1578) ───────────────────────────────────────────────────────
  # La proposition devient un POINT en fin d'ordre du jour : titre et descriptif
  # repris, porteur = l'auteur (s'il est encore un humain du hub — la garde de
  # l'ODJ le vérifie, `porteur_recevable`), puis elle disparaît. Une seule
  # transaction : un point sans que la proposition parte, ou l'inverse, serait
  # un doublon ou une perte. La garde est celle de l'ODJ, posée ici sur
  # l'utilisateur REÇU puis rejouée par `AgendaItem` sur `Current.user`.
  def accept!(user)
    raise EventCancelled if schedule_entry.cancelled?
    raise NotOrganizer unless user && schedule_entry.agenda_editable_by?(user)

    item = nil
    transaction do
      item = schedule_entry.agenda_items.new(
        kind: "point", title: title,
        owner_id: (author_id if schedule_entry.designatable_ids([ author_id ]).include?(author_id)),
        position: (schedule_entry.agenda_items.maximum(:position) || -1) + 1
      )
      item.description = description_html if description.present?
      item.save!
      destroy!
    end
    prevenir_l_auteur("agenda_proposal_accepted", schedule_entry.recording, user)
    item
  end

  # ── REPORTER (ISC-1579/1580) ─────────────────────────────────────────────────
  # La proposition est RÉATTACHÉE à la prochaine édition future du même type,
  # où elle reste une proposition — on n'écrit pas l'ordre du jour d'une réunion
  # qu'on n'organise peut-être pas. Sans édition future (ou sans type), refus
  # NOMMÉ, jamais un report silencieux vers nulle part.
  def postpone!(user)
    raise NotOrganizer unless user && schedule_entry.organized_by?(user)

    cible = schedule_entry.postpone_target(user)
    raise NoNextMeeting, schedule_entry.meeting_type unless cible

    @origine = schedule_entry
    # Reporter, c'est redonner sa chance au point : un refus porté ici ne
    # suit pas la proposition dans l'autre réunion.
    update!(schedule_entry: cible, postponed_from: schedule_entry, postponed_at: Time.current,
            refused_at: nil, refused_by: nil, refusal_note: nil)
    # La notification pointe la réunion CIBLE : c'est elle que la phrase nomme
    # (« a reporté ton point à « Semisto Day — hiver » ») et là que tout se joue.
    prevenir_l_auteur("agenda_proposal_postponed", cible.recording, user)
    cible
  end

  # ── REFUSER, AVEC SA NOTE (Michael, 2026-12-15) ──────────────────────────────
  # « L'organisateur doit pouvoir ajouter une note pour indiquer pourquoi il
  # refuse de mettre un point à l'ordre du jour. L'utilisateur qui a ajouté le
  # point doit être notifié. Il faut pouvoir modifier/supprimer la note. »
  #
  # Refuser ne SUPPRIME pas : la proposition reste dans la liste, marquée
  # « Refusé », avec la note, pour que l'auteur et les participants lisent le
  # pourquoi. Les gestes d'organisateur restent ouverts sur un point refusé
  # (l'ajouter quand même, le reporter, le supprimer) : on peut changer d'avis.
  # Garde : `organized_by?`, comme reporter et supprimer.
  def refuse!(user, note = nil)
    raise NotOrganizer unless user && schedule_entry.organized_by?(user)

    update!(refused_at: Time.current, refused_by: user, refusal_note: note)
    prevenir_l_auteur("agenda_proposal_refused", schedule_entry.recording, user, replace: true)
    self
  end

  # Modifier la note (ou la supprimer : `note` vide). Le point reste refusé.
  # L'auteur est prévenu quand une note nouvelle ou changée l'attend ; une
  # notification remplace la précédente, jamais deux pour le même refus.
  def update_refusal_note!(user, note)
    raise NotOrganizer unless user && schedule_entry.organized_by?(user)
    raise NotRefused unless refused?

    avant = refusal_note
    update!(refusal_note: note)
    if refusal_note.present? && refusal_note != avant
      prevenir_l_auteur("agenda_proposal_refused", schedule_entry.recording, user, replace: true)
    end
    self
  end

  def refused? = refused_at.present?

  # ── SOUTENIR (« 👍 », Michael, 2026-12-15) ───────────────────────────────────
  # Qui peut proposer peut soutenir (participants et organisateurs, réunion
  # ouverte), sauf l'auteur pour son propre point. Idempotent dans les deux sens.
  def supportable_by?(user)
    user.present? && author_id != user.id && schedule_entry.proposable_by?(user)
  end

  def support!(user)
    raise EventCancelled if schedule_entry.cancelled?
    raise Closed if schedule_entry.proposals_closed?
    raise NotSupporter unless supportable_by?(user)

    supports.find_or_create_by!(user: user)
  rescue ActiveRecord::RecordNotUnique
    supports.find_by!(user: user)
  end

  def unsupport!(user)
    raise NotSupporter unless user

    supports.where(user: user).destroy_all
  end

  # ── SUPPRIMER / RETIRER (ISC-1581) ───────────────────────────────────────────
  def discard!(user)
    raise NotAuthor unless user && removable_by?(user)

    destroy!
    prevenir_l_auteur("agenda_proposal_discarded", schedule_entry.recording, user)
  end

  # Le retrait passe par `destroy` : c'est le seul moment où l'exception du
  # participant vaut pour un enregistrement déjà là (voir `exception_du_participant?`).
  def destroy
    @en_retrait = true
    super
  ensure
    @en_retrait = false
  end

  def removable_by?(user) = user.present? && (author_id == user.id || schedule_entry.organized_by?(user))

  # Le descriptif est du TEXTE (deux lignes, pas un document) : on le rend en
  # paragraphes échappés quand il devient le descriptif riche d'un point.
  def description_html
    return "" if description.blank?

    ActionController::Base.helpers.simple_format(ERB::Util.html_escape(description))
  end

  # Rejoue la section « Propositions » chez tous les abonnés de la page. Même
  # contrat que l'ODJ : `update` (le partial ne ré-émet pas le div cible), HTML
  # rendu hors requête donc user-agnostique — les gestes y sont, et c'est le
  # wrapper PAR UTILISATEUR qui décide de les révéler.
  def self.diffuser(schedule_entry)
    return unless schedule_entry

    Turbo::StreamsChannel.broadcast_update_to(
      [ schedule_entry, :proposals ],
      target: ActionView::RecordIdentifier.dom_id(schedule_entry, :proposals_stream),
      partial: "schedule_entries/agenda_proposals/stream",
      locals: { entry: schedule_entry }
    )
    # v2 : la page React relit la réunion (propositions, soutiens, refus).
    schedule_entry.broadcast_meeting_live!
  end

  private

  def garde_mode_reunion! = schedule_entry&.ensure_meeting!

  def garde_depot!
    raise EventCancelled if schedule_entry&.cancelled?
    # Décision Michael 29/09 — pas de nouvelle proposition sur une réunion
    # terminée ou passée ; hors requête non plus (même régime que l'annulation).
    raise Closed if schedule_entry&.proposals_closed?
    return if Current.user.nil?

    raise NotProposer unless schedule_entry&.proposable_by?(Current.user)
  end

  def garde_organisateur!
    return if Current.user.nil?

    # La réunion d'ORIGINE fait autorité sur un report : c'est elle que
    # l'organisateur quitte, la cible n'est qu'une destination.
    source = schedule_entry_id_changed? ? ScheduleEntry.find_by(id: schedule_entry_id_was) : schedule_entry
    raise NotOrganizer unless source&.organized_by?(Current.user)
  end

  def garde_retrait!
    return if Current.user.nil?

    raise NotAuthor unless removable_by?(Current.user)
  end

  # ISC-1583 — les organisateurs apprennent qu'un point attend leur décision.
  # Les DÉSIGNÉS ; sans aucun désigné, la personne qui a créé l'événement (le
  # repli d'`organized_by?`, sans les admins du hub : prévenir tous les admins
  # de chaque proposition de chaque réunion serait du bruit). Jamais l'auteur.
  def prevenir_les_organisateurs
    rec = schedule_entry.recording or return
    destinataires = schedule_entry.organizers.to_a.presence || [ rec.creator ].compact
    destinataires = destinataires.reject { |u| u.id == author_id || u.ai? }
    rec.notify!(kind: "agenda_proposal", actor: author, recipients: destinataires) if destinataires.any?
  end

  # Décision Michael, 2026-09-29 (PR #1406) — L'AUTEUR apprend ce que les
  # organisateurs ont fait de son point : ajouté à l'ordre du jour, reporté (la
  # notification porte la réunion cible), ou supprimé. Même tuyau que celui qui
  # prévient les organisateurs (`Recording#notify!`, donc mute, Chut… et portée
  # respectés). Jamais quand l'auteur agit lui-même — retirer sa propre
  # proposition, ou décider en organisateur de la sienne.
  def prevenir_l_auteur(kind, recording, acteur, replace: false)
    return if recording.nil? || acteur.nil? || acteur.id == author_id || author.ai?

    recording.notify!(kind: kind, actor: acteur, recipients: [ author ], replace: replace)
  end

  def diffuser
    self.class.diffuser(schedule_entry)
    # Un report vide la section de l'origine autant qu'il remplit la cible.
    self.class.diffuser(@origine) if @origine
    @origine = nil
  end

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  # Nil — donc pas de garde de projet — dans le seul cas de l'exception du
  # participant désigné ; la garde de dépôt (`proposable_by?`) et celle du
  # retrait (`removable_by?`) continuent de s'appliquer, elles.
  def projet_garde_ecriture
    return nil if exception_du_participant?

    schedule_entry&.bucket
  end

  # Décision Michael, 2026-09-29 (PR #1406) — un participant DÉSIGNÉ de
  # l'événement dépose et retire SA proposition même s'il n'a que la lecture du
  # projet. Quatre bornes, toutes nécessaires :
  #   • l'acteur est l'AUTEUR (on ne dépose ni ne retire pour autrui) ;
  #   • le geste est un DÉPÔT ou un RETRAIT — jamais une modification ni un report
  #     (qui déplacerait la donnée dans un autre projet) ;
  #   • il est participant désigné de CET événement ;
  #   • il ne vaut que pour ce modèle : rien d'autre dans le projet ne s'ouvre.
  def exception_du_participant?
    acteur = Current.user
    return false unless acteur && author_id == acteur.id
    return false unless new_record? || (@en_retrait && !schedule_entry_id_changed?)

    schedule_entry&.participant_ids&.include?(acteur.id) || false
  end
end
