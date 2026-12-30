# #1259 (ISC-1294) — LE CONTRAT QUE `Transcription::Pipeline` APPELLE.
#
# Le pipeline (ffmpeg → tranches sur silences → whisper → diarisation → fusion)
# ne connaît pas les réunions : il connaît un objet qui porte un `audio`, sait
# ouvrir un travail (`start_processing!`), poser un plan de coupe
# (`plan_slices!`), acquérir une tranche (`slice_done!`), rendre les tranches
# dans l'ordre (`slices_in_order`) et se terminer (`mark_ready!`, `mark_failed!`,
# `mark_unavailable!`). Ce contrat était écrit UNE fois, dans `MeetingTranscript`,
# et la transcription d'un fichier déposé dans Docs & Files l'aurait recopié.
#
# Il est donc extrait ici, tel quel — mêmes constantes, mêmes calculs, mêmes
# noms. `MeetingTranscript` ne change pas de comportement d'un pouce : ce qui
# lui est propre (les voix, la pré-attribution, le transcript déposé en JSON,
# ses notifications, sa diffusion Turbo) reste chez lui.
#
# Deux points de branchement, et deux seulement :
#   • `failure_i18n_scope` — la famille de clés qui traduit un code d'échec en
#     une phrase. Les réunions parlent de « déposer un transcript déjà fait » ;
#     un fichier audio n'a pas cette porte, et sa phrase ne doit pas la nommer.
#   • `notifier_la_fin!(kind)` — chaque modèle sait à quel recording accrocher
#     sa ligne de « Hey ! », et sous quel kind. La garde anti-doublon
#     (`saved_change_to_status?`) reste chez l'appelant, pour la même raison
#     qu'avant : elle parle de CETTE sauvegarde.
module Transcribable
  extend ActiveSupport::Concern

  STATUSES = %w[pending processing ready failed unavailable].freeze

  # #1075 — LES CODES D'ÉCHEC, en liste close. `Transcription::Pipeline` nomme
  # chacun de ses arrêts (`Failure` porte un code) et le job y ajoute son filet
  # (`pipeline_error`). `worker_lost` (#1092) n'est pas un arrêt du pipeline :
  # c'est l'ABSENCE d'arrêt — le processus a été tué, et c'est le ramassage
  # (`Transcription::Watchdog`) qui pose l'état terminal depuis l'extérieur.
  FAILURE_CODES = %w[no_audio ffmpeg_failed whisper_failed diarization_failed pipeline_error worker_lost].freeze

  # ── #1092 — LE PLAFOND D'UN TRAVAIL « EN COURS » ────────────────────────────
  #
  #   plafond = SOCLE + FACTEUR × durée de l'audio
  #
  # FACTEUR — whisper mesuré à 1,13× le temps réel (spike ISC-809) et la
  # diarisation à 0,31× (relevé de prod du 03/09) : une heure d'audio coûte
  # ~1,45 h de calcul. Le facteur retenu est 3,0, soit un peu plus du DOUBLE de
  # la vitesse mesurée — la marge paie une machine chargée, et le fait qu'une
  # transcription légitime doit toujours gagner contre le ramasseur.
  #
  # SOCLE — ce qui ne dépend pas de la durée connue (téléchargement, conversion
  # WAV, passe `silencedetect`, assemblage), et surtout la SEULE allocation tant
  # que `duration_seconds` est nul : il n'est renseigné qu'au plan de coupe.
  PROCESSING_FLOOR_SECONDS = 30 * 60
  PROCESSING_FACTOR = 3.0

  included do
    validates :status, inclusion: { in: STATUSES }

    scope :en_cours, -> { where(status: "processing") }
  end

  class_methods do
    # La famille de clés i18n qui traduit un code d'échec. Chaque modèle
    # transcriptible nomme la sienne — les phrases diffèrent parce que les
    # gestes de repli diffèrent.
    def failure_i18n_scope = raise(NotImplementedError, "#{name} doit nommer sa famille de clés d'échec")
  end

  # ── L'état, rendu tel quel ────────────────────────────────────────────────

  def pending?     = status == "pending"
  def processing?  = status == "processing"
  def ready?       = status == "ready"
  def failed?      = status == "failed"
  def unavailable? = status == "unavailable"
  # « Le pipeline a-t-il la main ? » — le moment où un second geste doublerait
  # un travail en cours, et le seul refus 409 de la tranche.
  def busy? = pending? || processing?

  # ── Le travail par tranches (#1111, ISC-1025/1029/1030) ────────────────────
  # `work` : { "plan" => [{ "index", "start", "end" }, …],
  #            "slices" => { "0" => { "segments", "turns", "embeddings", "seconds" }, … } }
  # Le plan de coupe est calculé une fois par audio ; chaque tranche terminée y
  # est écrite avec ce que whisper et la diarisation ont rendu (temps absolus).
  # C'est l'ACQUIS d'une transcription : un job relancé après un redéploiement
  # reprend à la première tranche manquante.

  def slice_plan = Array(work["plan"])
  def slices = work["slices"].is_a?(Hash) ? work["slices"] : {}
  def slice_done?(index) = slices.key?(index.to_s)
  def slices_total = slice_plan.size
  def slices_done_count = slices.size
  def slices_seconds = slices.values.sum { |tranche| tranche["seconds"].to_i }

  # Les tranches acquises, dans l'ordre du plan, bornes comprises — ce que
  # l'assemblage recoud.
  def slices_in_order
    slice_plan.filter_map do |tranche|
      acquired = slices[tranche["index"].to_s]
      acquired && tranche.merge(acquired)
    end
  end

  # « Tranche 5 sur 22 » : celle EN COURS, pas le compte des faites — c'est ce
  # qu'un humain lit sur une barre d'avancement. Nil tant qu'il n'y a pas de
  # plan (avant la conversion) ou hors traitement.
  def slice_progress
    return nil unless processing? && slices_total.positive?

    { done: slices_done_count, current: [ slices_done_count + 1, slices_total ].min, total: slices_total }
  end

  def plan_slices!(plan, duration_seconds: nil)
    update!(work: work.merge("plan" => plan, "slices" => {}),
            duration_seconds: duration_seconds || self.duration_seconds)
  end

  def slice_done!(index, segments:, turns:, embeddings:, seconds:)
    tranche = { "segments" => segments, "turns" => turns, "embeddings" => embeddings, "seconds" => seconds }
    update!(work: work.merge("slices" => slices.merge(index.to_s => tranche)))
  end

  # ── Les transitions du pipeline ────────────────────────────────────────────

  def start_processing!
    update!(status: "processing", processing_started_at: Time.current, error_code: nil, error_detail: nil)
  end

  # Le repli sur `updated_at` couvre les enregistrements d'avant la colonne :
  # mieux vaut une horloge approximative qu'un travail sans horloge, qui serait
  # par construction inramassable.
  def processing_since = processing_started_at || updated_at

  def processing_elapsed_seconds(now = Time.current)
    return nil unless processing?

    [ (now - processing_since).round, 0 ].max
  end

  # Le plafond, en secondes. `duration_seconds` est nul tant que le plan de
  # coupe n'est pas fait : le socle est alors toute l'allocation.
  def processing_allowance = PROCESSING_FLOOR_SECONDS + (PROCESSING_FACTOR * duration_seconds.to_i)

  def processing_deadline
    return nil unless processing?

    processing_since + processing_allowance
  end

  # « Trop vieux pour être vivant » — l'horloge SEULE, qui ne décide de rien :
  # c'est `Transcription::Watchdog` qui croise ce verdict avec l'état réel de la
  # file avant de faucher quoi que ce soit.
  def processing_overdue?(now = Time.current)
    processing? && processing_deadline < now
  end

  # La chaîne n'est pas installée sur cette machine (décision d'architecture
  # T7). Ce n'est PAS un échec : le fichier reste là, et relancer suffira le
  # jour où le volume sera monté.
  def mark_unavailable!(detail: nil)
    update!(status: "unavailable", error_code: "chain_unavailable", error_detail: detail)
    notifier_la_fin!(kind_de_notification("unavailable"))
  end

  def mark_failed!(code, detail = nil)
    update!(status: "failed", error_code: code.to_s, error_detail: detail.to_s.truncate(2000))
    notifier_la_fin!(kind_de_notification("failed"))
  end

  # #1075 — la clé de la phrase à rendre. Un code hors liste retombe sur le
  # générique : c'est la seule façon qu'un pipeline plus récent que l'écran
  # n'affiche pas « translation missing » à Michael un dimanche soir.
  def failure_key
    code = error_code.to_s
    suffix = FAILURE_CODES.include?(code) ? code : "inconnu"
    "#{self.class.failure_i18n_scope}.#{suffix}"
  end

  private

  # Le kind de notification pour une issue donnée. Nommé par chaque modèle : les
  # trois lignes de « Hey ! » d'une réunion et celles d'un fichier n'appellent
  # pas les mêmes gestes, donc ne partagent pas leurs kinds.
  def kind_de_notification(_issue) = raise(NotImplementedError)

  # `changement` est le CONTRE-DOUBLON : un état terminal reposé sur lui-même
  # (une relance qui retombe sur le même échec, un ramasseur qui repasse) ne
  # re-prévient pas. Il est un paramètre plutôt qu'une lecture interne parce
  # qu'un appelant peut avoir ré-enregistré l'objet entre-temps —
  # `saved_change_to_status?` ne parle que de la dernière sauvegarde.
  def notifier_la_fin!(_kind, changement: saved_change_to_status?) = raise(NotImplementedError)
end
