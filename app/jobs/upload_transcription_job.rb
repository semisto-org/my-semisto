# Docs & Files (ISC-1294, #1259) — LE job qui transcrit un fichier du coffre.
#
# ── LA MÊME SERRURE QUE LES RÉUNIONS, ET C'EST TOUT L'ENJEU (D3) ─────────────
# Une transcription coûte 910 Mio de RAM et 293 % de CPU (spike ISC-809) : deux
# en parallèle, c'est la prod de Michael à genoux. `TranscriptionJob` verrouille
# donc la concurrence à 1 sous une clé CONSTANTE. Un job frère qui se
# contenterait de recopier `key:` ne partagerait PAS cette serrure : Solid Queue
# compose la clé réelle `groupe/clé`, et le groupe vaut par défaut le NOM DE LA
# CLASSE (`ActiveJob::ConcurrencyControls::DEFAULT_CONCURRENCY_GROUP`). D'où le
# `group:` explicite — sans lui, un fichier et une réunion se transcriraient en
# même temps, ce que toute la tranche T7 existe pour empêcher. Un test gèle
# l'égalité des deux clés.
#
# Pourquoi un job FRÈRE plutôt qu'un `TranscriptionJob` rendu polymorphe : le
# ramassage des transcriptions abandonnées (#1092) retrouve les jobs d'un
# transcript par `class_name` ET par le premier argument sérialisé. Rendre
# l'existant polymorphe changeait la forme de ses arguments, donc cassait le
# ramassage des réunions déjà en file au moment du déploiement. Deux classes,
# une serrure.
#
# ── L'absence de la chaîne n'est pas une panne ──────────────────────────────
# Les binaires ne sont pas dans l'image (décision d'architecture T7). Quand ils
# manquent, le job ne lève RIEN : il pose l'état `unavailable`, nomme ce qui
# manque, et s'arrête. Le fichier reste là, et relancer suffira le jour où le
# volume sera monté.
class UploadTranscriptionJob < ApplicationJob
  queue_as :transcription

  limits_concurrency key: ->(*) { "meeting-transcription" },
                     group: "TranscriptionJob", to: 1, duration: 12.hours

  discard_on ActiveJob::DeserializationError
  discard_on ActiveRecord::RecordNotFound

  def perform(transcription_id)
    transcription = UploadTranscription.find(transcription_id)
    return unless transcription.audio.attached?

    manquants = Transcription::Chain.missing
    return transcription.mark_unavailable!(detail: manquants.join(", ")) if manquants.any?

    Transcription::Pipeline.new(transcription).call
  rescue Transcription::Pipeline::Failure => e
    # Un échec NOMMÉ : l'écran le traduit en une phrase et propose de relancer.
    transcription&.mark_failed!(e.code, e.message)
  rescue StandardError => e
    # Le filet : même une panne qu'on n'a pas prévue laisse un état lisible
    # plutôt qu'une transcription bloquée en « en cours » pour l'éternité.
    Rails.logger.error("[UploadTranscriptionJob] #{e.class}: #{e.message}")
    transcription&.mark_failed!(:pipeline_error, "#{e.class}: #{e.message}")
    raise
  end
end
