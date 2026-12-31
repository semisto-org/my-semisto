# Docs & Files (ISC-1293→1304, #1259) — ce que la page d'un fichier DIT de sa
# transcription. Rien ici ne dépend de qui regarde : ces phrases sont rendues
# dans le partial DIFFUSÉ, donc hors requête.
module UploadTranscriptionsHelper
  # La pastille d'état, exactement celle des réunions : « en attente de
  # transcription », « transcription en cours… · tranche 5 sur 22 », et la durée
  # de calcul quand c'est fini. La tranche EN COURS (et non le compte des
  # faites) est ce qu'un humain lit sur une barre d'avancement — et c'est ce qui
  # distingue une transcription de cinq heures d'une transcription morte.
  def upload_transcription_status_label(transcription)
    if (progress = transcription.slice_progress)
      return t("upload_transcription.statut.processing_tranche",
               chunk: progress[:current], total: progress[:total])
    end

    if transcription.ready?
      duration = transcript_duration(transcription.processing_seconds)
      return duration ? t("upload_transcription.statut.ready_duree", duration: duration)
                   : t("upload_transcription.statut.ready")
    end

    t("upload_transcription.statut.#{transcription.status}")
  end

  # Le libellé d'une transcription dans la LISTE d'un fichier qui en porte
  # plusieurs (D4). La date suffit à les distinguer — c'est la seule chose qui
  # change d'une passe à l'autre.
  def upload_transcription_entry_label(transcription)
    t("upload_transcription.entree_liste", date: l(transcription.created_at, format: :short))
  end

  # ── #1112 (ISC-1032), version fichier ───────────────────────────────────────
  # Le complément d'une notification de transcription de fichier, ou nil. « La
  # transcription a échoué » sans dire de QUOI ne vaut pas mieux que la pastille
  # qu'on venait de fuir.
  #
  # DÉRIVÉ à l'affichage, jamais copié dans la notification : une phrase figée
  # le jour de l'envoi mentirait dès la relance. Chaque branche vérifie donc que
  # la transcription est ENCORE dans l'état dont la notification parlait.
  UPLOAD_TRANSCRIPT_NOTIFICATION_KINDS =
    %w[upload_transcript_ready upload_transcript_failed upload_transcript_unavailable].freeze

  def notification_upload_transcript_hint(notification)
    return nil unless UPLOAD_TRANSCRIPT_NOTIFICATION_KINDS.include?(notification.kind)

    upload = notification.recording&.recordable
    return nil unless upload.is_a?(Upload)

    transcription = upload.transcriptions.first
    return nil unless transcription

    case notification.kind
    when "upload_transcript_failed"      then t(transcription.failure_key) if transcription.failed?
    when "upload_transcript_unavailable" then t("upload_transcription.unavailable_hint") if transcription.unavailable?
    end
  end
end
