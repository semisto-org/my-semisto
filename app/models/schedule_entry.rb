class ScheduleEntry < ApplicationRecord
  include Recordable

  # ── Réunions (Phase 12 T1) — gardes AU MODÈLE ────────────────────────────────
  # Deux refus distincts, deux exceptions : QUI (pas organisateur) et QUAND
  # (transition illégale). Levées ici et pas au contrôleur : l'écran, l'API
  # polymorphe et la console passent tous par ces méthodes — la règle spine ne
  # tient jamais que par la porte la mieux gardée.
  class NotOrganizerError < StandardError; end
  class MeetingStateError < StandardError; end
  # T8 (ISC-815) — le refus de PIÉTINER : un compte rendu écrit (ou retouché) à
  # la main ne se remplace pas sans un « oui » explicite.
  class MinutesOverwriteError < StandardError; end
  # T9 (ISC-821) — le refus d'un SECOND lien de visio : une réunion n'a qu'une
  # porte, et deux liens Meet sur la même fiche, c'est la moitié des gens
  # derrière la mauvaise.
  class MeetingLinkError < StandardError; end
  # ISC-1260 (#1255) — LE refus « cet événement n'est pas une réunion ». Un
  # troisième refus, distinct des deux autres parce qu'il appelle un troisième
  # geste : ni « demande à un organisateur » (QUI), ni « attends la fin »
  # (QUAND), mais « active le mode réunion » (QUOI). L'API le rend en 422
  # `not_a_meeting` — un client doit pouvoir distinguer « je n'ai pas le droit »
  # de « cet événement n'est pas une réunion ».
  class NotAMeeting < StandardError; end
  # ISC-1256 (#1255) — on ne désactive pas le mode réunion PENDANT la réunion.
  # Refus nommé à part : il ne se répare ni en changeant de personne ni en
  # activant quoi que ce soit — il se répare en terminant la réunion.
  class MeetingRunning < StandardError; end
  # 2026-11-27 (Michael) — les types de réunion se gèrent UNIQUEMENT dans les
  # Réglages du hub. Un nom qui ne correspond à aucun type existant n'en crée
  # plus : refus nommé (API 422 `unknown_meeting_type`).
  class UnknownMeetingType < StandardError; end
  has_rich_text :notes
  has_rich_text :accommodation_info
  has_rich_text :meals_info
  # Le déroulé de la journée (heure par heure) d'une séance : demande de Mohammad, 2026-12-15.
  has_rich_text :day_program
  # ISC-445 — le COMPTE-RENDU de l'événement (demande Michael, 2026-07-31) : la
  # prise de notes complète d'une réunion ou d'une séance, saisie à la main ou
  # collée depuis une retranscription IA. Distinct de `notes`, qui se remplit
  # AVANT (ordre du jour, consignes) ; celui-ci se remplit APRÈS et dit ce qui
  # s'est réellement passé. Distinct aussi de la page liée (G9/ISC-294), qui est
  # un Document enfant à part entière : ici on veut un champ dans la fiche, sans
  # cérémonie, pour que le compte-rendu soit fait plutôt que remis à plus tard.
  has_rich_text :minutes

  # ── Récurrence (ISC-165) ───────────────────────────────────────────────────
  # La palette, les rôles, les RRULE et les libellés vivent dans `Recurring` —
  # partagés avec les to-dos récurrentes (#601). `ScheduleEntry::RECURRENCES`
  # continue de résoudre : Ruby cherche les constantes dans les ancêtres.
  include Recurring

  # ── Associations ────────────────────────────────────────────────────────────
  has_many :schedule_entry_participants, dependent: :destroy
  has_many :participants, through: :schedule_entry_participants, source: :user

  # Phase 12 T1 (ISC-810/D1) — le type de réunion, OPTIONNEL : sans type,
  # l'événement reste un événement ordinaire et la fiche n'en dit rien.
  belongs_to :meeting_type, optional: true
  # Calendrier unique (2026-12-15) : le pôle de l'événement (couleur et filtre de
  # l'agenda), nul = Transversal. Sur une série, ses occurrences le recopient.
  belongs_to :pole, optional: true

  # ISC-1038 (#1161) — QUI a annulé. L'état, lui, se dérive de `cancelled_at`.
  belongs_to :cancelled_by, class_name: "User", optional: true
  # La dernière main humaine sur le compte rendu (Michael, 2026-10-26) — voir
  # `write_minutes_by_hand!`.
  belongs_to :minutes_edited_by, class_name: "User", optional: true
  # La main humaine sur le RÉSUMÉ du compte rendu (Michael, 2026-12-16) — voir
  # `write_recap_summary_by_hand!`.
  belongs_to :recap_summary_edited_by, class_name: "User", optional: true

  # Les deux faces d'une même colonne, écrites UNE fois : tout ce qui demande
  # « annulé ou pas » passe par là — le modèle, les jobs, l'écran, l'API. La
  # face spine (`Recording.without_cancelled_events`) est définie sur Recording
  # en fonction de celle-ci, jamais par un `where(cancelled_at: nil)` recopié.
  scope :cancelled,     -> { where.not(cancelled_at: nil) }
  scope :not_cancelled, -> { where(cancelled_at: nil) }

  # #746 — QUI ORGANISE. Liste INDÉPENDANTE des participants (décision Michael,
  # 2026-08-20) : organiser n'implique pas participer, et l'inverse non plus. On
  # peut être l'un, l'autre, ou les deux — deux `has_many` distincts, aucun
  # recouvrement implicite.
  #
  # Ce que ça achète : quand un événement du hub approche, quelqu'un est
  # explicitement responsable de le préparer, et le rappel J-5 sait à qui parler.
  has_many :schedule_entry_organizers, dependent: :destroy
  has_many :organizers, through: :schedule_entry_organizers, source: :user

  # ISC-1448 — les lignes d'heures pointées DEPUIS cette réunion (#1140). Pas
  # de `dependent:` : la clé étrangère est `on_delete: :nullify` en base, et
  # une ligne d'heures est du travail réel qui survit à sa réunion.
  has_many :timesheets

  # Purge de la corbeille (Sentry TERRANOVA-2026-17) : une séance dont on a noté
  # des présences ou reçu des retours a EU LIEU. La purge automatique la laisse à
  # la corbeille, restaurable (`Recording#purge_kept_reason`). Le journal des
  # emails survit à la séance, il perd seulement le lien.
  has_many :attendances, dependent: :delete_all
  has_many :session_feedbacks
  has_many :academy_email_deliveries, dependent: :nullify
  scope :with_history, -> {
    where(id: Attendance.where(present: true).select(:schedule_entry_id))
      .or(where(id: SessionFeedback.select(:schedule_entry_id)))
  }
  def purgeable? = !self.class.with_history.exists?(id)

  # 2026-11-27 (Michael) — le formulaire d'inscription PUBLIQUE, créé à la
  # demande (chantiers participatifs, journées bénévoles).
  has_one :registration_form, class_name: "EventRegistrationForm", dependent: :destroy

  # #746 — DÉSIGNER les organisateurs, et ne retourner que les NOUVEAUX.
  #
  # Au modèle et pas au contrôleur : l'écran et l'API désignent tous les deux, et
  # la règle du rappel ne doit pas dépendre de la porte empruntée. Le contrôleur
  # garde ce qui lui appartient — abonner et notifier, deux gestes de la spine
  # qui ont besoin du `Recording`.
  #
  # La liste est REMPLACÉE (sémantique PATCH, comme les assignés d'une tâche) :
  # une liste vide retire tout le monde, et le geste est idempotent. Retourne un
  # tableau vide quand rien ne change — c'est ce qui rend l'enregistrement d'une
  # fiche NEUTRE : corriger l'heure ne re-notifie personne.
  # `add_as_participants: false` — le composer d'événement a DÉJÀ posé les
  # nouveaux organisateurs parmi les participants, à l'écran, et l'auteur a pu
  # les en retirer (2026-10-28) : les remettre ici défairait son geste.
  def designate_organizers!(ids, add_as_participants: true)
    avant = organizer_ids
    # #876 — LA GARDE, au modèle. `User.where(id: voulus)` acceptait n'importe
    # quel identifiant : un POST forgé désignait organisateur quelqu'un d'un
    # AUTRE hub, ou Nova. Filtrer la liste PROPOSÉE ne suffit pas — une liste
    # d'écran n'est pas un contrôle d'accès. Posée ici, la règle couvre toutes
    # les portes : écran, API, console, import.
    voulus = designatable_ids(ids)
    return [] if avant.sort == voulus.sort

    self.organizers = User.where(id: voulus)
    nouveaux = User.where(id: voulus - avant).to_a
    mark_imminent_organizers_reminded!(nouveaux)
    add_organizers_as_participants!(nouveaux) if add_as_participants
    # G1 (ISC-1084) — même raison que pour les participants : un organisateur
    # est un invité de l'événement Google, la liste qui bouge se pousse.
    enqueue_google_calendar_sync
    nouveaux
  end

  # Michael, 2026-10-21 : « les organisateurs de réunions oublient régulièrement
  # de s'ajouter comme participants ». Un NOUVEL organisateur rejoint donc les
  # participants d'office. Les deux listes restent indépendantes (#746) : on
  # peut toujours se retirer des participants ensuite, et seul un organisateur
  # qui ARRIVE est ajouté — réenregistrer la fiche ne remet pas quelqu'un qui
  # s'en est retiré, et retirer un organisateur ne touche pas aux participants.
  private def add_organizers_as_participants!(nouveaux)
    manquants = nouveaux.reject { |u| participant_ids.include?(u.id) }
    self.participants += manquants if manquants.any?
  end

  # #876 — les identifiants RECEVABLES, parmi ceux demandés : des humains du hub
  # qui porte l'événement. Deux refus, pour deux raisons distinctes :
  #   • un id d'un AUTRE hub — c'est l'isolation, et elle ne se délègue pas à
  #     la liste que l'écran a bien voulu proposer ;
  #   • Nova — un organisateur reçoit un rappel J-5 et s'engage ; une IA ne fait
  #     ni l'un ni l'autre. Idem pour un participant, qu'on prévient et qu'on
  #     compte. Son appartenance aux projets n'est pas touchée pour autant.
  # Sans recording (entrée non encore composée), rien n'est recevable : on ne
  # devine pas le hub.
  def designatable_ids(ids)
    voulus = Array(ids).reject(&:blank?).map(&:to_i).uniq
    return [] if voulus.empty?

    projet = recording&.bucket
    return [] unless projet

    projet.hub.users.where(id: voulus, kind: "human").pluck(:id)
  end

  # ISC-1058 (#1167) — CE QUE LE SÉLECTEUR DE PORTEUR DOIT OFFRIR : tous les
  # humains du hub, exactement ce que `designatable_ids` accepte. Il offrait
  # jusqu'ici les membres du PROJET (`people_candidates`), un rétrécissement
  # d'écran que le modèle ne demandait pas — et qui a coûté une réunion :
  # « on pouvait assigner une action uniquement à lui ou à moi, parce qu'on est
  # les deux seuls dans le projet » (Michael, 2026-09-09).
  def designatable_people
    recording&.bucket&.hub&.users&.where(kind: "human")&.par_nom&.to_a || []
  end

  # Même garde pour les PARTICIPANTS — même raison, même porte.
  # Renvoie les NOUVEAUX (pour les abonner au fil : un commentaire prévient
  # toujours le cercle de la réunion, et l'abonnement tient ce cercle à jour).
  def designate_participants!(ids)
    avant = participant_ids
    self.participants = User.where(id: designatable_ids(ids))
    # G1 (ISC-1084) — la liste d'invités a bougé : le miroir Google doit le
    # savoir, et `sendUpdates=all` préviendra les intéressés. Posé ICI et pas au
    # contrôleur : l'écran, l'API et la console désignent tous par cette porte.
    enqueue_google_calendar_sync if participant_ids.sort != avant.sort
    User.where(id: participant_ids - avant).to_a
  end

  # Product rule: comments on a meeting always notify participants and
  # organizers. Subscriptions may add extras; they cannot remove this circle.
  def always_comment_recipients
    (participants.to_a | organizers.to_a).reject(&:ai?)
  end

  def always_notified?(user)
    return false unless user

    participant_ids.include?(user.id) || organizer_ids.include?(user.id)
  end

  # ── #1010 — QUI FAIT AUTORITÉ sur la réunion ────────────────────────────────
  # LA notion « est organisateur », écrite UNE fois. Les transitions de statut
  # (`ensure_organizer!`), l'ordre du jour (`agenda_editable_by?`), le compte
  # rendu, le lien de visio, l'écran et l'API passent tous par ici : une règle
  # d'accès recopiée à six endroits finit par dire six choses différentes.
  #
  # Le REPLI, mesuré en prod le 2026-09-01 : sur 1084 événements passés, 1082
  # n'ont AUCUN organisateur désigné. Gardés aux organisateurs, tous les gestes
  # de réunion leur étaient donc fermés POUR TOUJOURS — y compris « Cette
  # réunion a eu lieu », écrit exprès pour les rattraper. Ce n'est pas un
  # accident du passé : le champ « Qui organise ? » n'est pas obligatoire, et
  # ni l'import de l'ancienne app ni les séries récurrentes ne le remplissent.
  #
  # La règle : SANS aucun organisateur désigné, la personne qui a CRÉÉ
  # l'événement fait autorité, ainsi que les ADMINS du hub. Dès qu'un seul
  # organisateur est désigné, la règle d'origine reprend seule — les
  # organisateurs, et eux seuls, même si le créateur n'en fait pas partie.
  # C'est un repli, pas un élargissement : il s'éteint de lui-même au premier
  # organisateur nommé, et désigner reste le premier geste d'une réunion.
  #
  # Ce que ça n'ouvre PAS : l'ACCÈS à l'événement. La visibilité du recording
  # est tenue ailleurs (contrôleurs web et API, `visible_recording!`) et n'est
  # pas touchée d'un pouce — on ne déplace ici que la question « qui compte
  # comme organisateur » PARMI les gens qui ont déjà le droit de voir la fiche.
  def organized_by?(user)
    return false if user.blank?

    designes = organizer_ids
    return designes.include?(user.id) if designes.any?

    fallback_organizer?(user)
  end

  # Le repli, et ses deux seules portes. Nova en est exclue comme elle l'est de
  # `designatable_ids` : une IA ne s'engage pas et ne reçoit pas de rappel J-5 —
  # un événement composé par son jeton ne fait pas d'elle son organisateur.
  private def fallback_organizer?(user)
    return false if user.ai?

    rec = recording or return false
    return true if rec.creator_id == user.id

    hub = rec.bucket&.hub
    hub.present? && Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")
  end

  # ── LE MODE RÉUNION (ISC-1253→1265, #1255) ─────────────────────────────────
  #
  # Michael, 2026-09-16 : « dans nos événements calendrier il y a effectivement
  # des réunions, mais aussi des visites de terrains, des journées de travail à
  # la pépinière, des team buildings, etc. Donc ces journées n'ont pas vraiment
  # d'ordre du jour ni de "démarrage de réunion", parce que d'ailleurs elles
  # peuvent ne pas se passer devant l'écran. »
  #
  # Ceci RENVERSE D1 (`Plans/Reunions.md`) — « pas de case "réunion" : tout
  # événement porte les affordances, discrètes quand vides ». Discrètes quand
  # vides ne suffisait pas : l'usage réel l'a montré. Une case, et PAS une
  # typologie d'événements (option écartée explicitement le 2026-09-16).
  #
  # Ce qui reste sur un événement HORS mode réunion, mot pour mot : « On garde
  # les notes, les commentaires et les actions. » — plus les présents et le
  # pointage des heures (ISC-1259), qui sont précisément ce qui sert à une
  # journée de travail à la pépinière.

  # LA porte de la bascule, une seule : l'écran (case du formulaire ET entrée du
  # menu ···), l'API et la console y passent tous — règle spine #876. La valeur
  # est EXPLICITE (`enabled`), jamais un toggle aveugle : un double clic ou un
  # rejeu ne retourne pas l'état par accident.
  #
  # Trois refus, dans l'ordre où ils se posent : l'événement annulé (rien ne s'y
  # règle), le non-organisateur, et la réunion EN COURS — on ne retire pas le
  # plancher sous les pieds de gens qui sont en séance.
  #
  # Rien n'est jamais DÉTRUIT (ISC-1263) : l'ordre du jour, le transcript et le
  # compte rendu restent en base, simplement plus rendus ni écrivables.
  # Réactiver les retrouve intacts — une destruction se demande, elle ne se
  # déduit pas d'un réglage.
  def set_meeting_mode!(enabled, user)
    voulu = ActiveModel::Type::Boolean.new.cast(enabled) || false
    ensure_not_cancelled!
    ensure_organizer!(user)
    raise MeetingRunning, "la réunion est en cours" if !voulu && meeting_running?

    update!(meeting_mode: voulu)
    self
  end

  # Y a-t-il de la MATIÈRE de réunion à masquer ? — ce qui décide de la demande
  # de confirmation avant de désactiver (ISC-1255). Les trois choses qu'on
  # perdrait de vue : les points d'ordre du jour, le transcript, le compte rendu.
  # Les actions et les notes n'en sont pas : elles restent affichées.
  def meeting_data? = agenda_items.exists? || meeting_transcript.present? || minutes?

  # LA garde, appelée par tout ce qui n'a de sens qu'en réunion — ici, sur
  # AgendaItem, et sur MeetingTranscript. Publique parce qu'elle est lue depuis
  # ces deux modèles-là : la règle est écrite UNE fois, jamais recopiée.
  def ensure_meeting!
    return if meeting_mode?

    raise NotAMeeting, "cet événement n'est pas en mode réunion"
  end

  # ── Réunions (Phase 12 T1) — type, statut manuel, éditions voisines ─────────

  # Pose (ou retire) le type de réunion. La garde vit ICI, comme
  # `designatable_ids` : seul un type du hub qui PORTE l'événement est
  # recevable — un id forgé d'un autre hub ne pose rien (l'isolation ne se
  # délègue pas à la liste que l'écran a bien voulu proposer). Un nom neuf crée
  # le type dans le hub (création inline du composer) ; un nom déjà pris — à la
  # casse près — retrouve l'existant, sinon « Semisto day » scinderait la
  # lignée des « Semisto Day ». Sans id ni nom, le type est RETIRÉ (D1).
  def assign_meeting_type!(id: nil, name: nil)
    # ISC-1260 (#1255) — un type de réunion ne se pose que sur une RÉUNION : le
    # type est ce qui fait la lignée (« La dernière fois », éditions voisines,
    # appel à sujets), et une lignée de journées de plantation n'a pas de sens.
    ensure_meeting!
    hub = recording&.bucket&.hub
    return if hub.nil?

    # Un nom RETROUVE un type existant du hub (sans casse), il n'en crée jamais :
    # la création vit dans les Réglages du hub, admins seulement (2026-11-27).
    type =
      if name.present?
        hub.meeting_types.where("LOWER(name) = ?", name.strip.downcase).first ||
          raise(UnknownMeetingType, name.strip)
      elsif id.present?
        hub.meeting_types.find_by(id: id)
      end
    update!(meeting_type: type)
  end

  # L'état se DÉRIVE des deux horodatages — aucune colonne d'état à désynchroniser.
  def meeting_upcoming? = meeting_started_at.nil?
  def meeting_running?  = meeting_started_at.present? && meeting_ended_at.nil?
  def meeting_ended?    = meeting_ended_at.present?

  # 2026-11-27 (Michael) — « L'ÉVÉNEMENT EN COURS », pour le faire ressortir
  # dans le panneau Agenda de la My Bar et sur le calendrier. Commencé, pas
  # fini (sans fin déclarée, il dure une heure, comme `CurrentEventsQuery`),
  # ni annulé, ni réunion déjà clôturée. Un « toute la journée » n'est jamais
  # « en cours » : il colorerait la journée entière et n'apprendrait rien.
  def ongoing?(now = Time.current)
    return false if all_day || starts_at.blank? || meeting_ended? || cancelled?

    starts_at <= now && now < (ends_at.presence || starts_at + 1.hour)
  end

  # ── ISC-1054 (#1167) — LA LISTE DE RÉUNION, composée à la volée ─────────────
  #
  # Depuis le retour d'usage du 2026-09-09, une action de réunion NAÎT to-do
  # (ISC-1053) : elle a donc besoin d'un endroit où poser ce to-do avant même
  # qu'on ait décidé du projet. Cet endroit, c'est une liste ordinaire du projet
  # de la réunion, nommée « <titre de la réunion> — <date au format long> ».
  # Ce qui reste dedans à la fin de la séance, ce sont les tâches propres à
  # cette réunion — et c'est très bien ainsi (arbitrage Michael).
  #
  # Le geste vit AU MODÈLE, jamais au contrôleur (règle spine #876) : l'écran,
  # l'API et la console composent la même liste.
  #
  # Deux clés, dans cet ordre : la COLONNE (`todolists.schedule_entry_id`, la
  # vérité de la machine — renommer la liste à la main ne la perd pas), puis le
  # TITRE exact sous le todoset du projet (la vérité de l'humain — une liste
  # créée à la main sous ce nom est ADOPTÉE plutôt que doublée).
  #
  # IDEMPOTENT y compris sous deux créations simultanées : l'index unique
  # partiel est la garde réelle, le `rescue` ne fait que relire ce que l'autre
  # transaction vient d'écrire.
  #
  # Refus nommé quand le projet n'est pas outillé : `MeetingAction::NoTodolist`
  # — c'est le cas que la naissance du to-do rattrape en silence (une réunion ne
  # s'arrête pas parce qu'un projet n'a pas de To-dos).
  def meeting_todolist!(creator:)
    projet = recording&.bucket
    raise MeetingAction::NoTodolist if projet.nil?

    todoset = projet.tools.find_by(kind: "todoset")&.root_recording
    raise MeetingAction::NoTodolist if todoset.nil?

    meeting_todolist_existante(todoset) || composer_liste_de_reunion(todoset, creator)
  end

  # Le titre que l'humain lit : « Weekly Academy du 9 septembre 2026 ». Avant
  # décembre 2026 il portait un tiret cadratin : `separateur:` sert à retrouver ces listes-là.
  def meeting_todolist_title(separateur: " du ")
    [ recording&.title, starts_at && I18n.l(starts_at.to_date, format: :long) ].compact.join(separateur)
  end

  # ── ANNULATION (ISC-1038→1045, #1161) ───────────────────────────────────────
  #
  # Annuler N'EST PAS supprimer. Un Semisto Day annulé doit RESTER visible —
  # sinon chacun se demande où il est passé — mais barré, jamais actionnable,
  # muet côté rappels, et rétablissable (« finalement on maintient »). À ne pas
  # confondre avec #995, dont la règle est inverse : une séance d'activité
  # Academy annulée DISPARAÎT des listes. Ici l'objet est l'événement lui-même.
  #
  # L'état se DÉRIVE de l'horodatage, comme le statut de réunion : aucune
  # colonne d'état à désynchroniser.
  def cancelled? = cancelled_at.present?

  # LA porte, une seule. L'écran, l'API et la console y passent tous — même
  # règle spine que `start_meeting!`. Les refus vivent ici et pas au contrôleur.
  #
  # Les droits sont ceux de Modifier / Supprimer (décision Michael, 2026-09-08) :
  # quiconque voit l'événement dans le projet. Pas de garde organisateur — d'où
  # l'absence d'`ensure_organizer!`, qui n'est pas un oubli.
  def cancel!(user, reason: nil)
    raise MeetingStateError, "cet événement est déjà annulé" if cancelled?
    raise MeetingStateError, "on annule une occurrence, pas la règle d'une série" if series?
    raise MeetingStateError, "la réunion est en cours" if meeting_running?
    raise MeetingStateError, "la réunion est terminée" if meeting_ended?

    transaction do
      # Une OCCURRENCE annulée se détache de sa série — même geste que l'édition
      # « cet événement » (`detach_instance`). Sans ça, `requeue_instances`
      # jetterait l'occurrence à la prochaine modification de la série et
      # l'annulation partirait avec elle.
      detach_from_series! if instance?
      update!(cancelled_at: Time.current, cancelled_by: user,
              cancellation_reason: reason.to_s.strip.presence)
    end
    announce!(user, action: "cancelled", kind: "cancelled", reason: cancellation_reason)
    self
  end

  # Rétablir : tout repart tout seul. Les rappels à venir ne se replanifient
  # pas — le job lit l'état au moment de tourner.
  def reinstate!(user)
    raise MeetingStateError, "cet événement n'est pas annulé" unless cancelled?

    update!(cancelled_at: nil, cancelled_by: nil, cancellation_reason: nil)
    announce!(user, action: "reinstated", kind: "reinstated")
    self
  end

  # Le détachement d'une occurrence, écrit ici parce que le modèle en a besoin
  # (`cancel!`) autant que la composition (`detach_instance`, édition « cet
  # événement »). Les deux disent la même chose ; une seule le définit.
  #
  # 2026-11-28 — la date part avec l'occurrence : la règle la retient
  # (`recurrence_exceptions`), sinon la passe de nuit de `ScheduleExpansionJob`
  # y reposait une occurrence neuve à côté de celle qu'on venait de détacher
  # (« Coordination Academy » deux fois le 2 décembre). `remember: false` est
  # réservé aux gestes qui détachent POUR redérouler la série
  # (`requeue_instances`, la réparation de l'audit) : là, la date doit revenir.
  def detach_from_series!(remember: true)
    remember_date_in_series! if remember
    update!(series_id: nil, recurrence_role: "standalone")
  end

  # La date de cette occurrence, inscrite sur sa règle comme « à ne plus
  # reposer ». SQL direct : la règle peut être en train de partir avec elle
  # (purge de la corbeille), et ses callbacks n'ont rien à dire ici.
  def remember_date_in_series!
    return unless instance? && series_id && starts_at

    date = starts_at.to_date
    ScheduleEntry.where(id: series_id)
                 .where.not("? = ANY(recurrence_exceptions)", date)
                 .update_all([ "recurrence_exceptions = array_append(recurrence_exceptions, ?::date)", date ])
  end

  # PRÉVENIR ET TRACER (ISC-1043) — au modèle, pour que l'écran, l'API et la
  # console produisent tous la même trace et les mêmes notifications. Sans
  # recording (entrée non encore composée), il n'y a personne à prévenir.
  private def announce!(actor, action:, kind:, reason: nil)
    rec = recording or return

    rec.record_event!(actor: actor, action: action, details: { reason: reason }.compact)
    destinataires = (participants.to_a | organizers.to_a) - [ actor ]
    rec.notify!(kind: kind, actor: actor, recipients: destinataires) if destinataires.any?
  end

  # Le refus RÉCIPROQUE : sur un événement annulé, aucun geste de réunion. Une
  # seule phrase, un seul endroit — les quatre transitions l'appellent.
  private def ensure_not_cancelled!
    raise MeetingStateError, "cet événement est annulé" if cancelled?
  end

  # D9 — démarrage 100 % MANUEL, par un ORGANISATEUR. La garde est au modèle :
  # l'API polymorphe et la console ne la contournent pas (règle spine, cf. #876).
  def start_meeting!(user)
    ensure_not_cancelled!
    ensure_meeting! # ISC-1260 (#1255) — hors mode réunion, il n'y a rien à démarrer
    ensure_organizer!(user)
    raise MeetingStateError, "la réunion est déjà démarrée" if meeting_started_at.present?

    now = Time.current
    update!(meeting_started_at: now)
    # Ceux dont la page est déjà ouverte sont là dès le démarrage, sans attendre
    # leur prochain battement (jusqu'à 15 s plus tard) : leurs visages
    # s'allument avec le bandeau « en cours ».
    meeting_presences.fresh.where(attended_at: nil).update_all(attended_at: now)
    broadcast_projection!
    broadcast_meeting_live!
  end

  # D9 — fin manuelle (la CONFIRMATION est l'affaire de l'écran ; le modèle ne
  # connaît que la légalité de la transition : démarrée, pas encore terminée).
  def end_meeting!(user)
    ensure_not_cancelled!
    ensure_meeting!
    ensure_organizer!(user)
    raise MeetingStateError, "la réunion n'est pas démarrée" if meeting_started_at.blank?
    raise MeetingStateError, "la réunion est déjà terminée" if meeting_ended_at.present?

    # T3 — terminer la réunion libère le point courant : « en cours » ne peut
    # pas survivre à la réunion (ISC-828, l'avancement n'existe que pendant).
    update!(meeting_ended_at: Time.current, current_agenda_item: nil, current_agenda_item_since: nil)
    broadcast_projection!
    broadcast_meeting_ended!(user)
    broadcast_meeting_live!
  end

  # T10 (#997, retour de vérification prod 2026-09-01) — « CETTE RÉUNION A EU
  # LIEU », le rattrapage.
  #
  # Le défaut, mesuré en prod sur le CA du 17/08/2026 : la réunion s'est bien
  # tenue — participants, compte rendu, pièces jointes — mais personne n'a
  # appuyé sur « Démarrer » (la fonction n'existait pas encore). Or `end_meeting!`
  # exige un démarrage, et l'événement ne pouvait donc PLUS JAMAIS atteindre
  # « terminée » : compte rendu par Nova, tri des actions et « La dernière
  # fois » de l'édition suivante lui étaient fermés pour toujours. Ça vaut pour
  # toutes les réunions passées de Semisto, et pour toute réunion future où
  # quelqu'un oublie simplement de cliquer.
  #
  # Le geste pose les DEUX horodatages d'un coup, aux horaires PRÉVUS de
  # l'événement par défaut (la seule chose plausible qu'on sache), et laisse
  # l'organisateur les corriger. Il passe par le modèle comme les deux autres
  # transitions — même garde organisateur, mêmes refus nommés — parce que
  # l'écran, l'API et la console y passent tous (règle spine).
  #
  # Ce qu'il ne fabrique PAS : les présents réels. Aucun battement de présence
  # n'a eu lieu, et en inventer serait écrire un fait faux dans le compte rendu.
  def record_past_meeting!(user, started_at: nil, ended_at: nil)
    ensure_not_cancelled!
    ensure_meeting!
    ensure_organizer!(user)
    raise MeetingStateError, "la réunion est déjà démarrée" if meeting_started_at.present?
    raise MeetingStateError, "cette réunion n'est pas passée" unless meeting_past?

    debut = started_at.presence || starts_at
    fin = ended_at.presence || plausible_meeting_end(debut)
    raise MeetingStateError, "il manque les horaires de la réunion" if debut.blank? || fin.blank?
    raise MeetingStateError, "la fin précède le début" if fin <= debut
    raise MeetingStateError, "une réunion ne se termine pas dans le futur" if fin > Time.current

    update!(meeting_started_at: debut, meeting_ended_at: fin,
            current_agenda_item: nil, current_agenda_item_since: nil)
    broadcast_projection!
    broadcast_meeting_live!
  end

  # « Cette réunion n'a pas eu lieu » (Michael, 2026-12-16) : un clic de trop
  # sur « Démarrer » puis « Terminer » laissait une réunion à venir marquée
  # « Terminée », sans retour possible. Le geste remet les deux horodatages à
  # zéro : la réunion redevient « à venir ». Ce qu'on y a écrit (compte rendu,
  # notes, tâches, ordre du jour) reste tel quel ; seul l'état change. Même
  # garde que les autres transitions, élargie aux admins du hub (Michael,
  # 2026-12-21 : une réunion terminée par erreur doit pouvoir être rattrapée par
  # n'importe quel admin, même quand des organisateurs sont désignés). Jamais
  # sur un événement annulé.
  def reset_meeting!(user)
    ensure_not_cancelled!
    ensure_meeting!
    raise NotOrganizerError, "seuls les organisateurs et les admins du hub remettent la réunion à venir" unless meeting_resettable_by?(user)
    raise MeetingStateError, "la réunion n'a pas commencé" if meeting_started_at.blank?

    update!(meeting_started_at: nil, meeting_ended_at: nil,
            current_agenda_item: nil, current_agenda_item_since: nil)
    broadcast_projection!
    broadcast_meeting_live!
  end

  def can_reset_meeting? = meeting_mode? && meeting_started_at.present?

  # « Reprendre la réunion » (Michael, 2026-12-21) : une réunion terminée trop
  # tôt revient « en cours ». Le démarrage d'origine reste, seule la fin
  # s'efface ; le point courant ne revient pas (on le reprend à la main). Même
  # garde que « n'a pas eu lieu » : organisateurs et admins du hub.
  def resume_meeting!(user)
    ensure_not_cancelled!
    ensure_meeting!
    raise NotOrganizerError, "seuls les organisateurs et les admins du hub reprennent la réunion" unless meeting_resettable_by?(user)
    raise MeetingStateError, "la réunion n'est pas terminée" if meeting_ended_at.blank?

    update!(meeting_ended_at: nil)
    broadcast_projection!
    broadcast_meeting_live!
  end

  def can_resume_meeting? = meeting_mode? && meeting_started_at.present? && meeting_ended_at.present?

  # Qui peut dire « cette réunion n'a pas eu lieu » : les organisateurs, et
  # TOUS les admins du hub (pas seulement en repli, sans organisateur désigné).
  def meeting_resettable_by?(user)
    return false if user.blank? || user.ai?
    return true if organized_by?(user)

    hub = recording&.bucket&.hub
    hub.present? && Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")
  end

  # Le geste est-il OFFERT ? — un événement PASSÉ que personne n'a jamais
  # démarré, et lui seul. Discret par construction : sur une réunion à venir la
  # question ne se pose pas, sur une réunion démarrée elle est déjà réglée.
  def can_record_past_meeting? = meeting_mode? && meeting_upcoming? && meeting_past?

  # « Passé » = la fin prévue est derrière nous, à défaut le début. Une réunion
  # sans heure de fin qui a commencé ce matin compte comme passée : c'est bien
  # ce qu'on veut rattraper.
  def meeting_past?
    borne = ends_at.presence || starts_at
    borne.present? && borne < Time.current
  end

  # La fin PLAUSIBLE, quand personne n'en propose une : l'heure de fin prévue de
  # l'événement, à défaut une heure après le début. Jamais « maintenant » — une
  # réunion d'août ne s'est pas terminée aujourd'hui.
  private def plausible_meeting_end(debut)
    return ends_at if ends_at.present? && debut.present? && ends_at > debut
    debut.present? ? debut + 1.hour : nil
  end

  # ISC-810 — l'édition PRÉCÉDENTE / SUIVANTE du même type dans le hub, bornée à
  # ce que le LECTEUR a le droit de voir : les éditions vivent dans des projets
  # différents du hub, et un lien vers une réunion d'un projet fermé serait une
  # porte dérobée. Corbeille et archives exclues (`active`).
  def previous_meeting(viewer)
    meeting_siblings(viewer).where("schedule_entries.starts_at < ?", starts_at).order(starts_at: :desc).first
  end

  # Toutes les éditions d'avant, pour les tâches qui traînent depuis plus d'une
  # réunion (`MeetingBacklog`).
  def earlier_meetings(viewer) = meeting_siblings(viewer).where("schedule_entries.starts_at < ?", starts_at)

  def next_meeting(viewer)
    meeting_siblings(viewer).where("schedule_entries.starts_at > ?", starts_at).order(starts_at: :asc).first
  end

  def meeting_siblings(viewer)
    return ScheduleEntry.none unless meeting_type_id && starts_at
    # ISC-1257 (#1255) — les ÉDITIONS VOISINES dépendent du `meeting_type`, qui
    # n'a plus de sens hors mode réunion : ni de ce côté-ci (on ne montre pas de
    # lignée sur une journée de plantation), ni de l'autre (une édition qu'on a
    # sortie du mode réunion n'est plus une édition). Un événement peut porter un
    # type hérité d'avant la bascule — c'est voulu, rien n'est détruit
    # (ISC-1263) — donc la question se pose bien ici, à la lecture.
    return ScheduleEntry.none unless meeting_mode?

    # Sous-requête plutôt que jointure mergée : `visible_to` joint `buckets`
    # côté Recording, et merger ses jointures dans une relation ScheduleEntry
    # chercherait l'association sur le mauvais modèle.
    visible = Recording.visible_to(viewer, meeting_type.hub).active
                       .where(recordable_type: "ScheduleEntry")
    # ISC-1042 (#1161) — une édition ANNULÉE n'est ni « la dernière fois » ni la
    # suivante : elle n'a pas eu lieu. Le scope est le même que partout ailleurs.
    ScheduleEntry.not_cancelled.where(meeting_mode: true)
                 .where(meeting_type_id: meeting_type_id).where.not(id: id)
                 .where(id: visible.select(:recordable_id))
  end

  # LA porte, une seule fois : `organized_by?` (#1010) tranche pour tout le
  # monde — transitions de statut, ODJ, compte rendu, lien de visio.
  private def ensure_organizer!(user)
    return if organized_by?(user)

    raise NotOrganizerError, "seuls les organisateurs démarrent ou terminent la réunion"
  end

  # ── Lien de visio (ISC-821, T9 Réunions) ────────────────────────────────────
  # D13 — un organisateur obtient un lien Google Meet depuis la ligne Lieu, et
  # ce lien VA DANS LE LIEU. Pas de colonne nouvelle, et c'est délibéré : le
  # lien de visio d'un événement se lit déjà depuis `location`/`notes`
  # (`meeting_url`, ISC-57/168), toute l'app sait donc déjà l'afficher — la
  # fiche, la modale du calendrier, « Mes événements ». Un champ parallèle
  # aurait dédoublé la vérité et cassé la saisie à la main, qui reste le chemin
  # de secours quand Google n'est pas configuré (ou quand la visio est ailleurs).
  #
  # La garde vit ICI, au modèle, comme les transitions de statut : l'écran,
  # l'API polymorphe et la console y passent tous (règle spine).
  def create_meeting_link!(user, force: false)
    ensure_not_cancelled!
    raise NotOrganizerError, "il faut être une personne pour obtenir un lien de visio" unless can_create_meeting_link?(user)
    ancien = meeting_url
    raise MeetingLinkError, "un lien de visio est déjà là" if ancien.present? && !force
    # REMPLACER une salle qui existe change la porte de tout le monde : c'est
    # un geste d'organisation, pas d'accès. Organisateurs, créateur·ice de
    # l'événement ou admin du hub seulement.
    raise NotOrganizerError, "seuls les organisateurs remplacent le lien de visio" if ancien.present? && !can_replace_meeting_link?(user)

    url = GoogleMeet.creer_espace!
    # Remplacer plutôt qu'ajouter quand on refait le lien à dessein : deux
    # adresses dans le même champ Lieu, personne ne sait plus laquelle est la
    # bonne. Le séparateur « · » est celui de la fiche.
    lieu = location.to_s
    self.location =
      if ancien.present? && lieu.include?(ancien)
        lieu.sub(ancien, url)
      else
        [ lieu.strip.presence, url ].compact.join(" · ")
      end
    save!
    url
  end

  # 2026-11-03 — QUI obtient un lien de visio : TOUTE personne qui voit
  # l'événement (Michael, séance 10446). Ouvrir une salle n'est pas mener la
  # réunion : démarrer, terminer et l'ordre du jour restent aux seuls
  # organisateurs (`organized_by?`). La visibilité est gardée en amont
  # (`visible_recording!` à l'écran, le périmètre du jeton à l'API) ; un seul
  # lien par réunion reste garanti par `MeetingLinkError`. Nova (IA) n'ouvre
  # pas de salle à la place de quelqu'un.
  def can_create_meeting_link?(user)
    user.present? && !user.ai?
  end

  # `force=true` (remplacer le lien existant) : les organisateurs désignés, la
  # personne qui a créé l'événement, ou un·e admin du hub.
  def can_replace_meeting_link?(user)
    return false if user.blank? || user.ai?
    return true if organized_by?(user)

    rec = recording or return false
    return true if rec.creator_id == user.id

    hub = rec.bucket&.hub
    hub.present? && Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")
  end

  # ── Ordre du jour (ISC-811, T2 Réunions) ────────────────────────────────────
  # Points et pauses de la réunion, ordonnés par `position`. La garde d'écriture
  # (organisateurs seulement, D2) vit sur AgendaItem — au modèle, pas au
  # contrôleur — et lit le prédicat ci-dessous.
  has_many :agenda_items, -> { order(:position, :id) }, dependent: :destroy

  # D2 — QUI peut toucher l'ODJ : les organisateurs de l'événement, eux seuls.
  # Un seul prédicat, trois lecteurs : la garde du modèle (AgendaItem), l'écran
  # (affordances rendues ou pas) et les contrôleurs (web + API).
  #
  # #1010 — le « pas de repli sur le créateur ni sur les admins » d'origine est
  # LEVÉ, et il l'est en un seul endroit : la question « qui organise » se pose
  # désormais à `organized_by?`, repli compris. Tant que personne n'était
  # désigné, personne n'écrivait l'ODJ — vrai en théorie, intenable sur les
  # 1082 événements passés de prod qui n'ont aucun organisateur.
  def agenda_editable_by?(user) = actionable_by?(user)

  # ISC-1041 (#1161) — QUI PEUT AGIR sur la réunion, par opposition à qui
  # l'organise. Un événement ANNULÉ n'est jamais actionnable : on ne réécrit
  # pas l'ordre du jour ni le compte rendu d'une rencontre qui n'aura pas lieu.
  # Les deux questions restent distinctes — `organized_by?` continue de dire
  # « qui organise » (la fiche l'affiche, le rappel J-5 s'y adresse), et c'est
  # ce prédicat-ci qui garde les GESTES. Rétablir rouvre tout, sans rien
  # replanifier.
  def actionable_by?(user) = !cancelled? && organized_by?(user)

  # ── Propositions de points (ISC-1574→1588) ──────────────────────────────────
  # Ce que les participants SUGGÈRENT pour l'ordre du jour, à part de lui : les
  # organisateurs valident (→ point), suppriment ou reportent. La garde vit sur
  # `AgendaProposal` et lit les deux prédicats ci-dessous.
  has_many :agenda_proposals, -> { order(:created_at, :id) }, dependent: :destroy

  # QUI peut PROPOSER : les participants de l'événement et ses organisateurs
  # (`organized_by?`, repli #1010 compris), sur une réunion non annulée, en mode
  # réunion — et, pour un organisateur, seulement s'il peut écrire dans le
  # projet (#1170, la même frontière qu'un commentaire). Un seul prédicat, trois
  # lecteurs : la garde du modèle, l'écran (formulaire rendu ou pas) et l'API.
  #
  # Décision Michael, 2026-09-29 (PR #1406) — L'EXCEPTION DU PARTICIPANT DÉSIGNÉ :
  # un participant désigné de CET événement propose même s'il n'a que la lecture
  # du projet. Elle est étroite : déposer et retirer SA proposition, ici, rien
  # d'autre (le modèle la borne, `AgendaProposal#exception_du_participant?`). Un
  # organisateur non participant reste soumis à #1170, un lecteur non
  # participant reste refusé.
  def proposable_by?(user)
    return false if user.blank? || user.ai? || cancelled? || !meeting_mode?
    return false if proposals_closed?

    participant = participant_ids.include?(user.id)
    return false unless participant || organized_by?(user)
    return true if participant

    projet = recording&.bucket
    projet.present? && ProjectWriteGuarded.writable?(projet, user)
  end

  # Décision Michael, 2026-09-29 (PR #1406) — LES PROPOSITIONS SE FERMENT avec
  # la réunion. Deux signaux, parce que le premier ne suffit pas : la réunion
  # TERMINÉE (`meeting_ended?`), et l'événement PASSÉ que personne n'a démarré
  # ni terminé — mesuré en prod le 2026-09-01, 1082 événements passés sur 1084
  # n'avaient jamais été « terminés », et leur laisser le formulaire ouvert
  # aurait ouvert des propositions sur des réunions tenues depuis des mois. Une
  # réunion EN COURS reste ouverte même au-delà de son heure de fin prévue : on
  # y est encore. (Hors mode réunion, la question ne se pose pas : il n'y a pas
  # de propositions du tout.) Fermer ne fige rien : les organisateurs gardent
  # leurs gestes sur les propositions déjà là — c'est après la réunion qu'on
  # reporte ce qu'on n'a pas traité.
  def proposals_closed?
    return false if meeting_running?

    meeting_ended? || meeting_past?
  end

  # ISC-1579 — LA PROCHAINE ÉDITION où reporter une proposition : même type de
  # réunion, en mode réunion, non annulée, hors corbeille et archives, ni cet
  # événement ni un parent de série, et qui commence dans le FUTUR — après
  # maintenant ET après cette réunion-ci (reporter vers une édition antérieure
  # ne serait pas « la prochaine »). Bornée à ce que `viewer` voit : les
  # éditions vivent dans des projets différents du hub, et déposer une
  # proposition dans un projet qu'on ne voit pas serait une porte dérobée.
  # Nil sans type.
  def postpone_target(viewer)
    return nil unless meeting_type_id && viewer

    apres = [ Time.current, starts_at ].compact.max
    visible = Recording.visible_to(viewer, meeting_type.hub).active.where(recordable_type: "ScheduleEntry")
    ScheduleEntry.not_cancelled.where(meeting_mode: true, meeting_type_id: meeting_type_id)
                 .where.not(id: id).where.not(recurrence_role: "series")
                 .where("schedule_entries.starts_at > ?", apres)
                 .where(id: visible.select(:recordable_id))
                 .order(:starts_at, :id).first
  end

  # Le TOTAL prévu, recalculé d'office à chaque rendu — jamais stocké : une
  # somme stockée peut mentir, une somme calculée jamais. Les items non minutés
  # comptent zéro (l'ODJ vit très bien à moitié minuté). Somme SQL sur un scope
  # FRAIS, pas sur le cache d'association : le total se rend aussi en pleine
  # diffusion, juste après un destroy que le cache n'aurait pas encore digéré.
  def agenda_total_minutes = AgendaItem.where(schedule_entry_id: id).sum(:duration_minutes)
  def agenda_pause_minutes = AgendaItem.where(schedule_entry_id: id, kind: "pause").sum(:duration_minutes)

  # ISC-1062 (#1168) — « n/N points traités », recalculé à chaque rendu comme le
  # total prévu, jamais stocké. Les PAUSES ne comptent pas : elles ne se traitent
  # pas, les compter ferait un dénominateur qu'on ne pourrait jamais atteindre.
  def agenda_points_count = AgendaItem.where(schedule_entry_id: id, kind: "point").count
  def agenda_covered_count = AgendaItem.covered.where(schedule_entry_id: id, kind: "point").count

  # La durée de l'ÉVÉNEMENT, en face de laquelle le total se lit (« 2 h 30
  # prévues · sur 7 h »). Nil pour une journée entière ou sans heure de fin :
  # on n'invente pas un « sur » qui ne veut rien dire.
  def event_duration_minutes
    return nil if all_day || starts_at.blank? || ends_at.blank? || ends_at <= starts_at
    ((ends_at - starts_at) / 60).round
  end

  # Le total DÉPASSE-t-il l'événement ? — le ton d'alerte discret de l'écran.
  def agenda_overrun? = event_duration_minutes.present? && agenda_total_minutes > event_duration_minutes

  # Michael, 2026-11-10 : « voir l'heure de chaque point dans la liste ». L'heure
  # PRÉVUE de début de chaque item : l'heure de la réunion, plus les durées
  # cumulées de ce qui le précède. Dès qu'un item n'a pas de durée, la suite
  # n'a plus d'heure : on n'invente pas un horaire qu'on ne connaît pas. Rien
  # pour une journée entière (pas d'heure de départ). Rendu à chaque diffusion,
  # jamais stocké, comme le total.
  def agenda_start_times(items = AgendaItem.ordered.where(schedule_entry_id: id).to_a)
    return {} if all_day || starts_at.blank?

    cursor = starts_at
    items.each_with_object({}) do |item, out|
      break out if cursor.nil?

      out[item.id] = cursor
      cursor = item.duration_minutes.present? ? cursor + item.duration_minutes.minutes : nil
    end
  end

  # ── Point courant (ISC-828, T3 Réunions) ────────────────────────────────────
  # L'avancement est 100 % MANUEL (D9) et n'existe que PENDANT la réunion. Deux
  # gestes, gardés AU MODÈLE comme le statut (règle spine — l'écran, l'API et la
  # console passent tous ici) : « passer à ce point » et « terminer ce point »
  # (qui avance au suivant de l'ODJ, ou libère s'il n'y en a plus).
  belongs_to :current_agenda_item, class_name: "AgendaItem", optional: true

  def move_to_agenda_item!(item, user)
    ensure_meeting!
    ensure_organizer!(user)
    raise MeetingStateError, "la réunion n'est pas en cours" unless meeting_running?

    if item
      raise MeetingStateError, "ce point n'appartient pas à cet ordre du jour" unless item.schedule_entry_id == id
      # ISC-1061 (#1168) — passer à un point le DÉ-MARQUE : un point en cours
      # n'est pas un point traité, et on y revient précisément parce qu'il
      # rouvre. Au passage, on garde la trace qu'il a été abordé (le compte rendu
      # en a besoin). Diffusion tue : celle d'en bas rejoue tout pour tout le monde.
      item.mark_addressed!
      update!(current_agenda_item: item, current_agenda_item_since: Time.current)
    else
      update!(current_agenda_item: nil, current_agenda_item_since: nil)
    end
    AgendaItem.diffuser(self)
  end

  # ISC-1061 (#1168) — « Terminer ce point » EST le geste « marquer traité »
  # appliqué au point courant : une seule porte, pas deux chemins qui divergent.
  # Une PAUSE ne se marque pas traitée : « Pause terminée » la CONFIRME
  # (`AgendaItem#confirm_pause!`, Michael 2026-12-17), puis le curseur avance.
  def finish_current_agenda_item!(user)
    ensure_meeting!
    ensure_organizer!(user)
    raise MeetingStateError, "aucun point n'est en cours" if current_agenda_item.nil?

    courant = current_agenda_item
    return courant.cover!(user) if courant.point?

    courant.confirm_pause!(user)
  end

  # Le curseur avance au premier point NON TRAITÉ en aval — et non plus
  # mécaniquement au suivant par position : depuis #1168, les points réglés
  # ailleurs sont déjà soldés, s'arrêter dessus ferait perdre le fil. Quand il
  # n'y a plus rien à traiter, le curseur se libère, comme en fin d'ODJ.
  # Une pause confirmée terminée n'est plus candidate ; les autres le restent.
  def advance_to_next_uncovered!(user)
    ensure_meeting!
    depuis = current_agenda_item&.position
    suivant = AgendaItem.ordered.uncovered.where(schedule_entry_id: id)
                        .where("position > ?", depuis).first
    move_to_agenda_item!(suivant, user)
  end

  # ── Relevé d'actions (ISC-813/814, T5 Réunions) ─────────────────────────────
  # Les actions posées en séance, ordonnées par `position`. OUVERTES à tous
  # ceux qui ont accès à l'événement (D2) — aucune garde organisateurs : la
  # frontière est la visibilité du recording, tenue par les contrôleurs.
  has_many :meeting_actions, -> { order(:position, :id) }, dependent: :destroy
  # Les décisions consignées pendant la séance (Michael, 2026-12-17) : de
  # l'événement, pas d'un point. Elles nourrissent le compte rendu et le registre.
  # Une ligne « ce n'est pas une décision » (`dismissed_at`) n'en est pas une :
  # seul le lecteur du registre (`MeetingDecisionReader`) la connaît. Elle part
  # avec l'événement par la clé étrangère.
  has_many :meeting_decisions, -> { kept.order(:position, :id) }, dependent: :destroy
  has_many :register_decisions, -> { order(:position, :id) }, class_name: "MeetingDecision", inverse_of: :schedule_entry

  # ── Présence en direct + présents réels (ISC-819/820, T3 Réunions) ──────────
  # « Présent » = un battement du canal de présence plus frais que le délai de
  # grâce — jamais un état stocké qu'un onglet planté laisserait mentir. Le
  # battement client arrive toutes les ~15 s ; la grâce absorbe un rechargement
  # de page et un battement manqué avant d'éteindre le rond.
  PRESENCE_GRACE = 40.seconds

  has_many :meeting_presences, dependent: :destroy

  # Enregistre un battement. Retourne true quand l'AFFICHAGE a changé (personne
  # nouvellement présente, ou nouvellement comptée « présente réelle ») — c'est
  # le signal de rediffusion de la section Participants, et lui seul : les
  # battements de croisière ne font pas broadcaster la page en boucle.
  def touch_presence!(user)
    return false if user.nil?

    now = Time.current
    presence = meeting_presences.find_or_initialize_by(user_id: user.id)
    was_present = presence.persisted? && presence.last_seen_at >= now - PRESENCE_GRACE
    newly_attended = meeting_running? && presence.attended_at.nil?
    presence.last_seen_at = now
    presence.attended_at = now if newly_attended
    presence.save!
    !was_present || newly_attended
  rescue ActiveRecord::RecordNotUnique
    retry
  end

  def present_user_ids = meeting_presences.fresh.pluck(:user_id)

  # Les « présents réels » : vus pendant que la réunion tournait (ISC-820). La
  # section Participants les nomme après coup, l'API les sert (ISC-822).
  def attended_users
    User.where(id: meeting_presences.attended.select(:user_id)).par_nom
  end

  # Rejoue la section Participants (rendu user-agnostique) chez tous les
  # abonnés de la page — même mécanique que l'ODJ (D6, record-level).
  def broadcast_participants!
    Turbo::StreamsChannel.broadcast_update_to(
      [ self, :meeting ],
      target: ActionView::RecordIdentifier.dom_id(self, :participants_stream),
      partial: "schedule_entries/participants_stream",
      locals: { entry: self }
    )
  end

  # ── #1140 — POINTER LES HEURES DE TOUS LES PARTICIPANTS ─────────────────────
  # Après une réunion, tout le monde doit pointer la MÊME ligne : même projet,
  # même jour, même durée, une note qui dit de quelle réunion il s'agit. Au
  # Semisto Day du 2026-09-04 — six personnes, la journée entière — chacun
  # aurait dû ouvrir son tiroir et retaper six fois la même chose : six
  # occasions de ne pas le faire. L'organisateur le fait une fois, pour tout le
  # monde, et chacun garde la main sur SA ligne après coup (elle lui appartient,
  # `mine!` la lui rend modifiable et jetable).
  #
  # Les gardes vivent ICI, comme le statut (D9) et l'ordre du jour (D2) :
  # l'écran, l'API polymorphe et la console passent tous par cette méthode — la
  # règle spine ne tient jamais que par la porte la mieux gardée.

  # Le refus de POINTER SUR UN PROJET QUI NE COMPTE PAS LES HEURES (#112) — un
  # refus distinct des deux autres, parce qu'il se répare autrement : ce n'est
  # ni « qui » ni « quand », c'est un réglage du projet.
  class TimeTrackingDisabledError < StandardError; end
  # Le refus de la SAISIE : personne de cochée, durée absente, ou quelqu'un qui
  # n'appartient pas au hub qui porte la réunion.
  class GroupTimesheetError < StandardError; end

  # Le geste n'existe qu'APRÈS. DEUX RÉGIMES depuis #1255 (ISC-1259), parce que
  # « après » ne se mesure pas pareil des deux côtés de la case :
  #
  #   • EN MODE RÉUNION — la règle d'origine : réunion terminée à la main (D9),
  #     ou passée sans que personne n'ait cliqué « Démarrer ».
  #   • HORS MODE RÉUNION — simplement `meeting_past?`. Les deux prédicats
  #     ci-dessus supposent un « Démarrer » qui n'existe plus ici : s'y fier
  #     fermerait le pointage pour toujours sur une journée de travail à la
  #     pépinière, qui est précisément le cas où il sert le plus.
  #
  # Avant, dans les deux régimes, il n'y a encore rien à pointer — une durée
  # pointée avant la fin serait une prévision.
  def group_timesheets_available?
    return meeting_past? unless meeting_mode?

    meeting_ended? || can_record_past_meeting?
  end

  # Les personnes CONCERNÉES : l'union des invités et des présents relevés.
  # Membres humains du hub par construction — les deux listes passent par
  # `designatable_ids`. Les intervenants extérieurs d'un transcript sont des
  # Contacts (#1110) : ils n'ont pas de compte, donc pas de ligne d'heures.
  #
  # ISC-1449 — et les personnes qui ont DÉJÀ une ligne sur cette réunion : la
  # modale de correction doit pouvoir les montrer cochées, sinon une ligne
  # pointée pour quelqu'un qui n'est plus invité serait jetée sans qu'on la
  # voie (une personne absente de la saisie est une personne décochée).
  def group_timesheet_people
    ids = participant_ids + meeting_presences.attended.pluck(:user_id) + group_timesheets_logged.pluck(:user_id)
    User.where(id: ids.uniq).par_nom
  end

  # Cochés par défaut : les PRÉSENTS relevés si la réunion en a (ISC-820 sait
  # qui était vraiment là), sinon tous les invités — la meilleure hypothèse
  # quand personne n'était sur la page. L'organisateur décoche ce qu'il veut.
  def group_timesheet_default_ids
    presents = meeting_presences.attended.pluck(:user_id)
    presents.any? ? presents : participant_ids
  end

  # La durée PRÉREMPLIE, en heures : 150 min → 2,5. Arrondie au quart d'heure,
  # le pas du champ — une valeur hors pas ferait refuser la saisie par le
  # navigateur au lieu de se laisser corriger. Nil pour une journée entière ou
  # sans heure de fin (`event_duration_minutes`) : le champ reste VIDE plutôt
  # que d'inventer une durée que personne n'a décidée.
  def group_timesheet_hours
    minutes = event_duration_minutes or return nil
    ((minutes / 15.0).round * 0.25).round(2)
  end

  # Le JOUR pointé : celui de la réunion DANS LE FUSEAU DU HUB. La production
  # tourne en UTC — une réunion de 23 h à Bruxelles y tombe le lendemain, et les
  # heures atterriraient au mauvais jour sans que personne ne le voie.
  def group_timesheet_day
    zone = recording&.bucket&.hub&.timezone.presence || Time.zone.name
    (starts_at || recording&.created_at)&.in_time_zone(zone)&.to_date
  end

  # ── QUI POINTE LES HEURES D'UN ÉVÉNEMENT (Michael, 2026-12-17) ────────────
  # Avant : les seuls organisateurs, et l'admin du hub seulement quand personne
  # n'était désigné (repli #1010). Sur l'inauguration ULB (10619), organisée
  # par deux collègues, Michael, participant et admin, ne pouvait rien pointer.
  # Deux portées désormais :
  #   • :group, le lot de tout le monde : organisateurs ET admins du hub ;
  #   • :self, SA ligne et rien d'autre : toute personne concernée (invitée ou
  #     relevée présente) qui n'a pas la portée de groupe.
  # Nova n'a aucune des deux. Un seul prédicat pour la garde, l'écran et l'API.
  def group_timesheets_composable_by?(user)
    return false if user.blank? || user.ai?
    return true if organized_by?(user)

    hub = recording&.bucket&.hub
    hub.present? && Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")
  end

  def timesheet_concerned?(user)
    return false if user.blank? || user.ai?

    participant_ids.include?(user.id) || meeting_presences.attended.exists?(user_id: user.id)
  end

  def group_timesheet_scope_for(user)
    return :group if group_timesheets_composable_by?(user)

    :self if timesheet_concerned?(user)
  end

  # La porte des deux gestes : qui, et pour qui. En portée :self, la liste ne
  # peut contenir que la personne elle-même.
  private def ensure_timesheet_scope!(by, ids)
    portee = group_timesheet_scope_for(by)
    raise NotOrganizerError, "seuls les organisateurs, les admins du hub et les participants pointent les heures" if portee.nil?
    raise NotOrganizerError, "un participant ne pointe que ses propres heures" if portee == :self && ids.any? && ids.uniq != [ by.id ]

    portee
  end

  # LE GESTE. Tout ou rien : une transaction, aucune ligne partielle si une
  # validation échoue. `people` = [{ user_id:, kilometers:, billable:,
  # beyond_package: }] — normalisé par l'appelant, pour que l'écran et l'API
  # disent la même chose. `beyond_package` (#1242) est FACULTATIF et faux par
  # défaut : un appelant qui l'ignore pointe exactement comme avant.
  def compose_group_timesheets!(by:, hours:, description: nil, people: [])
    raise NotOrganizerError, "seuls les organisateurs pointent les heures de la réunion" if by.nil? || by.ai?
    lignes = Array(people).uniq { |p| p[:user_id].to_i }
    ids = lignes.map { |l| l[:user_id].to_i }
    ensure_timesheet_scope!(by, ids)
    raise MeetingStateError, "la réunion n'est pas terminée" unless group_timesheets_available?

    projet = recording&.bucket
    raise TimeTrackingDisabledError, "le suivi du temps est désactivé sur ce projet" unless projet&.time_tracking_enabled?

    raise GroupTimesheetError, "aucune personne cochée" if lignes.empty?

    intrus = ids - designatable_ids(ids)
    raise GroupTimesheetError, "hors du hub : #{intrus.join(', ')}" if intrus.any?

    gens = User.where(id: ids).index_by(&:id)
    jour = group_timesheet_day
    note = description.presence

    transaction do
      lignes.map do |ligne|
        Timesheet.compose_for!(
          project: projet, creator: by,
          sheet: Timesheet.new(user: gens.fetch(ligne[:user_id].to_i), worked_on: jour, hours: hours,
                               billable: ligne[:billable] != false,
                               beyond_package: ligne[:beyond_package] == true,
                               kilometers: ligne[:kilometers].presence || 0,
                               # ISC-1448 — la ligne sait d'où elle vient.
                               description: note, schedule_entry: self)
        )
      end
    end
  end

  # ── ISC-1448/1449 — LES LIGNES DE CETTE RÉUNION, et leur correction ─────────
  # Premier CA mené avec le gestionnaire de réunions (2026-09) : Michael a tapé
  # « 2 » dans chaque champ km en croyant saisir des heures, et il n'existait
  # aucun moyen de rouvrir LE lot — « modifier le lot après coup n'existe pas »
  # disait le contrôleur. Ça existe maintenant, et c'est le modèle qui sait
  # quelles lignes sont celles de la réunion.

  # La NOTE PAR DÉFAUT du lot : le titre de la réunion, borné comme le champ.
  def group_timesheet_default_note = recording&.title.to_s.truncate(Timesheet::NOTE_MAX)

  # Les lignes ACTIVES de cette réunion, deux voies :
  #   • par `schedule_entry_id` — toute ligne pointée depuis la page depuis
  #     ISC-1448, quelle que soit sa note aujourd'hui ;
  #   • à défaut, le REPLI d'avant la colonne : même projet, même jour, la note
  #     par défaut (le titre), et PAS rattachée à une autre réunion — une ligne
  #     qui appartient à un autre lot ne se fait pas voler parce qu'il a eu lieu
  #     le même jour sous le même titre.
  # Les lignes du repli se rattachent à la première correction (elles reçoivent
  # l'id), si bien que le repli ne sert qu'une fois par ligne.
  def group_timesheets_logged
    projet = recording&.bucket
    jour = group_timesheet_day
    return Timesheet.none if projet.nil? || jour.nil?

    base = Timesheet.joins(:recording).merge(Recording.active).where(recordings: { bucket_id: projet.id })
    base.where(schedule_entry_id: id)
        .or(base.where(schedule_entry_id: nil, worked_on: jour, description: group_timesheet_default_note))
        .order(:id)
  end

  # Le bouton de la page et la modale s'en servent pour basculer en mode
  # correction : dès qu'une ligne existe, le geste n'est plus « pointer » mais
  # « corriger », et refaire un lot par-dessus serait précisément le doublon
  # qu'on cherche à éviter.
  def group_timesheets_logged? = group_timesheets_logged.exists?

  # LA CORRECTION. Même contrat d'entrée que `compose_group_timesheets!`, mêmes
  # gardes, même transaction — tout ou rien — mais trois gestes au lieu d'un :
  #   • une personne cochée qui a déjà sa ligne → la ligne est MISE À JOUR
  #     (heures, km, nature, hors forfait, note) et rattachée à la réunion ;
  #   • une personne cochée sans ligne → une ligne est CRÉÉE, comme au premier
  #     pointage ;
  #   • une personne DÉCOCHÉE qui avait sa ligne → sa ligne part À LA CORBEILLE
  #     du projet, réversible depuis la corbeille comme n'importe quel recording
  #     — on ne détruit pas du travail pointé sur un décochage.
  # Renvoie `{ updated:, created:, trashed: }`, trois listes de recordings :
  # l'écran en fait sa phrase de confirmation, l'appelant y retrouve ce qu'il
  # a touché.
  #
  # Une personne qui aurait DEUX lignes actives (un doublon d'avant) : la
  # première est corrigée, l'autre n'est pas touchée — elle reste visible dans
  # « Mes heures », où son propriétaire la jette. Corriger les deux au même
  # chiffre laisserait le doublon, en jeter une à sa place serait décider pour
  # lui laquelle était la bonne.
  def update_group_timesheets!(by:, hours:, description: nil, people: [])
    raise NotOrganizerError, "seuls les organisateurs corrigent les heures de la réunion" if by.nil? || by.ai?
    lignes = Array(people).uniq { |p| p[:user_id].to_i }
    ids = lignes.map { |l| l[:user_id].to_i }
    portee = ensure_timesheet_scope!(by, ids)
    raise MeetingStateError, "la réunion n'est pas terminée" unless group_timesheets_available?

    projet = recording&.bucket
    raise TimeTrackingDisabledError, "le suivi du temps est désactivé sur ce projet" unless projet&.time_tracking_enabled?

    raise GroupTimesheetError, "aucune personne cochée" if lignes.empty?

    intrus = ids - designatable_ids(ids)
    raise GroupTimesheetError, "hors du hub : #{intrus.join(', ')}" if intrus.any?

    gens = User.where(id: ids).index_by(&:id)
    jour = group_timesheet_day
    note = description.presence
    existantes = group_timesheets_logged.includes(:recording).group_by(&:user_id)
    # Portée :self : sa ligne seule, jamais celles des autres (ni corrigées ni jetées).
    existantes = existantes.slice(by.id) if portee == :self

    transaction do
      updated = []
      created = []
      lignes.each do |ligne|
        user_id = ligne[:user_id].to_i
        if (feuille = existantes[user_id]&.first)
          attributs = { hours: hours, billable: ligne[:billable] != false,
                        beyond_package: ligne[:beyond_package] == true,
                        description: note, schedule_entry: self }
          # #749 — le verrou anti-double-remboursement, le même que le tiroir :
          # une ligne déjà ramassée par une note de frais garde ses kilomètres.
          attributs[:kilometers] = ligne[:kilometers].presence || 0 unless feuille.mileage_claim_id?
          feuille.update!(attributs)
          # Le titre du recording porte les heures : il mentirait après coup.
          feuille.recording.update!(title: feuille.recording_title)
          updated << feuille.recording
        else
          created << Timesheet.compose_for!(
            project: projet, creator: by,
            sheet: Timesheet.new(user: gens.fetch(user_id), worked_on: jour, hours: hours,
                                 billable: ligne[:billable] != false,
                                 beyond_package: ligne[:beyond_package] == true,
                                 kilometers: ligne[:kilometers].presence || 0,
                                 description: note, schedule_entry: self)
          )
        end
      end
      trashed = existantes.except(*ids).values.flatten.map { |feuille| feuille.recording.trash! }
      { updated: updated, created: created, trashed: trashed }
    end
  end

  # ── ISC-1457/1458 — CE QUE CET ÉVÉNEMENT PORTE, AVANT DE LE SUPPRIMER ───────
  # Ménage du calendrier (2026-09-21) : des doublons hérités de l'import Notion,
  # des fiches sans une ligne de contenu, et à chaque fois la même hésitation
  # avant de jeter — « et si des heures étaient accrochées là-dessous ? ». Rien
  # sur la page ne répondait : le seul endroit qui savait était la modale de
  # pointage, réservée aux organisateurs d'un événement passé, et qui ne montre
  # rien tant qu'on ne l'ouvre pas.
  #
  # Ce qu'une suppression coûte vraiment, et qu'il faut dire juste : PAS les
  # heures — la clé étrangère est `on_delete: :nullify`, la ligne survit dans
  # « Mes heures » et dans le reporting du projet, et l'événement lui-même part
  # à la corbeille, réversible. Ce qui se perd, c'est le RATTACHEMENT : la seule
  # trace de la réunion d'où ces heures sortaient.

  # Les lignes RATTACHÉES : celles qui portent l'id de cet événement. Un fait,
  # pas une supposition — et le seul ensemble que le total additionne.
  def timesheets_rattaches
    Timesheet.joins(:recording).merge(Recording.active)
             .where(schedule_entry_id: id)
             .preload(:user, :recording).order(:worked_on, :id)
  end

  # Les lignes PRÉSUMÉES : même projet, même jour, rattachées à RIEN. Une
  # présomption, et l'écran le dit avec ce mot : elles peuvent tout aussi bien
  # sortir du tiroir de quelqu'un qui travaillait ailleurs ce jour-là. Elles ne
  # comptent dans aucun total et aucun geste de masse ne les prend.
  #
  # Maille VOLONTAIREMENT plus large que le repli de `group_timesheets_logged`,
  # qui exige en plus la note par défaut : ce repli-là s'apprête à ÉCRIRE sur les
  # lignes qu'il retient, alors qu'ici on ne fait que montrer. Le coût d'une
  # ligne montrée en trop est une seconde de lecture ; celui d'une ligne
  # manquante est la suppression qu'on regrette.
  def timesheets_presumes
    projet = recording&.bucket
    jour = group_timesheet_day
    return Timesheet.none if projet.nil? || jour.nil?

    Timesheet.joins(:recording).merge(Recording.active)
             .where(recordings: { bucket_id: projet.id })
             .where(schedule_entry_id: nil, worked_on: jour)
             .preload(:user, :recording).order(:id)
  end

  # Le total des lignes rattachées, pour la phrase de l'en-tête et celle de la
  # modale du calendrier — calculé ici, jamais recompté dans une vue.
  def timesheets_rattaches_hours = timesheets_rattaches.sum(&:hours)

  # ── Mode projection (ISC-830, T10 Réunions) ─────────────────────────────────
  # LE MUR. La même réunion, rendue pour être lue de l'autre bout de la salle :
  # le point courant en très grand, le temps, la suite de l'ordre du jour et les
  # actions posées. Son propre FLUX (`[self, :projection]`) et sa propre cible,
  # et c'est tout le sujet : les diffusions de la page réunion rejouent les
  # partials de la page réunion, à sa taille — les recevoir ici y injecterait du
  # 14 px au milieu d'un écran fait pour être lu à cinq mètres.
  def broadcast_projection!
    Turbo::StreamsChannel.broadcast_update_to(
      [ self, :projection ],
      target: ActionView::RecordIdentifier.dom_id(self, :projection_stream),
      partial: "schedule_entries/projections/stream",
      locals: { entry: self }
    )
  end

  # ── v2 : le direct de la page réunion (`MeetingChannel`) ────────────────────
  # La page React ne lit pas les flux Turbo : elle reçoit ici un simple signal
  # et relit la réunion par l'API. Démarrer, passer d'un point à l'autre ou
  # terminer change l'interface de TOUS ceux qui ont la page ouverte, pas
  # seulement celle de l'organisateur. Le signal part APRÈS le commit : relu
  # trop tôt, l'état serait encore l'ancien.
  def meeting_live_stream = "meeting_live:#{id}"

  def broadcast_meeting_live!
    stream = meeting_live_stream
    payload = { type: "changed" }
    ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(stream, payload) }
  end

  # ── Fin de réunion : la proposition de recharger (ISC-864/865, #1024) ───────
  # Le défaut réparé : `end_meeting!` ne diffusait que sur `[self, :projection]`
  # — LE MUR — alors que la page de réunion est abonnée à `[self, :meeting]`.
  # Quand l'organisateur terminait, sa page à lui repassait en mode
  # post-réunion (son propre POST le redirige) et TOUTES les autres restaient en
  # « réunion en cours », chrono qui tourne, jusqu'à un rechargement manuel que
  # rien ne motivait.
  #
  # Ce qui part ici n'est PAS un rechargement : c'est une PROPOSITION de
  # recharger, avec deux gestes. La cible est étroite et dédiée — remplacer la
  # page ou une large section serait un rechargement déguisé, et emporterait la
  # note qu'on est en train d'écrire (seule « Mes notes » s'enregistre toute
  # seule ; l'ajout d'action, l'ajout de point à l'ODJ et le commentaire, non).
  #
  # La diffusion vit au MODÈLE et pas dans le contrôleur web (règle spine) :
  # l'écran et l'API terminent la même réunion, et une règle écrite dans une
  # seule des deux portes serait fausse dans l'autre.
  #
  # Le rendu est USER-AGNOSTIQUE — une diffusion Turbo part une fois pour tous
  # les abonnés, l'organisateur compris. C'est le contrôleur Stimulus, dans
  # chaque navigateur, qui décide de montrer ou non la bannière d'après l'ÉTAT
  # DU DOM (le bandeau « réunion en cours » est-il encore là ?), jamais d'après
  # l'identité du lecteur : le serveur, ici, ne sait pas à qui il parle.
  def broadcast_meeting_ended!(ended_by)
    Turbo::StreamsChannel.broadcast_update_to(
      [ self, :meeting ],
      target: ActionView::RecordIdentifier.dom_id(self, :meeting_ended_notice),
      partial: "schedule_entries/meeting_ended_notice",
      locals: { entry: self, ended_by: ended_by }
    )
  end

  # ── Notes par personne (ISC-812, T4 Réunions) ───────────────────────────────
  # Une note Lexxy PAR PERSONNE (D7), créée implicitement à la première
  # écriture. La garde (seul l'auteur écrit la sienne) et le live (D6,
  # record-level) vivent sur MeetingNote. Triées de la plus fraîche à la plus
  # ancienne : c'est l'ordre de la liste « Autres prises de notes » du mockup.
  has_many :meeting_notes, -> { order(updated_at: :desc, id: :desc) }, dependent: :destroy

  # ── Compte rendu par Nova (ISC-815/831/832, T8 Réunions) ────────────────────
  # Le CR va dans `minutes` (D3) ; ces trois colonnes disent seulement qui l'a
  # écrit, quand, et sous quel gabarit. Les suggestions d'actions oubliées
  # vivent à côté — rien ne rejoint le relevé sans un clic humain.
  has_many :meeting_action_suggestions, -> { ordered }, dependent: :destroy

  # Le CR est-il de Nova, ET intact ? Deux questions en une, et c'est voulu :
  # une retouche humaine sur un CR de Nova en fait du travail humain, qu'on
  # protège comme tel. L'empreinte tranche — l'horodatage seul mentirait.
  def nova_minutes? = nova_minutes_at.present? && minutes? && minutes_digest == nova_minutes_digest

  # Y a-t-il quelque chose à PROTÉGER ? — un CR écrit à la main, ou un CR de
  # Nova retouché depuis. Un CR de Nova intact, lui, se re-rédige librement :
  # c'est ce qui rend le geste rejouable.
  def minutes_written_by_hand? = minutes? && !nova_minutes?

  # L'empreinte du TEXTE, pas du HTML : ActionText réécrit les attributs
  # (identifiants d'ancre, espaces) sans que le compte rendu ait changé d'un mot.
  def minutes_digest
    return nil unless minutes?
    Digest::SHA256.hexdigest(minutes.body.to_plain_text.strip)
  end

  # QUI peut demander le compte rendu à Nova (Michael, 2026-11-10). Jusqu'ici
  # les seuls organisateurs : sur une réunion où un organisateur est désigné, un
  # participant qui avait déposé le transcript et attribué les voix ne voyait
  # que « Écrire le compte rendu », et l'admin du hub non plus. Déposer et
  # attribuer étant ouverts à quiconque voit l'événement, la suite logique
  # (demander la rédaction) l'est désormais aux organisateurs, aux participants
  # désignés et aux admins du hub. Nova en reste exclue, l'événement annulé
  # aussi. La protection d'un compte rendu écrit à la main ne bouge pas.
  # Un seul prédicat, trois lecteurs : la garde, l'écran et l'API.
  def minutes_requestable_by?(user)
    return false if user.blank? || user.ai? || cancelled?
    return true if organized_by?(user) || participant_ids.include?(user.id)

    hub = recording&.bucket&.hub
    hub.present? && Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")
  end

  # LA PORTE de la rédaction (règle spine — l'écran, l'API et la console passent
  # toutes ici). Trois refus, nommés séparément parce qu'ils appellent trois
  # réponses différentes : qui (pas organisateur), quand (réunion pas terminée),
  # quoi (un CR humain est là). Le travail lui-même part en job : un appel de
  # modèle d'IA ne se fait pas dans une requête.
  def request_minutes!(user, force: false)
    ensure_meeting!
    raise NotOrganizerError, "seuls les organisateurs, les participants et les admins du hub demandent le compte rendu à Nova" unless minutes_requestable_by?(user)
    raise MeetingStateError, "la réunion n'est pas terminée" unless meeting_ended?
    raise MinutesOverwriteError, "un compte rendu écrit à la main est déjà là" if minutes_written_by_hand? && !force

    # Déjà en file pour cette réunion : la rédaction qui vient servira aussi
    # cette demande-ci, en relancer une serait payer deux fois le même travail.
    MeetingMinutesJob.perform_later(id, user.id) unless MeetingMinutesJob.pending_for?(self)
  end

  # ISC-1034 (#1113) — LA PORTE DE L'ÉCRITURE À LA MAIN, sœur de la précédente.
  # Michael : « Pour certaines réunions, on n'enregistrera pas et on doit pouvoir
  # écrire le compte-rendu nous-mêmes. » C'était déjà vrai — via le formulaire de
  # TOUT l'événement — et ça le reste ici, sur le compte rendu seul.
  #
  # Aucune garde d'organisateur, délibérément : le compte rendu se saisissait
  # jusqu'ici par `schedule_entries#edit`, ouvert à quiconque voit l'événement.
  # Sortir le geste de son tiroir ne doit pas RESSERRER qui y a droit.
  #
  # Rien à faire pour « démarquer » le travail de Nova : `nova_minutes?` compare
  # l'empreinte du texte, si bien qu'un CR retouché redevient tout seul un CR
  # humain — et c'est lui que `MinutesOverwriteError` protège au prochain appel
  # de Nova.
  #
  # QUI a retouché, et quand (Michael, 2026-10-26 : « les organisateurs doivent
  # pouvoir éditer le compte rendu de Nova ») : la retouche se signe, pour que
  # la carte dise « Rédigé par Nova · retouché par Maëlle » au lieu de perdre son
  # badge en silence. Un enregistrement sans changement ne signe rien — c'est
  # l'empreinte du texte qui tranche, comme pour `nova_minutes?`.
  def write_minutes_by_hand!(user, html)
    ensure_meeting!
    avant = minutes_digest
    update!(minutes: html)
    update_columns(minutes_edited_by_id: user&.id, minutes_edited_at: Time.current) if minutes_digest != avant
    # ISC-1091 (#1173) — le résumé de Nova parlait de l'ANCIEN compte rendu.
    # Le garder ferait raconter à « La dernière fois » une réunion qui n'est plus
    # celle qui est écrite. On l'efface : le repli déterministe reprend la main
    # sur le texte qui vient d'être saisi, et la routine quotidienne (ou
    # « Regénérer le résumé ») en réécrit un. Un résumé écrit À LA MAIN reste
    # (Michael, 2026-12-16) : c'est à sa personne de le corriger, sauf quand le
    # compte rendu disparaît, et lui avec.
    forget_recap_summary! unless recap_summary_by_hand? && minutes?
    self
  end

  # L'ÉCRITURE, appelée par le job. Hors requête (`Current.user` nul) : rien à
  # garder ici, la garde a été passée à la demande. L'empreinte est calculée
  # APRÈS l'écriture, sur ce qu'ActionText a réellement stocké.
  #
  # `sources` : la matière que Nova avait sous les yeux (`MeetingMaterial#sources`),
  # figée ICI — recalculée plus tard, elle dirait ce qu'on a ajouté depuis.
  def write_nova_minutes!(html, template_title: nil, sources: nil)
    ensure_meeting!
    update!(minutes: html, nova_minutes_at: Time.current, nova_minutes_template: template_title,
            nova_minutes_sources: sources)
    update_columns(nova_minutes_digest: minutes_digest)
  end

  # Le compte rendu de Nova a-t-il été retouché DEPUIS sa rédaction ? Une
  # retouche antérieure (un CR humain que Nova a ensuite remplacé) ne compte pas.
  def nova_minutes_retouched?
    nova_minutes_at.present? && minutes? && !nova_minutes? &&
      minutes_edited_at.present? && minutes_edited_at > nova_minutes_at
  end

  # ── LE RÉSUMÉ NARRATIF (ISC-1091, #1173) ────────────────────────────────────
  # Ce que « La dernière fois » raconte à l'édition SUIVANTE. Écrit en même temps
  # que le compte rendu, par la même lecture de la même matière — c'est le job
  # qui appelle les deux, l'un après l'autre.
  #
  # `update_columns` : ni validation ni callback à jouer, et surtout AUCUNE
  # diffusion — le résumé ne vit pas sur la page de CETTE réunion, il ne s'y
  # affiche nulle part. Même patron que l'empreinte du compte rendu juste au-
  # dessus.
  #
  # Un résumé VIDE n'écrase rien : Nova qui oublie son marqueur ne doit pas
  # effacer celui d'une rédaction précédente. Pour l'effacer, il y a
  # `forget_recap_summary!`, et c'est un geste explicite.
  #
  # Un résumé corrigé À LA MAIN n'est plus jamais écrasé par un service (Nova, la
  # routine quotidienne) : `false`, comme pour un texte vide.
  def write_recap_summary!(texte)
    return false if texte.blank?
    return false if recap_summary_by_hand?

    update_columns(recap_summary: texte.to_s.strip, recap_summary_at: Time.current)
  end

  def forget_recap_summary!
    update_columns(recap_summary: nil, recap_summary_at: nil, recap_summary_edited_by_id: nil, recap_summary_edited_at: nil)
  end

  def recap_summary? = recap_summary.present?

  # ── LE RÉSUMÉ LU PARTOUT (Michael, 2026-12-16) ──────────────────────────────
  # Le même résumé (~150 mots) se lit dans le panneau de l'Agenda, en tête de la
  # page de l'événement et sous chaque édition de la page du type de réunion.
  # Une routine quotidienne (tâche planifiée de Claude, hors de l'app, pour ne
  # pas dépenser de jetons ici) écrit ceux des comptes rendus créés ou modifiés
  # la veille, par l'API (`PATCH …/recap_summary`, `source: "routine"`).
  RECAP_SUMMARY_MAX = 1500

  class RecapSummaryTooLong < StandardError; end

  # Une personne corrige le résumé : sa main se signe, et ni Nova ni la routine
  # ne le réécrivent ensuite. Le vider rend la main à la routine.
  def write_recap_summary_by_hand!(user, texte)
    raise MeetingStateError, "no minutes" unless minutes?

    texte = texte.to_s.strip
    return forget_recap_summary! if texte.empty?
    raise RecapSummaryTooLong if texte.length > RECAP_SUMMARY_MAX

    maintenant = Time.current
    update_columns(recap_summary: texte, recap_summary_at: maintenant,
                   recap_summary_edited_by_id: user&.id, recap_summary_edited_at: maintenant)
  end

  def recap_summary_by_hand? = recap_summary_edited_at.present? && recap_summary?

  # Les comptes rendus qui attendent leur résumé : écrits ou modifiés depuis
  # `since` (la veille par défaut), sans résumé ou avec un résumé plus ancien
  # que le compte rendu, jamais un résumé corrigé à la main.
  def self.awaiting_recap_summary(since:, before: nil)
    joins(:rich_text_minutes)
      .where(meeting_mode: true, recap_summary_edited_at: nil, action_text_rich_texts: { updated_at: since..before })
      .where("schedule_entries.recap_summary IS NULL OR schedule_entries.recap_summary = '' OR " \
             "schedule_entries.recap_summary_at < action_text_rich_texts.updated_at")
  end

  # ISC-832 — la DIFFUSION du compte rendu : il apparaît en direct sur la page
  # de tous ceux qui la regardent, et les participants (absents compris) en sont
  # prévenus par le mécanisme de notification de la spine — jamais un canal
  # parallèle. L'acteur est Nova quand c'est elle qui a écrit.
  def broadcast_minutes!
    Turbo::StreamsChannel.broadcast_update_to(
      [ self, :minutes ],
      target: ActionView::RecordIdentifier.dom_id(self, :minutes_stream),
      partial: "schedule_entries/minutes/stream",
      locals: { entry: self }
    )
  end

  # Les destinataires : les participants ET les organisateurs, moins l'acteur.
  # « Absents compris » est le point de l'ISC — on prévient les invités, pas les
  # présents : c'est précisément à qui n'était pas là que le CR sert le plus.
  def notify_minutes!(actor:)
    rec = recording or return
    destinataires = (participants.to_a + organizers.to_a).uniq - [ actor ]
    return if destinataires.empty?

    rec.notify!(kind: "meeting_minutes", actor: actor, recipients: destinataires)
  end
  # ── Transcript (ISC-816/824/825, T7 Réunions) ───────────────────────────────
  # UN transcript par réunion (D8), quelle que soit sa provenance : transcrit
  # sur le serveur depuis l'audio déposé, ou déposé tel quel au format
  # `{speaker, text}`. Annexe hors-spine, comme l'ODJ et les notes — ce qui
  # entre dans la spine, c'est le COMPTE RENDU (`minutes`).
  has_one :meeting_transcript, dependent: :destroy

  # LE PONT vers la matière du compte rendu (T8) — le point d'entrée que
  # `MeetingMaterial` appelle par son nom. Il a manqué le jour où T7 a été
  # livrée : la matière l'appelait déjà, mais par un `try`, si bien que son
  # absence ne s'est allumée nulle part. Nova a rédigé un compte rendu en
  # annonçant « aucune transcription disponible » alors que 854 répliques
  # l'attendaient à côté, et rien dans les journaux n'a bronché.
  #
  # `nil` tant que le transcript n'est pas `ready`, et c'est le cœur du critère :
  # `pending` et `processing` n'ont pas encore de lignes, `failed` et
  # `unavailable` n'en auront jamais. Une matière à moitié remplie serait pire
  # qu'une matière vide — Nova rédigerait sans savoir qu'il lui manque la moitié
  # de la réunion, et son compte rendu ne le dirait pas.
  def transcript_text
    return nil unless meeting_transcript&.ready?

    meeting_transcript.to_text.presence
  end

  # Un désigné à MOINS de cinq jours du début vient d'être prévenu par sa
  # désignation même : le rappel J-5 n'a plus rien à lui apprendre, et arriverait
  # dans la minute. On pose donc son marqueur tout de suite — le job du matin le
  # sautera. C'est la traduction exacte du critère « désigné à moins de 5 jours du
  # début, pas de rappel ».
  private def mark_imminent_organizers_reminded!(users)
    return if users.empty? || starts_at.blank?
    return if starts_at > OrganizerReminderJob.window_end

    schedule_entry_organizers.where(user_id: users.map(&:id)).update_all(reminded_at: Time.current)
  end

  # Parent/série (🔄) ↔ instances (🗓️). L'instance pointe sur le parent ; le
  # parent et les événements ponctuels ont series_id NULL.
  belongs_to :series_parent, class_name: "ScheduleEntry", foreign_key: :series_id, optional: true
  has_many :series_instances, class_name: "ScheduleEntry", foreign_key: :series_id, dependent: :nullify

  # ISC-269 — album photo de la session (lien externe, Google Photos…). Format
  # http(s) validé ; blanc autorisé (nil/"" = pas d'album, cf. AC-6/7).
  validates :photo_album_url, format: { with: %r{\Ahttps?://\S+\z} }, allow_blank: true

  # ── Page riche liée (G9) ─────────────────────────────────────────────────────
  # La page riche d'un événement = un `Document` recordable, rattaché comme ENFANT
  # de la Recording de cet événement (`parent_id`). Aucune FK dédiée, aucune
  # migration : la page hérite ainsi commentaires/versions/pièces jointes/recherche
  # /API du socle Recording. Portée `active` : une page mise à la corbeille (ou
  # archivée) n'est jamais retournée. Un seul Document par événement par
  # construction (les chemins de création gardent l'unicité).
  def page = recording&.children&.active&.find_by(recordable_type: "Document")&.recordable
  def page? = page.present?

  # G9 — FAIRE NAÎTRE la page de l'événement. Descendu du contrôleur de l'écran
  # (parité interface ↔ API) : l'écran et l'API composent la MÊME page, par le
  # chemin de la spine, abonnent l'auteur et journalisent la création. Garde
  # d'unicité : la page existante est rendue telle quelle, jamais doublée —
  # l'appelant distingue par `page` avant l'appel s'il veut dire « elle existe ».
  # Rend le recording du Document.
  def create_page!(by:, title: nil, body: nil)
    if (existante = page)
      return existante.recording
    end

    page_recording = Recording.compose!(
      bucket: recording.bucket, creator: by, parent: recording,
      recordable: Document.new,
      title: title.presence || I18n.t("ui.event_page_default_title", title: recording.title)
    )
    page_recording.recordable.update!(body: body)
    page_recording.subscribe!(by)
    page_recording.record_event!(actor: by, action: "created")
    page_recording
  end

  # ISC-445 — « le compte-rendu est-il fait ? ». Un rich text vide n'est pas nil :
  # ActionText garde un enregistrement dont le corps ne contient qu'un `<div>`
  # vide dès qu'on a ouvert l'éditeur sans rien écrire. On juge donc sur le TEXTE
  # BRUT, sinon l'icône du calendrier mentirait à la première ouverture du champ.
  def minutes? = minutes.body.present? && minutes.body.to_plain_text.strip.present?

  # ISC-446 — décision Michael du 2026-07-31 : **la page liée reste la référence,
  # le champ n'est qu'un résumé**. La rencontre est donc « documentée » dès que
  # l'un des deux porte quelque chose : un compte-rendu détaillé rédigé dans la
  # page ne doit pas laisser le calendrier prétendre qu'il n'y a rien.
  def documented? = minutes? || page?

  # ── Helpers d'affichage ──────────────────────────────────────────────────────
  def multi_day? = ends_at.present? && starts_at.present? && ends_at.to_date != starts_at.to_date

  # ── Logistique (parité legacy academy_training_sessions) ─────────────────────
  # À emporter : liste de chaînes (texte multi-lignes en entrée) ; animateurs : ids
  # de CONTACTS (2026-10-07, comme les animateurs de la formation).
  def packing_list = Array(self[:packing_list]).compact
  def packing_list=(value)
    lines = value.is_a?(String) ? value.split(/\r?\n/) : Array(value)
    self[:packing_list] = lines.map { |l| l.to_s.strip }.reject(&:blank?)
  end

  def facilitator_ids = Array(self[:facilitator_ids]).map(&:to_i)
  def facilitator_ids=(value)
    self[:facilitator_ids] = Array(value).reject(&:blank?).map(&:to_i).uniq
  end

  # Durcissement : les animateur·rices d'une séance sont des contacts du hub de
  # son projet. Seuls les ids AJOUTÉS sont contrôlés (un id resté d'un contact
  # supprimé ne bloque rien). À la création, la séance n'a pas encore de
  # recording : `Recording.compose!` pose le projet visé ici.
  attr_writer :activity_for_validation
  validate :facilitators_of_the_hub, if: :will_save_change_to_facilitator_ids?

  def facilitators_of_the_hub
    ajoutes = facilitator_ids - Array(attribute_in_database(:facilitator_ids)).map(&:to_i)
    return if ajoutes.empty?

    hub_id = recording&.bucket&.hub_id || (@activity_for_validation && Project.where(id: @activity_for_validation).pick(:hub_id))
    return if hub_id.nil?
    return if (ajoutes - Contact.where(hub_id: hub_id, id: ajoutes).pluck(:id)).empty?

    errors.add(:facilitator_ids, :other_hub, message: I18n.t("errors.schedule_entry.facilitators_other_hub", default: "ne sont pas des contacts de ce hub"))
  end
  private :facilitators_of_the_hub

  def facilitators
    hub = recording&.bucket&.hub || Current.hub
    hub ? hub.contacts.where(id: facilitator_ids).tries_par_nom_affiche : Contact.none
  end

  # Y a-t-il de la logistique renseignée (pour n'afficher le bloc que si utile) ?
  def logistics? = meeting_point.present? || day_program.present? || accommodation_info.present? || meals_info.present? || packing_list.any? || facilitator_ids.any?

  # First http(s) URL in the location/notes → drives the "Join" button on
  # My Events (ISC-57/168), mirroring Basecamp's meeting-link Join affordance.
  def meeting_url
    "#{location} #{notes&.to_plain_text}"[%r{https?://[^\s]+}]
  end

  # 2026-10-28 (Michael) — « Rejoindre » n'a de sens que pour une visio qui
  # peut encore avoir lieu : ni annulée (ISC-1040), ni marquée terminée. Toutes
  # les listes qui posent un bouton « Rejoindre » passent par ici.
  def joinable? = meeting_url.present? && !cancelled? && !meeting_ended?

  # 2026-10-28 (Michael) — « combien de personnes sont dans la visio ? » ne se
  # demande à Google QUE pendant le créneau : réunion démarrée, ou de 15 min
  # avant le début à 30 min après la fin prévue (2 h sans heure de fin). Hors
  # de là, la pastille n'existe pas — aucune lecture chez Google pour un
  # événement de la semaine prochaine. Seulement un lien Google Meet.
  PRESENCE_AVANT = 15.minutes
  PRESENCE_APRES = 30.minutes
  def meet_presence_window?(now = Time.current)
    return false if cancelled? || meeting_ended?
    return false if GoogleMeet.meeting_code(meeting_url).nil?
    return true if meeting_running?
    return false if starts_at.nil?

    fin = ends_at || (starts_at + 2.hours)
    now.between?(starts_at - PRESENCE_AVANT, fin + PRESENCE_APRES)
  end

  # ── G1 Phase 14 (ISC-1084, #1172) — LE MIROIR GOOGLE, DÉCLENCHÉ AU MODÈLE ────
  #
  # « L'écran, l'API et la console produisent la même poussée » : les
  # déclencheurs vivent donc ICI, pas dans un contrôleur. Un événement créé par
  # l'import, corrigé à la console ou déplacé par un jeton d'API pousse
  # exactement comme un clic dans le composer.
  #
  # Les champs qui comptent, nommément — le reste de la fiche (statut de
  # réunion, point courant, compte rendu, présences) ne change RIEN à ce que
  # voient les invités dans leur agenda, et repousser à chaque `touch` pendant
  # une réunion ferait une centaine d'appels Google pour rien.
  GOOGLE_MIRRORED_ATTRIBUTES = %w[starts_at ends_at all_day location].freeze

  after_save_commit :enqueue_google_calendar_sync_if_relevant
  # Le hub et l'identifiant se capturent AVANT la destruction : après, le
  # recording a disparu avec l'entrée et `recording.bucket.hub` ne rend plus
  # rien. Un job de suppression qui ne sait plus quel hub il regarde ne peut ni
  # consulter la bascule ni parler à Google.
  before_destroy :capture_google_sync_context
  # 2026-11-28 — une occurrence purgée de la corbeille (30 jours) libérait sa
  # date, et la passe de nuit la reposait : la date reste retenue par la règle.
  before_destroy :remember_date_in_series!
  after_destroy_commit :enqueue_google_calendar_removal

  # Le hub qui décide de la bascule — celui qui porte l'événement, jamais un
  # autre (isolation, ISC-1087).
  def google_sync_hub = recording&.bucket&.hub

  # L'état lisible, en un mot : `off` / `pending` / `synced` / `failed`. Une
  # seule définition, lue par la fiche, par l'API et par les tests.
  def google_sync_state = GoogleCalendarSync.state(self)

  def google_sync_url = GoogleCalendarSync.event_url(self)

  # ENFILER la poussée — et le premier filtre est la BASCULE. Éteinte, on
  # n'enfile même pas : un job qu'on jette aussitôt est du bruit dans la file et
  # dans les logs, et il rendrait « rien ne part » invérifiable. C'est aussi ce
  # que prouve le test « bascule éteinte : aucun appel, aucun job ».
  #
  # Jamais la RÈGLE d'une série : on pousse une occurrence par instance
  # (ISC-1084). Jamais une entrée non composée : sans recording, pas de hub.
  def enqueue_google_calendar_sync(action: "push")
    return if series? || recording.blank?
    return unless GoogleCalendarSync.enabled?(google_sync_hub)

    GoogleCalendarSyncJob.perform_later(action, id)
  end

  private def enqueue_google_calendar_sync_if_relevant
    return unless google_sync_relevant?

    # L'annulation a son propre geste côté Google (`status: "cancelled"`), qui
    # laisse l'événement barré dans l'agenda des invités et les prévient — au
    # lieu de le faire disparaître sans un mot.
    enqueue_google_calendar_sync(action: annulation_vient_de_tomber? ? "cancel" : "push")
  end

  private def annulation_vient_de_tomber?
    saved_change_to_cancelled_at? && cancelled_at.present?
  end

  private def google_sync_relevant?
    # La CRÉATION n'est PAS traitée ici, et c'est délibéré : à ce moment-là le
    # recording n'est pas encore en place, donc ni le hub ni sa bascule. C'est
    # `Recording#after_create_commit` qui pousse un événement neuf — une seule
    # porte, jamais deux jobs pour une seule création.
    return false if saved_change_to_id?
    return true if saved_change_to_cancelled_at?
    return true if saved_changes.keys.intersect?(GOOGLE_MIRRORED_ATTRIBUTES)
    # Les notes partent dans la description : elles vivent dans une association
    # ActionText, donc hors de `saved_changes` de l'entrée.
    return true if rich_text_notes&.saved_changes&.any?
    # Jamais poussé alors que la bascule est allumée : la première écriture qui
    # passe par ici rattrape le retard plutôt que d'attendre un geste manuel.
    google_event_id.blank?
  end

  private def capture_google_sync_context
    @google_sync_hub_id = google_sync_hub&.id
    @google_sync_enabled = GoogleCalendarSync.enabled?(google_sync_hub)
    true
  end

  # La SUPPRESSION : l'entrée n'existe plus, le job ne pourra pas la relire —
  # il porte donc l'identifiant Google et le hub en clair. Sans jumeau Google,
  # rien à faire.
  private def enqueue_google_calendar_removal
    identifiant = google_event_id
    return if identifiant.blank? || @google_sync_hub_id.blank? || !@google_sync_enabled

    GoogleCalendarSyncJob.perform_later("delete", nil,
                                        hub_id: @google_sync_hub_id, google_event_id: identifiant)
  end

  # ── Rappels (ISC-168) ─────────────────────────────────────────────────────────
  # Renvoie la liste des instants de rappel pour cet événement :
  #   all-day  → 9 h le jour J
  #   timed    → la veille (même heure) + 1 h avant + perso ~15 min avant
  def reminder_times
    return [] unless starts_at
    if all_day
      [ starts_at.beginning_of_day.change(hour: 9) ]
    else
      [ starts_at - 1.day, starts_at - 1.hour, starts_at - 15.minutes ]
    end
  end

  # ── ISC-1054 — les deux moitiés de `meeting_todolist!` ──────────────────────

  # Déjà là ? Par la colonne d'abord (la vérité de la machine), par le titre
  # exact sous CE todoset ensuite — une liste écrite à la main sous ce nom est
  # adoptée (on lui pose la colonne) plutôt que doublée.
  private def meeting_todolist_existante(todoset)
    par_colonne = Recording.active.where(recordable_type: "Todolist",
                                         recordable_id: Todolist.where(schedule_entry_id: id).select(:id)).first
    return par_colonne if par_colonne

    par_titre = todoset.children.active.where(recordable_type: "Todolist", title: [ meeting_todolist_title, meeting_todolist_title(separateur: " \u2014 ") ]).first
    par_titre&.tap { |l| l.recordable.update!(schedule_entry_id: id) }
  end

  private def composer_liste_de_reunion(todoset, creator)
    Recording.compose!(bucket: todoset.bucket, creator: creator, parent: todoset,
                       recordable: Todolist.new(schedule_entry_id: id),
                       title: meeting_todolist_title,
                       position: (todoset.children.where(recordable_type: "Todolist").maximum(:position) || -1) + 1)
  rescue ActiveRecord::RecordNotUnique
    # L'autre transaction a gagné la course : on relit sa liste.
    meeting_todolist_existante(todoset) || raise
  end
end
