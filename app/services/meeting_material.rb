# T8 Réunions (ISC-815, #997) — LA MATIÈRE d'un compte rendu : tout ce que la
# réunion a laissé derrière elle, mis à plat en un texte que Nova peut lire.
#
# Six sources, dans l'ordre où elles racontent la réunion :
#   1. la fiche (titre, type, dates, présents réels) ;
#   2. l'ordre du jour parcouru (points et pauses, porteurs, durées, et — depuis
#      #1168 — l'état de chaque point : traité en séance, traité hors séance,
#      non traité) ;
#   3. les notes de chacun (T4) — la matière la plus dense ;
#   4. le relevé d'actions (T5), avec son état ;
#   5. le fil de commentaires, découpé avant / pendant / après d'après les
#      horodatages de la réunion (D15, même dérivation que les séparateurs) ;
#   6. le TRANSCRIPT (T7), quand il y en a un de prêt.
#
# ── LE TRANSCRIPT, ET CE QUE SON ABSENCE A COÛTÉ (#1057) ─────────────────────
# `ScheduleEntry#transcript_text` rend les répliques de la réunion, une par
# ligne, quand un transcript `ready` existe — `nil` sinon, y compris pendant que
# le pipeline travaille. La matière l'embarque en dernier bloc, et le prompt
# cesse alors d'annoncer à Nova qu'elle n'a pas de transcription.
#
# L'appel est DIRECT, et il l'est exprès. Il a été un `try` tant que T7 n'était
# pas livrée — et c'est ce `try` qui a fabriqué le défaut : T7 livrée, le pont
# jamais posé, l'appel a continué de rendre `nil` en silence pendant que les
# 854 répliques de la première vraie réunion transcrite dormaient à côté. Nova a
# écrit « aucune transcription disponible » sans qu'aucune erreur ne s'allume.
# Un appel direct casse le jour où la méthode disparaît : c'est précisément le
# service qu'on lui demande.
class MeetingMaterial
  # Le fil peut être long ; au-delà, on cesse d'apporter du signal et on paie des
  # tokens. Les commentaires les plus RÉCENTS sont gardés — ce sont ceux qui
  # parlent de la réunion qui vient de finir.
  MAX_COMMENTS = 80

  def initialize(entry)
    @entry = entry
  end

  def transcript? = transcript.present?

  # Le texte complet, prêt à partir en contexte.
  def to_s
    [ fiche, ordre_du_jour, notes_de_points, notes, decisions, actions, commentaires, transcript_bloc ].compact.join("\n\n")
  end

  # ISC-1068 (#1169) — « la matière du compte rendu suit l'ordre du jour ».
  # `MeetingMinutes.prompt` s'en sert pour le DIRE à Nova : quand un scribe a
  # documenté les points, c'est cette structure-là qui porte la réunion, et pas
  # un fil de notes personnelles qu'il faudrait recoudre.
  def point_notes? = points_documentes.any?

  # SUR QUOI le compte rendu a été écrit (Michael, 2026-10-26 : « qu'il soit noté
  # sur base de quoi le compte rendu a été rédigé : juste l'audio, la
  # retranscription et/ou des notes prises pendant la réunion concernant chaque
  # point de l'ordre du jour »). Un inventaire, pas un texte : la carte le met
  # en forme, l'API le sert tel quel. Clés en chaînes — il dort en jsonb.
  #
  # L'audio n'est jamais lu par Nova : il l'est par la chaîne de transcription,
  # et c'est la retranscription qui arrive dans la matière. `audio` dit donc
  # « la retranscription vient d'un enregistrement de la réunion », par
  # opposition à un transcript déposé tout fait.
  def sources
    transcription = transcript? ? entry.meeting_transcript : nil
    {
      "audio" => transcription&.from_server? || false,
      "transcript" => transcription && { "source" => transcription.source, "lines" => transcription.lines.size },
      "points" => entry.agenda_items.ordered.includes(note: :rich_text_body).select(&:point?).map do |item|
        { "title" => item.display_title, "note" => item.note?, "state" => etat_cle(item) }
      end,
      "notes_by" => entry.meeting_notes.includes(:user).select(&:content?).map { |n| n.user.display_name },
      "actions" => entry.meeting_actions.count,
      "decisions" => entry.meeting_decisions.count,
      "comments" => recording ? recording.comments.count : 0
    }
  end

  private

  attr_reader :entry

  def recording = entry.recording

  def transcript = @transcript ||= entry.transcript_text.presence

  def fiche
    lignes = [ "# La réunion" ]
    lignes << "Titre : #{recording&.title}"
    lignes << "Type de réunion : #{entry.meeting_type.name}" if entry.meeting_type
    lignes << "Date : #{I18n.l(entry.starts_at.to_date, format: :long)}" if entry.starts_at
    if entry.meeting_started_at && entry.meeting_ended_at
      lignes << "Déroulée de #{I18n.l(entry.meeting_started_at, format: :short)} à #{I18n.l(entry.meeting_ended_at, format: :short)}"
    end
    presents = entry.attended_users.map(&:display_name)
    lignes << "Présents : #{presents.join(', ')}" if presents.any?
    invites = entry.participants.map(&:display_name) - presents
    lignes << "Invités absents : #{invites.join(', ')}" if invites.any?
    lignes.join("\n")
  end

  def ordre_du_jour
    items = entry.agenda_items.to_a
    return nil if items.empty?

    lignes = items.map do |item|
      details = []
      details << item.owner.display_name if item.owner
      details << "#{item.duration_minutes} min" if item.duration_minutes
      # ISC-1063 (#1168) — trois destins possibles pour un point, et Nova doit
      # les distinguer : raconter un point que personne n'a abordé serait une
      # invention, passer sous silence un point réglé au café serait un oubli.
      # « En séance » = le curseur s'y est arrêté un jour (`addressed_at`) ;
      # « hors séance » = marqué traité sans y être jamais passé.
      details << etat_du_point(item) if item.point?
      suffixe = details.any? ? " (#{details.join(' · ')})" : ""
      "#{item.pause? ? 'Pause' : 'Point'} : #{item.display_title}#{suffixe}"
    end
    "# Ordre du jour\n#{lignes.join("\n")}"
  end

  def etat_cle(item)
    return "skipped" unless item.covered?

    item.addressed? ? "addressed" : "covered"
  end

  def etat_du_point(item)
    return "non traité" unless item.covered?

    item.addressed? ? "traité en séance" : "traité hors séance"
  end

  # ISC-1068 (#1169) — LES NOTES DE POINT, structurées PAR POINT D'ORDRE DU JOUR
  # et placées AVANT les notes de séance personnelles.
  #
  # L'ordre n'est pas cosmétique : c'est lui qui dit à Nova ce qui fait autorité.
  # Michael, le 2026-09-09 : « même si on n'enregistre pas la réunion avec un
  # micro et qu'on ne fait pas de retranscription, on peut partir de ces notes,
  # de l'ordre du jour, de chaque point, et en faire un compte rendu propre ».
  # Une réunion SANS transcription mais AVEC des notes de point a donc de quoi
  # produire un compte rendu qui cite chaque point documenté.
  #
  # Chaque bloc redit le titre, le porteur et l'état du point : le compte rendu
  # se rédige point par point, et un point traité hors séance ne se raconte pas
  # comme un point qu'on a discuté.
  def notes_de_points
    documentes = points_documentes
    return nil if documentes.empty?

    blocs = documentes.map do |item|
      details = []
      details << item.owner.display_name if item.owner
      details << etat_du_point(item)
      "## #{item.display_title} (#{details.join(' · ')})\n#{item.note.plain_text}"
    end
    "# Notes prises par point d'ordre du jour\n#{blocs.join("\n\n")}"
  end

  def points_documentes
    @points_documentes ||= entry.agenda_items.ordered.includes(:owner, note: :rich_text_body)
                                .select { |item| item.point? && item.note? }
  end

  def notes
    prises = entry.meeting_notes.includes(:user).select(&:content?)
    return nil if prises.empty?

    blocs = prises.map { |n| "## Notes de #{n.user.display_name}\n#{n.body.to_plain_text.strip}" }
    "# Prises de notes\n#{blocs.join("\n\n")}"
  end

  # Les décisions CONSIGNÉES en séance (Michael, 2026-12-17) : écrites par les
  # participants eux-mêmes, elles vont telles quelles dans la section
  # « Décisions » du compte rendu, sans reformulation.
  def decisions
    prises = entry.meeting_decisions.to_a
    return nil if prises.empty?

    "# Décisions consignées en séance (à reprendre telles quelles)\n#{prises.map { |d| "- #{d.to_line}" }.join("\n")}"
  end

  def actions
    relevees = entry.meeting_actions.includes(:owner).to_a
    return nil if relevees.empty?

    lignes = relevees.map do |a|
      etat = if a.done_inline? then "réglée en séance"
      elsif a.promoted? then "promue en tâche"
      else "ouverte"
      end
      "- #{a.body} · porteur : #{a.owner&.display_name || 'à définir'} (#{etat})"
    end
    "# Relevé d'actions déjà noté\n#{lignes.join("\n")}"
  end

  def commentaires
    fil = recording&.comments&.includes(:creator)&.order(:created_at)&.last(MAX_COMMENTS)
    return nil if fil.blank?

    lignes = fil.map do |c|
      corps = c.recordable.body&.to_plain_text.to_s.strip
      next if corps.blank?
      "[#{phase(c.created_at)}] #{c.creator.display_name} : #{corps}"
    end.compact
    return nil if lignes.empty?

    "# Fil de commentaires\n#{lignes.join("\n")}"
  end

  # D15 — la même dérivation que les séparateurs du fil : rien de nouveau sur
  # les commentaires, juste les deux horodatages de la réunion lus comme des
  # bornes.
  def phase(instant)
    return "avant" if entry.meeting_started_at.nil? || instant < entry.meeting_started_at
    return "pendant" if entry.meeting_ended_at.nil? || instant <= entry.meeting_ended_at
    "après"
  end

  def transcript_bloc
    return nil if transcript.blank?
    "# Transcription\n#{transcript}"
  end
end
