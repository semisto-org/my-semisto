module ScheduleEntriesHelper
  # 2026-10-28 — l'identifiant du turbo-frame « N en ligne » d'une réunion,
  # un par emplacement (`slot`) : bandeau, ligne Lieu, liste d'agenda…
  def meet_presence_frame_id(entry, slot = "main") = dom_id(entry, "meet_presence_#{slot}")

  # Libellé « quand » lisible d'un événement (art. 1120), pour la modale de détails.
  # Gère la journée entière, le multi-jours et le créneau horaire. FR d'après le
  # design ; l'heure via strftime (indépendante des formats i18n nommés).
  def schedule_entry_when(entry)
    return "" unless entry.starts_at
    starts = entry.starts_at
    ends   = entry.ends_at

    if entry.all_day
      if entry.multi_day?
        # Same month+year: « du jeudi 17 au samedi 19 décembre 2026 (3 jours) »
        # — no repeated month/year, and no « Toute la journée » (the day count
        # already says it spans days).
        t("ui.cal_date_range", from: range_from_label(starts, ends), to: long_date(ends)) + span_length(entry)
      else
        "#{long_date(starts)} · #{t('ui.cal_all_day')}"
      end
    elsif ends.blank?
      "#{long_date(starts)} · #{starts.strftime('%H:%M')}"
    elsif entry.multi_day?
      t("ui.cal_date_range",
        from: "#{range_from_label(starts, ends)} #{starts.strftime('%H:%M')}",
        to:   "#{long_date(ends)} #{ends.strftime('%H:%M')}") + span_length(entry)
    else
      "#{long_date(starts)} · #{starts.strftime('%H:%M')} – #{ends.strftime('%H:%M')}"
    end
  end

  # Start of a « du … au … » range: weekday + day only when month and year match
  # the end; full long date otherwise.
  def range_from_label(starts, ends)
    if same_month_year?(starts, ends)
      "#{l(starts.to_date, format: '%A')} #{jour_du_mois(starts.to_date)}"
    else
      long_date(starts)
    end
  end

  def same_month_year?(starts, ends)
    starts.to_date.year == ends.to_date.year && starts.to_date.month == ends.to_date.month
  end

  # « (7 jours) » — Basecamp le donne entre parenthèses après la plage. Lire deux
  # dates et compter de tête, c'est le travail que la fiche est censée éviter.
  def span_length(entry)
    return "" unless entry.multi_day? && entry.starts_at && entry.ends_at
    days = (entry.ends_at.to_date - entry.starts_at.to_date).to_i + 1
    " (#{t('ui.cal_duration_days', count: days)})"
  end

  # Date longue localisée : « mardi 15 juillet 2026 ». In French, weekdays and
  # months stay lowercase — including inside « du … au … » ranges.
  def long_date(time)
    date = time.to_date
    "#{l(date, format: '%A')} #{jour_du_mois(date)} #{l(date, format: '%B %Y')}"
  end

  # « le 1er septembre », jamais « le 1 septembre » — en français, SEUL le
  # premier jour du mois s'écrit en ordinal, les autres restent cardinaux. Rien
  # dans `strftime` ne sait le dire : `%-d` rend « 1 » et `l()` le recopie tel
  # quel. Le défaut se voyait dans l'horodatage du compte rendu de Nova (relevé
  # en vérification prod, 2026-09-01) ; il se voyait partout où la même forme
  # était rendue, d'où un seul helper que les quatre libellés de date de la
  # réunion appellent.
  def jour_du_mois(date) = date.day == 1 ? "1er" : date.day.to_s

  # ── Réunions (Phase 12 T1) ──────────────────────────────────────────────────

  # « 42 min » puis « 1 h 05 » — la forme compacte du bandeau (mockup Pendant).
  # Retouche Michael (2026-09-21, 16 h 30) : « En réunion depuis … » vire au
  # rouge quand la réunion dépasse sa durée prévue (fin − début), à l'orange
  # cinq minutes avant — la même convention que la pilule du point en cours.
  # État initial rendu ici ; meeting-clock le garde vrai au tick.
  def meeting_running_tone(entry)
    planned = entry.event_duration_minutes
    return "" if planned.blank? || entry.meeting_started_at.blank?

    elapsed = ((Time.current - entry.meeting_started_at) / 60).floor
    return "agenda-depassement" if elapsed > planned
    return "agenda-alerte" if elapsed >= [ planned - 5, 0 ].max
    ""
  end

  def meeting_elapsed_label(entry)
    minutes = ((Time.current - entry.meeting_started_at) / 60).floor
    return "#{minutes} min" if minutes < 60

    format("%d h %02d", minutes / 60, minutes % 60)
  end

  # « Réunion terminée — de 9 h 32 à 16 h 05 » ; les dates n'apparaissent que si
  # la réunion a chevauché deux jours — sinon elles ne diraient que l'évidence.
  def meeting_ended_times(entry)
    from, to = entry.meeting_started_at, entry.meeting_ended_at
    if from.to_date == to.to_date
      t("ui.meeting_ended_times", from: from.strftime("%H:%M"), to: to.strftime("%H:%M"))
    else
      t("ui.meeting_ended_times",
        from: "#{jour_du_mois(from.to_date)} #{l(from.to_date, format: '%b')} #{from.strftime('%H:%M')}",
        to: "#{jour_du_mois(to.to_date)} #{l(to.to_date, format: '%b')} #{to.strftime('%H:%M')}")
    end
  end

  # T8 (ISC-815) — « le 4 septembre à 17 h 32 · gabarit "Compte rendu Semisto" »
  # (mockup Après). Le gabarit n'apparaît que s'il y en avait un : sans gabarit
  # écrit, le CR suit le plan par défaut, et l'annoncer serait un mensonge.
  def minutes_stamp(entry)
    day = entry.nova_minutes_at.to_date
    at_time = t("meeting_minutes.stamp",
              date: "#{jour_du_mois(day)} #{l(day, format: '%B')}",
              heure: entry.nova_minutes_at.strftime("%H h %M"))
    return at_time if entry.nova_minutes_template.blank?

    "#{at_time} · #{t('meeting_minutes.stamp_gabarit', gabarit: entry.nova_minutes_template)}"
  end

  # « Retouché par Maëlle le 26 octobre à 14 h 05 » — la dernière main humaine
  # sur le compte rendu (Michael, 2026-10-26). Sans auteur connu (compte
  # supprimé), la date seule.
  def minutes_edit_stamp(entry, key)
    at_time = entry.minutes_edited_at
    day = at_time.to_date
    t("meeting_minutes.#{key}",
      qui: entry.minutes_edited_by&.display_name || t("meeting_minutes.quelquun"),
      date: "#{jour_du_mois(day)} #{l(day, format: '%B')}",
      heure: at_time.strftime("%H h %M"))
  end

  # « ← Semisto Day — été · 5 juin » / « Semisto Day — hiver · 4 décembre → » —
  # les éditions voisines du même type (mockup Après, ISC-810).
  def meeting_neighbor_label(entry, direction)
    key = direction == :previous ? "ui.meeting_prev_link" : "ui.meeting_next_link"
    day = entry.starts_at.to_date
    t(key, title: entry.recording.title, date: "#{jour_du_mois(day)} #{l(day, format: '%B')}")
  end

  # ── Réunions (Phase 12 T3) ──────────────────────────────────────────────────

  # « Point 3 sur 5 — Parcelle sud » : la place du point courant PARMI LES
  # POINTS (les pauses ne comptent pas — mockup Pendant) ; une pause courante
  # se dit par son titre. Nil sans point courant : la cible du bandeau se vide.
  # Scope FRAIS, jamais le cache d'association : ce libellé se rend aussi en
  # pleine diffusion (même règle que la section ODJ).
  def meeting_pulse_label(entry)
    item = entry.current_agenda_item
    return nil unless entry.meeting_running? && item
    return item.display_title if item.pause?

    points = AgendaItem.ordered.where(schedule_entry_id: entry.id, kind: "point").pluck(:id)
    t("ui.meeting_point_position", n: (points.index(item.id) || 0) + 1, total: points.size, title: item.title)
  end

  # ── T10 (ISC-826) — le RAPPEL J-5 ENRICHI ───────────────────────────────────

  # Le brief d'une ligne de notification, ou nil. Nil pour tout ce qui n'est pas
  # le rappel J-5 d'une réunion TYPÉE encore à venir : les autres notifications
  # n'ont rien à préparer. Le lecteur est le DESTINATAIRE (et non
  # `Current.user`) — cette ligne se rend aussi par diffusion, hors requête, et
  # l'édition précédente est bornée à ce que le destinataire peut voir.
  def notification_meeting_brief(notification)
    return nil unless notification.kind == "reminder"

    entry = notification.recording&.recordable
    return nil unless entry.is_a?(ScheduleEntry)

    MeetingReminderBrief.for(entry: entry, viewer: notification.recipient)
  end

  # La phrase du brief : « 3 actions encore ouvertes de la dernière fois · 5
  # points à l'ordre du jour ». Les deux comptes sont pluralisés séparément puis
  # cousus par la clé que l'état choisit — une seule phrase par état, aucune
  # concaténation conditionnelle dans la vue.
  def meeting_brief_sentence(brief)
    t("meeting_brief.#{brief.message_key}",
      restes: t("meeting_brief.ouvertes", count: brief.outstanding_count),
      odj: t("meeting_brief.points", count: brief.agenda_count))
  end

  # ── #1112 (ISC-1032) — CE QUI RESTE À FAIRE, sous la ligne ─────────────────

  # Le complément d'une notification de transcription, ou nil. « La
  # transcription a échoué » sans dire de QUOI ne vaut pas mieux que la pastille
  # qu'on venait de fuir : la ligne porte donc la cause traduite (#1075,
  # `failure_key`) quand ça a raté, et le geste suivant (« 3 voix à attribuer »)
  # quand c'est prêt et qu'il en reste.
  #
  # DÉRIVÉ à l'affichage, jamais copié dans la notification — même règle que le
  # brief J-5 au-dessus. Une phrase figée le jour de l'envoi mentirait dès la
  # relance : c'est pourquoi chaque branche vérifie que le transcript est ENCORE
  # dans l'état dont la notification parlait. Une transcription relancée et
  # réussie ne garde pas, sous une vieille ligne, la cause d'un échec réparé.
  TRANSCRIPT_NOTIFICATION_KINDS = %w[transcript_ready transcript_failed transcript_unavailable].freeze

  def notification_transcript_hint(notification)
    return nil unless TRANSCRIPT_NOTIFICATION_KINDS.include?(notification.kind)

    entry = notification.recording&.recordable
    return nil unless entry.is_a?(ScheduleEntry)

    transcript = entry.meeting_transcript
    return nil unless transcript

    case notification.kind
    when "transcript_failed"      then t(transcript.failure_key) if transcript.failed?
    when "transcript_unavailable" then t("meeting_transcript.unavailable_hint") if transcript.unavailable?
    when "transcript_ready"       then voix_restantes_phrase(transcript)
    end
  end

  # « 3 voix à attribuer » — le geste qui reste quand la transcription est
  # prête. Rien quand tout est déjà attribué (la pré-attribution par empreintes,
  # ISC-825, y arrive parfois seule) : une ligne qui réclamerait zéro voix ferait
  # perdre le clic qu'elle appelle.
  def voix_restantes_phrase(transcript)
    return nil unless transcript.ready?

    remaining = transcript.voices_total - transcript.voices_attributed
    return nil unless remaining.positive?

    t("meeting_transcript.notif_voix_restantes", count: remaining)
  end

  # ISC-829/D15 — les bornes des séparateurs du fil, dérivées des horodatages
  # de la réunion. Le fil spine (`shared/_comment_thread`) les consomme en
  # rendu pur : aucune donnée nouvelle sur les commentaires.
  def meeting_thread_separators(entry)
    seps = []
    seps << { label: t("ui.meeting_thread_pendant"), at: entry.meeting_started_at } if entry.meeting_started_at
    seps << { label: t("ui.meeting_thread_apres"), at: entry.meeting_ended_at } if entry.meeting_ended_at
    seps
  end

  # ── Réunions (Phase 12 T7) — le transcript ──────────────────────────────────

  # « 5 h 12 », « 3 h 08 », « 42 min » — la durée d'un enregistrement ou d'un
  # traitement, sous la forme compacte des pastilles du mockup Après.
  def transcript_duration(seconds)
    return nil if seconds.blank?

    minutes = (seconds.to_i / 60.0).round
    return "#{minutes} min" if minutes < 60

    format("%d h %02d", minutes / 60, minutes % 60)
  end

  # #1109 (ISC-1017) — l'horodatage d'une réplique, tel qu'on le lit sur un
  # lecteur : « 12:34 », « 1:12:34 » au-delà de l'heure. Sert à se repérer dans
  # le transcript ET à savoir où le bouton d'écoute va emmener.
  def transcript_timecode(seconds)
    return nil if seconds.blank?

    total = seconds.to_i
    hours = total / 3600
    remainder = total % 3600
    return format("%d:%02d:%02d", hours, remainder / 60, remainder % 60) if hours.positive?

    format("%d:%02d", remainder / 60, remainder % 60)
  end

  # L'ÉTAT du pipeline, en une mention — « transcrit sur le serveur · 3 h 08 »
  # quand le serveur a fait le travail et qu'on sait combien il a coûté, la
  # mention nue sinon. Aucun état n'est deviné : chacun a sa clé.
  def transcript_status_label(transcript)
    return t("meeting_transcript.statut.ready_uploaded") if transcript.ready? && !transcript.from_server?

    # #1111 (ISC-1030) — pendant des heures, l'écran dit OÙ en est le travail :
    # « transcription en cours… · tranche 5 sur 22 ». Ne dépend que du
    # transcript, donc diffusable dans `_stream` à chaque tranche acquise.
    if (progress = transcript.slice_progress)
      return t("meeting_transcript.statut.processing_tranche",
               tranche: progress[:current], total: progress[:total])
    end

    if transcript.ready?
      duration = transcript_duration(transcript.processing_seconds)
      return duration ? t("meeting_transcript.statut.ready_server_duree", duree: duration)
                   : t("meeting_transcript.statut.ready_server")
    end

    t("meeting_transcript.statut.#{transcript.status}")
  end

  # #1110 (ISC-1020/1021) — LES OPTIONS DU SÉLECTEUR D'UNE VOIX.
  #
  # Trois groupes, et l'ordre est la règle : les PRÉSENTS RÉELS en tête (ce sont
  # les plus probables, et cette information a de la valeur), puis les invités et
  # les organisateurs, puis les personnes extérieures déjà connues. La présence
  # DISTINGUE, elle ne RETIRE plus — c'est exactement le défaut mesuré le
  # 2026-09-04, où Eric, invité et présent dans la pièce, avait disparu du
  # sélecteur parce qu'un seul portable était ouvert sur la table.
  #
  # La valeur envoyée est une DÉSIGNATION (« user:12 », « contact:7 »), lue une
  # fois par `MeetingTranscriptSpeaker.designation_de` ; la forme du champ
  # (`voices[<id>]`) ne change pas, donc l'API et un envoi groupé continuent de
  # passer par la même porte.
  def transcript_voice_options(voice, candidates:, contacts: [], attended: [])
    seen = Array(attended).map(&:to_i)
    present, guests = Array(candidates).partition { |u| seen.include?(u.id) }

    groups = [
      [ t("meeting_transcript.groupe_presents"), transcript_designations(present, "user") ],
      [ t("meeting_transcript.groupe_invites"), transcript_designations(guests, "user") ],
      [ t("meeting_transcript.groupe_contacts"), transcript_designations(contacts, "contact") ]
    ].reject { |(_, options)| options.empty? }

    grouped_options_for_select(groups, transcript_voice_designation(voice))
  end

  # La désignation ACTUELLE d'une voix — ce que le sélecteur présélectionne.
  def transcript_voice_designation(voice)
    return "user:#{voice.user_id}" if voice.user_id.present?
    return "contact:#{voice.contact_id}" if voice.contact_id.present?

    nil
  end

  def transcript_designations(people, kind)
    Array(people).map { |person| [ person.display_name, "#{kind}:#{person.id}" ] }
  end
end
