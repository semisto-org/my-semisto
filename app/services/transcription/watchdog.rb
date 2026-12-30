module Transcription
  # #1092 — LE RAMASSAGE DES TRANSCRIPTIONS ABANDONNÉES.
  #
  # ── Le défaut, mesuré en prod le 2026-09-03 ────────────────────────────────
  # Une transcription mise en file à 22 h 30 ; un déploiement Coolify remplace
  # le conteneur pendant qu'elle tourne ; le processus meurt avec lui. Le
  # transcript reste `processing` **définitivement** — `statut=processing
  # code=nil lignes=0`. À l'écran : « transcription en cours » pour toujours, et
  # aucun geste possible (« Relancer » ne s'offre qu'aux états terminaux, ce
  # qui est juste : un travail en cours ne se relance pas).
  #
  # Ce n'est pas un bug ponctuel, c'est un ÉTAT TERMINAL MANQUANT. `TranscriptionJob`
  # pose `start_processing!` puis fait confiance à son `rescue` — qui ne tourne
  # pas dans un processus tué par signal. Il n'existe donc AUCUN chemin, dans le
  # job, qui pose l'état de sortie ; il faut le poser de l'extérieur.
  #
  # ── Deux conditions, jamais une seule ──────────────────────────────────────
  # Une transcription légitime dure des HEURES depuis #1111 (5 h 30 d'audio en
  # 22 tranches). L'horloge seule fauche donc des travaux vivants, et l'absence
  # de job seule fauche la fenêtre de course entre la mise en file et la
  # première tranche. Un transcript est ramassé quand les DEUX sont vraies :
  #
  #   1. aucun job VIVANT ne le porte — la file est interrogée, pas devinée ;
  #   2. et soit la file a CONSTATÉ la mort du job (Solid Queue lui a posé une
  #      `FailedExecution`), soit le plafond de `MeetingTranscript` est dépassé.
  #
  # La deuxième branche existe parce que la file peut avoir tout oublié : un
  # `SIGKILL` du conteneur entier emporte aussi le superviseur, et si aucun
  # worker ne redémarre, personne n'élaguera jamais le processus mort.
  #
  # ── Ce que Solid Queue sait déjà d'un job mort (lu dans la gem 1.7.0) ──────
  # Le superviseur élague les processus dont le battement date de plus de
  # `SolidQueue.process_alive_threshold` (5 min par défaut) :
  # `Process#prune` → `fail_all_claimed_executions_with(ProcessPrunedError)` →
  # `ClaimedExecution#failed_with` → `finalize { job.failed_with(error) }`, et
  # `finalize` appelle `job.unblock_next_blocked_job`, qui **relâche la
  # serrure** (`Semaphore.signal`) et débloque le suivant. Au démarrage, le
  # `after_boot :fail_orphaned_executions` fait le même travail pour les
  # exécutions dont la ligne de processus a disparu.
  #
  # Autrement dit : la serrure `TranscriptionJob/meeting-transcription` est
  # normalement rendue TOUTE SEULE, et ce module n'a pas à la prendre pour
  # cible. Il vérifie quand même le seul cas que Solid Queue ne couvre pas —
  # une serrure prise alors qu'AUCUN job vivant n'existe sous sa clé — parce
  # qu'elle ne s'ouvrirait sinon qu'à son expiration, douze heures plus tard
  # (`limits_concurrency … duration: 12.hours`), en bloquant toutes les
  # transcriptions de tous les hubs.
  module Watchdog
    module_function

    # ── #1259 (ISC-1301) — DEUX MODÈLES, UNE SEULE SERRURE ────────────────────
    # La transcription d'un fichier de Docs & Files passe par le MÊME pipeline,
    # la MÊME queue et la MÊME serrure que celle d'une réunion : elle meurt donc
    # exactement de la même façon — un worker tué, aucun `rescue` qui tourne, et
    # un état `processing` qui ne se referme jamais. Le ramassage les balaie
    # toutes les deux, avec le même plafond `SOCLE + 3,0 × durée`.
    #
    # La table dit à chaque modèle QUEL job le porte : c'est ce qui permet à
    # `jobs_de` de ne pas confondre le job 12 d'une réunion avec le job 12 d'un
    # fichier — deux classes distinctes, deux espaces d'identifiants distincts.
    CLASSES_DE_JOB = {
      "MeetingTranscript" => "TranscriptionJob",
      "UploadTranscription" => "UploadTranscriptionJob"
    }.freeze

    def modeles = [ MeetingTranscript, UploadTranscription ]

    # La clé de serrure du job — celle que Solid Queue calcule
    # (`concurrency_group/param`), pas une chaîne recopiée à la main. Les deux
    # jobs rendent la MÊME (`UploadTranscriptionJob` déclare `group:
    # "TranscriptionJob"`), et un test le gèle.
    def cle_de_serrure = TranscriptionJob.new(0).concurrency_key

    # Le balayage. Rend les transcriptions RAMASSÉES, pour que l'appelant puisse
    # les journaliser.
    def balayer!(now: Time.current)
      dead = modeles.flat_map { |template| template.en_cours.to_a }
                     .select { |transcript| mort?(transcript, now: now) }
      dead.each { |transcript| ramasser!(transcript) }
      liberer_serrure_orpheline!
      dead
    end

    def mort?(transcript, now: Time.current)
      jobs = jobs_de(transcript)
      return false if jobs.any? { |job| vivant?(job) }

      jobs.any? { |job| job.failed_execution.present? } || transcript.processing_overdue?(now)
    end

    # L'état terminal, enfin posé. `mark_failed!` diffuse par le flux Turbo
    # habituel (`after_commit :diffuser`) : l'écran passe de « en cours » à
    # « le serveur a été redémarré » sans rechargement, et le bouton
    # « Relancer » apparaît. Les tranches déjà acquises restent dans `work`
    # (ISC-1029) — relancer ne recalcule que ce qui manque.
    def ramasser!(transcript)
      Rails.logger.warn(
        "[Transcription::Watchdog] transcript #{transcript.id} ramassé — " \
        "en cours depuis #{transcript.processing_elapsed_seconds} s, plafond #{transcript.processing_allowance.round} s"
      )
      transcript.mark_failed!(:worker_lost, detail_de(transcript))
    end

    # Les jobs de CE transcript, vivants ou non. `finished_at` non nul = terminé
    # normalement, donc sans intérêt ici. Le filtre final se fait en Ruby :
    # `arguments` est du JSON sérialisé, et un `LIKE` sur son texte confondrait
    # le transcript 12 avec le 120.
    def jobs_de(transcript)
      SolidQueue::Job.where(class_name: CLASSES_DE_JOB.fetch(transcript.class.name), finished_at: nil)
                     .includes(:failed_execution)
                     .select { |job| Array(job.arguments&.dig("arguments")).first == transcript.id }
    end

    # VIVANT = la file le porte encore : en attente, planifié, bloqué derrière
    # la serrure, ou réclamé par un worker. Un job à qui Solid Queue a posé une
    # `FailedExecution` ne repartira jamais de lui-même — il n'est pas vivant.
    def vivant?(job) = job.failed_execution.blank?

    def detail_de(transcript)
      acquired = transcript.slices_total.positive? ? " Tranches acquises : #{transcript.slices_done_count}/#{transcript.slices_total}." : ""
      "Aucun job vivant pour ce transcript. En cours depuis #{transcript.processing_elapsed_seconds} s " \
        "(plafond #{transcript.processing_allowance.round} s).#{acquired}"
    end

    # La serrure ORPHELINE : prise, alors qu'aucun job vivant ne peut la rendre.
    # La garde est stricte — une exécution BLOQUÉE est un job vivant, donc la
    # présence d'un attendant suffit à ce qu'on ne touche à rien (c'est Solid
    # Queue qui le débloquera en rendant la serrure). Supprimer la ligne plutôt
    # qu'incrémenter sa valeur : `Semaphore.wait` la recrée à la prochaine mise
    # en file, avec sa valeur et son expiration justes.
    # Les DEUX classes sont interrogées : elles partagent la serrure, donc un
    # job de fichier encore vivant suffit à ce qu'on ne touche à rien — la
    # libérer sous ses pieds rouvrirait la porte à deux transcriptions
    # simultanées, ce que toute la tranche existe pour empêcher.
    def liberer_serrure_orpheline!
      return 0 if SolidQueue::Job.where(class_name: CLASSES_DE_JOB.values, finished_at: nil)
                                 .where.missing(:failed_execution).exists?

      SolidQueue::Semaphore.where(key: cle_de_serrure)
                           .where(value: ...TranscriptionJob.concurrency_limit)
                           .delete_all
    end
  end
end
