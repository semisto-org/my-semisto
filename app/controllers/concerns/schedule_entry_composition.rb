# Composition partagée d'un ScheduleEntry (art. 1120). Concentre toute la logique
# riche de création/mise à jour d'un événement — dates, journée entière, Circle,
# lieu, notes (rich text), participants, récurrence + configuration personnalisée,
# logistique — pour qu'elle soit écrite UNE fois et réutilisée par :
#   - ScheduleEntriesController (composer d'un projet précis) ;
#   - CalendarController#create_event (composer du calendrier général, cross-projet
#     avec sélecteur de projet/hub cible).
#
# Les deux contrôleurs postent le même formulaire partagé `schedule_entries/_form`
# (scope `schedule_entry`). Le composer général tolère aussi l'ancien scope `event`
# (compat rétro des tests d'intégration ISC-54/58/59).
module ScheduleEntryComposition
  extend ActiveSupport::Concern

  private

  # Compose une entrée riche sous `schedule`, câble l'échine (abonnement, activité,
  # notifications) et matérialise les instances récurrentes hors cycle requête.
  # Retourne le Recording créé.
  def create_schedule_entry!(schedule)
    schedule = calendrier_unique_pour(schedule)
    combine_date_time!(entry_source, :starts_at, :ends_at) # #252 — composant date+heure du DS
    p = entry_params
    recurrence = sanitize_recurrence(p[:recurrence])
    starts_at = resolve_start(p)

    recording = Recording.compose!(
      bucket: schedule.bucket, creator: Current.user, parent: schedule,
      recordable: ScheduleEntry.new(
        starts_at: starts_at,
        ends_at: resolve_end(p, starts_at),
        all_day: boolean(p[:all_day]),
        location: p[:location],
        recurrence: recurrence,
        recurrence_role: recurrence == "none" ? "standalone" : "series",
        recurrence_until: p[:recurrence_until].presence,
        recurrence_config: recurrence_config(p),
        # ISC-1253/1254 (#1255) — le MODE RÉUNION, coché par défaut sur un
        # événement neuf. La case n'est pas toujours là (composer du calendrier
        # général, API, import) : sans elle on retombe sur le défaut de la
        # colonne, `true`, et l'événement reste une réunion.
        meeting_mode: p.key?(:meeting_mode) ? boolean(p[:meeting_mode]) : true
      ),
      title: p[:title]
    )
    entry = recording.recordable
    entry.update!(notes: p[:notes]) if p[:notes].present?
    # ISC-445 — un compte-rendu posé dès la création reste rare (on écrit après la
    # réunion), mais l'import et l'API en dépendent : sans ce passage, déverser une
    # retranscription à la création la perdait en silence.
    entry.update!(minutes: p[:minutes]) if p[:minutes].present?
    # Phase 12 T1 — le type de réunion se pose APRÈS le recording : la garde du
    # modèle (type du hub porteur uniquement) a besoin de connaître le hub.
    apply_meeting_type(entry, p)
    apply_pole(entry, p)
    apply_logistics(entry, p)
    apply_public_registrations(entry, p)
    assign_participants(entry, participant_ids(p))
    # #746 — les organisateurs se posent APRÈS le recording : leur désignation
    # notifie et abonne, deux gestes qui ont besoin de lui.
    assign_organizers(recording, ids_from(p, :organizer_ids), add_as_participants: !organizers_already_in_participants?)
    # Matérialise les instances récurrentes hors du cycle requête (la grille du mois
    # les complète paresseusement au rendu en attendant). Garde la série nouvellement
    # créée comme l'entrée la plus récente et la réponse rapide.
    #
    # … SAUF le premier mois, posé ICI (2026-10-26). La création redirige vers
    # le mois de l'événement, et le calendrier du hub — qui ne rend que les
    # occurrences, jamais la règle — le lisait AVANT que le job ait tourné : la
    # grille ne montrait que la première date (ou rien), « À venir », lu une
    # fraction de seconde plus tard, montrait tout. Cinq occurrences au plus,
    # la réponse reste rapide ; le job fait le reste de l'horizon.
    if entry.series?
      RecurrenceExpander.expand!(entry, until_date: entry.starts_at.to_date.end_of_month.end_of_week(:monday))
      ScheduleExpansionJob.perform_later(entry.id)
    end

    recording.subscribe!(Current.user)
    recording.record_event!(actor: Current.user, action: "created")
    notify_participants(recording, kind: "created")
    recording
  end

  # Édition honorant la portée récurrente (ISC-171) : « cet événement »
  # seulement, « celui-ci et les suivants », ou « toute la série ». Pour un
  # événement non récurrent, la portée est sans objet. Écrit ici (et plus dans
  # `ScheduleEntriesController#update`) pour que l'écran et l'API
  # (`Api::V1::ScheduleEntriesController`) fassent le MÊME geste.
  #
  # `entry` est passé à part, et non relu sur `recording` : la portée
  # « following » date sa coupe sur l'occurrence ÉDITÉE, telle qu'elle était
  # avant l'écriture sur la série.
  #
  # `cible` (un Project, résolu AVANT par `requested_target_project`) : changer
  # de projet (Michael, 2026-09-30). Une série déménage entière — la règle et
  # toutes ses occurrences : une série ne vit que dans un projet, et « et les
  # suivants » ne la coupe pas en deux (il ne le fait pas non plus pour les
  # horaires). Seule « cet événement » d'une série déménage seule, déjà détachée
  # par `detach_instance`.
  def update_schedule_entry!(recording, entry, scope:, cible: nil)
    p = entry_params
    target_series = series_for(entry)
    # 2026-11-02 — la RÈGLE d'une série n'est pas un événement à elle seule :
    # « cet événement » sur elle ne changeait qu'un planificateur invisible
    # (Michael y avait ajouté un invité et un lien Meet, qu'aucune occurrence
    # n'a reçus). Modifier la règle, c'est modifier la série.
    scope = "all" if entry.series? && scope == "this"

    case scope
    when "all", "following"
      apply_attributes(target_series.recordable, p, retitle: target_series)
      # La règle a pu charger SON recording avant que `target_series` (un autre
      # objet, même ligne) prenne le nouveau titre : l'expandeur le lit pour
      # titrer les occurrences qu'il repose, qui gardaient l'ancien (2026-12-03).
      target_series.recordable.association(:recording).reset
      requeue_instances(target_series.recordable, from: scope == "following" ? entry.starts_at : nil)
    else # "this" (or standalone)
      detach_instance(entry) if entry.instance?
      apply_attributes(entry, p, retitle: recording)
    end

    if cible
      a_deplacer = %w[all following].include?(scope) ? target_series : recording
      a_deplacer.move_to_project!(cible, actor: Current.user)
      recording.reload
    end

    recording.record_event!(actor: Current.user, action: "updated")
    notify_participants(recording, kind: "updated")
    recording
  end

  # Suppression honorant la portée récurrente (ISC-171). Supprimer la série
  # arrête les occurrences futures ; les occurrences passées sont gardées.
  # Partagée par l'écran et l'API, comme `update_schedule_entry!`.
  def destroy_schedule_entry!(recording, entry, scope:)
    series = series_for(entry)

    case scope
    when "all"
      series.recordable.series_instances.includes(:recording).filter_map(&:recording).each(&:trash!)
      series.trash!
    when "following"
      cutoff = entry.starts_at
      series.recordable.update!(recurrence_until: (cutoff.to_date - 1.day))
      future_instances(series.recordable, from: cutoff).each { |r| r.trash! }
      recording.trash! if entry.instance?
    else # "this"
      recording.trash!
    end
  end

  # `target_project_id` absent, ou égal au projet actuel : rien ne bouge. Un id
  # hors des cibles permises est un refus (404), jamais un repli silencieux.
  # Calendrier unique (2026-12-15) : un projet ordinaire n'a plus de calendrier,
  # le viser revient à viser l'Agenda du hub ; seules les sessions Academy
  # gardent leurs séances.
  def requested_target_project(recording)
    id = params[:target_project_id].presence
    return nil if id.nil? || id.to_i == recording.bucket_id

    cible = projet_du_calendrier_unique(
      Project.accessible_to(Current.user, current_hub)
             .active.where(is_template: false)
             .find(id)
    )
    cible.id == recording.bucket_id ? nil : cible
  end

  # Calendrier unique (Michael, 2026-12-15) : « Désormais, tous les événements
  # sont dans un calendrier unique. » Un événement naît et vit dans l'Agenda du
  # hub (le QG), quel que soit le projet d'où on le compose. Seule exception,
  # décidée le même soir : les séances d'une session Academy restent dans leur
  # session (ses dates, sa frise et ses inscriptions en dépendent).
  def projet_du_calendrier_unique(projet)
    return projet unless projet.is_a?(Project)
    return projet if projet.hq? || projet.academy?

    projet.hub.ensure_hq!(Current.user)
  end

  def calendrier_unique_pour(schedule)
    projet = projet_du_calendrier_unique(schedule.bucket)
    projet == schedule.bucket ? schedule : projet.schedule_root!(creator: Current.user)
  end

  # Le hash de params source de l'événement — scope `schedule_entry` (composer riche)
  # ou `event` (ancien composer du calendrier général, conservé pour compat rétro).
  def entry_source = params[:schedule_entry] || params[:event]

  def entry_params
    (entry_source || ActionController::Parameters.new).permit(
      :title, :starts_at, :ends_at, :all_day, :location, :notes,
      :minutes, # ISC-445 — compte-rendu de l'événement (rempli APRÈS)
      :pole_id, # calendrier unique (2026-12-15) : le pôle de l'événement, vide = Transversal
      :meeting_type_id, # Phase 12 T1 — type de réunion (D1), choisi parmi ceux du hub
      :meeting_mode, # ISC-1254 (#1255) — « Activer le mode réunion pour cet événement »
      # Inscriptions publiques (EventRegistrationForm#enabled) : case du composer v2.
      :public_registrations,
      :recurrence, :recurrence_until, :interval, :monthday,
      :meeting_point, :day_program, :accommodation_info, :meals_info, :packing_list, # logistique (inc. 4)
      # ISC-1038 (#1161) — `cancelled_at`, `cancelled_by_id` et
      # `cancellation_reason` sont VOLONTAIREMENT absents de cette liste : on ne
      # pose pas l'état d'annulation par l'édition. Une seule porte, `cancel!` /
      # `reinstate!`, pour que le refus, la trace et les notifications soient
      # les mêmes par l'écran, par l'API et par la console.
      participant_ids: [], organizer_ids: [], weekdays: [], facilitator_ids: []
    )
  end

  def boolean(value) = ActiveModel::Type::Boolean.new.cast(value) || false

  def sanitize_recurrence(value)
    val = value.presence || "none"
    ScheduleEntry::RECURRENCES.include?(val) ? val : "none"
  end

  def recurring_scope
    scope = params[:recurring_scope].to_s
    %w[this following all].include?(scope) ? scope : "this"
  end

  def default_start = Time.current.change(min: 0) + 1.hour

  # Heure de départ du composer quand on clique une case du calendrier : ce jour
  # à 9 h (parité Basecamp art. 1120). Robuste à une date absente/mal formée.
  def start_for(date)
    return default_start if date.blank?
    Date.iso8601(date.to_s).in_time_zone.change(hour: 9)
  rescue ArgumentError, TypeError, Date::Error
    default_start
  end

  # Prefer the structured field; fall back to natural-language parsing (ISC-166).
  # ISC-166 — RETIRÉ le 2026-07-31 (décision Michael : « le champ en langage naturel
  # peut être supprimé, ce n'est pas nécessaire »). Le formulaire préremplit toujours
  # une date ; la saisie structurée suffit, et Basecamp n'a pas ce champ. Le parseur
  # `NaturalDateParser` a été retiré avec lui : plus personne ne l'appelait, et un
  # service mort finit toujours par être rebranché par erreur.
  def resolve_start(p)
    parse_time(p[:starts_at]) || default_start
  end

  def resolve_end(p, starts_at)
    parse_time(p[:ends_at])
  end

  # Cast a structured datetime-field String into a zone-aware Time (nil when
  # blank/unparseable).
  def parse_time(value)
    return value if value.respond_to?(:strftime)
    return nil if value.blank?
    Time.zone.parse(value.to_s)
  rescue ArgumentError, TypeError
    nil
  end

  def recurrence_config(p)
    cfg = {}
    cfg["interval"] = p[:interval].to_i if p[:interval].present?
    cfg["weekdays"] = Array(p[:weekdays]).reject(&:blank?) if p[:weekdays].present?
    cfg["monthday"] = p[:monthday].to_i if p[:monthday].present?
    cfg
  end

  def participant_ids(p) = ids_from(p, :participant_ids)

  def ids_from(p, key) = Array(p[key]).reject(&:blank?).map(&:to_i)

  # #876 — passe par le MODÈLE, qui porte la garde (humains du hub porteur).
  # Le contrôleur ne décide plus qui est recevable : il transmet la demande.
  # Les nouveaux participants sont abonnés au fil : un commentaire prévient
  # toujours le cercle de la réunion (participants ∪ organisateurs).
  def assign_participants(entry, ids)
    return if ids.empty?

    nouveaux = entry.designate_participants!(ids)
    recording = entry.recording
    nouveaux.each { |u| recording.subscribe!(u) } if recording
  end

  # #746 — poser les organisateurs, et n'agir QUE sur la différence.
  #
  # Trois effets, tous portés par la spine existante (aucun canal neuf) :
  #   · les NOUVEAUX désignés sont notifiés (pipeline calme ISC-44) ;
  #   · les NOUVEAUX sont abonnés au fil de l'événement ;
  #   · ceux qu'on RETIRE ne sont pas désabonnés — ils se désabonneront
  #     eux-mêmes s'ils le veulent (décision de cadrage : on ne défait pas
  #     silencieusement un abonnement que quelqu'un peut avoir voulu garder).
  #
  # Le diff est ce qui rend l'enregistrement d'un événement NEUTRE : sauver la
  # fiche sans toucher aux organisateurs ne re-notifie personne. Sans lui, chaque
  # correction de l'heure repartirait en notification à tout le monde — le
  # précédent est le resync des mentions d'un commentaire (#739).
  #
  # Quand le composer web le signale (`organizers_in_participants`), c'est lui
  # qui a ajouté les nouveaux organisateurs aux participants, à l'écran, et
  # l'auteur a pu les retirer : le modèle ne les y remet pas. L'API, elle, ne
  # pose pas ce drapeau et garde l'ajout d'office.
  def organizers_already_in_participants? = params[:organizers_in_participants] == "1"

  def assign_organizers(recording, ids, add_as_participants: true)
    nouveaux = recording.recordable.designate_organizers!(ids, add_as_participants: add_as_participants)
    return if nouveaux.empty?

    nouveaux.each { |u| recording.subscribe!(u) }
    destinataires = nouveaux - [ Current.user ]
    recording.notify!(kind: "assignment", actor: Current.user, recipients: destinataires) if destinataires.any?
  end

  def apply_attributes(entry, p, retitle:)
    starts_at = resolve_start(p)
    entry.update!(
      starts_at: starts_at,
      ends_at: resolve_end(p, starts_at),
      all_day: boolean(p[:all_day])
    )
    # Location is optional in the payload: without the key, an existing place
    # (API, Google Calendar, inline edit on the meeting page) is left alone.
    entry.update!(location: p[:location]) if p.key?(:location)
    entry.update!(notes: p[:notes]) if p.key?(:notes)
    # ISC-445 — le compte-rendu se remplit après coup ; c'est le seul champ que
    # l'on écrit typiquement sur une SEULE occurrence d'une série (chaque séance a
    # son propre compte-rendu), mais la portée reste celle choisie par l'auteur —
    # on ne réinvente pas de règle ici.
    entry.update!(minutes: p[:minutes]) if p.key?(:minutes)
    apply_meeting_mode(entry, p) # ISC-1254 (#1255) — la case du composer
    apply_meeting_type(entry, p) # Phase 12 T1 — type de réunion (D1)
    apply_pole(entry, p) # calendrier unique (2026-12-15)
    apply_logistics(entry, p)
    apply_public_registrations(entry, p)
    retitle.update!(title: p[:title]) if p[:title].present?
    assign_participants(entry, participant_ids(p)) if p.key?(:participant_ids)
    # #746 — la portée est celle de l'entrée éditée : `apply_attributes` est
    # appelé sur la SÉRIE ou sur l'occurrence selon le choix de l'auteur, et les
    # organisateurs suivent la même règle que le reste de la fiche.
    if p.key?(:organizer_ids)
      assign_organizers(retitle, ids_from(p, :organizer_ids), add_as_participants: !organizers_already_in_participants?)
    end
  end

  # ISC-1254 (#1255) — LA CASE « Activer le mode réunion pour cet événement ».
  #
  # Décocher à l'édition doit produire EXACTEMENT l'effet de la bascule du menu
  # ··· : mêmes gardes, même absence de destruction. On passe donc par la même
  # porte de modèle (`set_meeting_mode!`), et surtout PAS par un `update!` qui
  # contournerait le refus « la réunion est en cours ».
  #
  # On n'appelle que si la valeur CHANGE : enregistrer une fiche sans toucher à
  # la case ne doit réveiller aucune garde — un composer qui n'offre pas la case
  # (calendrier général, `apply_attributes` d'une série) ne bascule rien non
  # plus, la clé est simplement absente.
  def apply_meeting_mode(entry, p)
    return unless p.key?(:meeting_mode)

    voulu = boolean(p[:meeting_mode])
    return if voulu == entry.meeting_mode?

    entry.set_meeting_mode!(voulu, Current.user)
  end

  # Case « Inscriptions externes / publiques » du composer : même porte que
  # « Ouvrir les inscriptions publiques » / la bascule enabled sur
  # EventRegistrationForm. Absente du payload → rien ne change (composers
  # sans la case, API partielle). Cochée : crée le formulaire au besoin et
  # l'ouvre ; décochée : le ferme s'il existe, sans le détruire.
  def apply_public_registrations(entry, p)
    return unless p.key?(:public_registrations)

    voulu = boolean(p[:public_registrations])
    form = entry.registration_form
    if voulu
      return if form.nil? && entry.cancelled?

      form ||= entry.create_registration_form!(enabled: true)
      form.update!(enabled: true) unless form.enabled?
    elsif form&.enabled?
      form.update!(enabled: false)
    end
  end

  # Phase 12 T1 — le type de réunion (D1 : optionnel). Le geste passe par le
  # MODÈLE, qui porte la garde (types du hub porteur uniquement). Plus de
  # création inline depuis le 2026-11-27 : les types se gèrent dans les Réglages
  # du hub. On ne touche rien si le formulaire n'a pas parlé du type — un
  # composer qui ne l'offre pas (calendrier général) ne l'efface pas.
  def apply_meeting_type(entry, p)
    return unless p.key?(:meeting_type_id)
    # ISC-1257 (#1255) — hors mode réunion, le type n'est « ni affiché, ni
    # assignable ». Le composer ne rend plus la rangée, mais la case et le select
    # voyagent ensemble dans le même POST : décocher la case en créant laisserait
    # un `meeting_type_id` vide derrière elle, et `assign_meeting_type!`
    # refuserait net (`NotAMeeting`). Rien à poser ici — on passe.
    return unless entry.meeting_mode?

    entry.assign_meeting_type!(id: p[:meeting_type_id])
  end

  # Calendrier unique (Michael, 2026-12-15) — le pôle de l'événement, qui donne
  # sa couleur et son filtre dans l'agenda. Absent du payload : rien ne bouge.
  # Vide : Transversal. Un pôle d'un autre hub ou éteint n'est jamais posé (refus
  # nommé `pole_not_found`, jamais un repli silencieux). Sur la règle d'une
  # série, ses occurrences le suivent, passées comprises : c'est une étiquette,
  # pas un horaire.
  def apply_pole(entry, p)
    return unless p.key?(:pole_id)

    pole_id = p[:pole_id].presence && entry.recording.bucket.hub.poles.where(enabled: true).find_by(id: p[:pole_id])&.id
    raise ActiveRecord::RecordNotFound, "pole_not_found" if p[:pole_id].present? && pole_id.nil?
    return if entry.pole_id == pole_id

    entry.update!(pole_id: pole_id)
    entry.series_instances.update_all(pole_id: pole_id) if entry.series?
  end

  # Logistique de l'événement (inc. 4) : RDV, hébergement, repas, à-emporter, animateurs.
  def apply_logistics(entry, p)
    attrs = {}
    attrs[:meeting_point] = p[:meeting_point] if p.key?(:meeting_point)
    attrs[:day_program] = logistique_riche(entry, :day_program, p[:day_program]) if p.key?(:day_program)
    attrs[:accommodation_info] = logistique_riche(entry, :accommodation_info, p[:accommodation_info]) if p.key?(:accommodation_info)
    attrs[:meals_info] = logistique_riche(entry, :meals_info, p[:meals_info]) if p.key?(:meals_info)
    attrs[:packing_list] = p[:packing_list] if p.key?(:packing_list)
    attrs[:facilitator_ids] = p[:facilitator_ids] if p.key?(:facilitator_ids)
    entry.update!(attrs) if attrs.any?
  end

  # Le texte riche d'hébergement ou de repas tel qu'il s'écrit. Par défaut, tel quel (le
  # composer v1 et son éditeur). Une porte d'API qui passe par l'éditeur de l'écran
  # le redéfinit (`CorpsRicheAvecPieces.resoudre`).
  def logistique_riche(_entry, _champ, html) = html

  # The series-parent recording for an entry, or the entry itself if standalone.
  def series_for(entry)
    return Recording.find_by(recordable: entry.series_parent) if entry.instance? && entry.series_parent
    entry.recording
  end

  # Detach a single instance from its series so editing it doesn't get
  # overwritten by future series-wide expansions ("this event only").
  # ISC-1038 (#1161) — le geste vit au MODÈLE depuis que l'annulation en a
  # besoin elle aussi : une occurrence annulée se détache pour la même raison
  # exactement (survivre à `requeue_instances`). Une seule définition.
  def detach_instance(entry)
    entry.detach_from_series!
  end

  # After a series-wide change, drop and regenerate the (future) instances.
  def requeue_instances(series, from: nil)
    cutoff = from || Time.current
    # Jetées ET détachées : `RecurrenceExpander` saute toute date qui a déjà une
    # occurrence, corbeille comprise (c'est ce qui garde supprimée une occurrence
    # qu'on a supprimée seule). Restées attachées, ces occurrences jetées
    # bloquaient leur date, et modifier toute la série la vidait de son avenir
    # (2026-11-02).
    future_instances(series, from: cutoff).each do |r|
      r.trash!
      r.recordable.detach_from_series!(remember: false)
    end
    RecurrenceExpander.expand!(series)
  end

  def future_instances(series, from:)
    series.series_instances.includes(:recording)
          .select { |i| i.starts_at && i.starts_at >= from && i.recording }
          .map(&:recording)
  end

  def notify_participants(recording, kind:)
    recipients = recording.recordable.participants.to_a - [ Current.user ]
    return if recipients.empty?
    recording.notify!(kind: kind, actor: Current.user, recipients: recipients)
  end
end
