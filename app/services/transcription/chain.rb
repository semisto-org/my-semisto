module Transcription
  # T7 Réunions (ISC-816, #997) — OÙ vit la chaîne de transcription, et
  # est-elle EN ÉTAT DE TOURNER ? Rien d'autre. Ce module ne transcrit pas : il
  # répond à « le binaire démarre-t-il, à quel chemin, avec quel modèle », pour
  # que le job puisse constater proprement une indisponibilité au lieu de lancer
  # un pipeline qui échouera trois étapes plus loin.
  #
  # ── La décision d'architecture de la tranche ─────────────────────────────────
  # Les binaires (whisper-cli, venv sherpa-onnx, modèles, ffmpeg) ne sont PAS
  # dans l'image Docker, et cette tranche n'y touche pas : monter ~800 Mio dans
  # l'image de prod de Michael est un geste d'infrastructure, pas un effet de
  # bord d'une feature. Le code est donc écrit pour que l'absence soit un ÉTAT
  # LISIBLE (« transcription serveur indisponible ») et pas une panne, et pour
  # que l'activation ne demande aucun redéploiement de code : un volume, des
  # variables d'environnement, c'est tout.
  #
  # ── Pourquoi on LANCE les binaires au lieu de les regarder (#1082) ───────────
  # Le 2026-09-03, la prod a dit « la transcription a échoué » sur la réunion
  # 8395. Le vrai message était celui-ci :
  #
  #     /opt/transcription/bin/whisper-cli: error while loading shared libraries:
  #     libwhisper.so.1: cannot open shared object file
  #
  # Le binaire EXISTAIT et portait le bit `x`. `File.executable?` disait donc
  # oui, la chaîne se déclarait disponible, le pipeline démarrait, et l'échec
  # ressortait sous `whisper_failed` — un code qui accuse la reconnaissance de
  # la parole alors que le sujet était un montage incomplet. Michael a vu
  # « relance quand tu veux » devant un geste qui ne pouvait pas marcher.
  #
  # D'où la règle : **présent ne vaut pas exécutable**. Chaque exécutable est
  # LANCÉ une fois, à vide, avec un drapeau inoffensif, et c'est son code de
  # retour qui décide. Les trois drapeaux ont été mesurés dans le conteneur de
  # prod le 2026-09-03 — `whisper-cli --help`, `ffmpeg -version` et
  # `python -c pass` y sortent tous en 0.
  #
  # Les défauts reprennent la disposition recommandée par le spike ISC-809
  # (`Plans/SpikeTranscription.md`), réarrangée sous une racine unique pour
  # qu'un seul montage suffise :
  #
  #   $TRANSCRIPTION_ROOT (défaut /opt/transcription)
  #     bin/whisper-cli                         ← build Release de whisper.cpp
  #     venv/bin/python                          ← venv sherpa-onnx 1.13.6
  #     models/ggml-large-v3-turbo-q5_0.bin      ← 548 Mio
  #     models/sherpa-onnx-pyannote-segmentation-3-0/model.onnx
  #     models/3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx
  #
  # Chaque chemin est surchargeable individuellement, et `ffmpeg` se cherche
  # dans le PATH par défaut.
  module Chain
    DEFAULT_ROOT = "/opt/transcription".freeze

    # Le délai au-delà duquel une sonde est un ÉCHEC. Un binaire qui pend ne
    # doit pas bloquer la queue `transcription`, dont la concurrence est déjà
    # à 1 : une réunion en attente derrière un `--help` qui ne rend jamais la
    # main, c'est la file entière à l'arrêt.
    PROBE_TIMEOUT_DEFAUT = "10".freeze

    # Une chaîne EN PANNE se re-sonde, une chaîne SAINE non. Asymétrie voulue :
    # le jour où Michael répare le montage, « Relancer la transcription » doit
    # marcher sans redémarrer le conteneur — alors qu'une chaîne qui va bien n'a
    # aucune raison de se dégrader sous les pieds d'un worker.
    RECHECK_DEFAUT = "60".freeze

    GARDE = Mutex.new

    module_function

    def probe_timeout = ENV.fetch("TRANSCRIPTION_PROBE_TIMEOUT", PROBE_TIMEOUT_DEFAUT).to_f
    def retry_after = ENV.fetch("TRANSCRIPTION_RECHECK_SECONDS", RECHECK_DEFAUT).to_f

    def root = ENV.fetch("TRANSCRIPTION_ROOT", DEFAULT_ROOT)

    def whisper_cli = ENV.fetch("WHISPER_CLI_PATH", File.join(root, "bin/whisper-cli"))
    def whisper_model = ENV.fetch("WHISPER_MODEL_PATH", File.join(root, "models/ggml-large-v3-turbo-q5_0.bin"))
    def python = ENV.fetch("TRANSCRIPTION_PYTHON", File.join(root, "venv/bin/python"))

    def segmentation_model
      ENV.fetch("DIARIZATION_SEGMENTATION_MODEL",
                File.join(root, "models/sherpa-onnx-pyannote-segmentation-3-0/model.onnx"))
    end

    # ── 2026-09-04 — L'ENCODEUR DE VOIX A CHANGÉ, ET C'EST MESURÉ ────────────
    #
    # Michael, sur une réunion de 1 h 36 à TROIS participants : « 63 voix ont été
    # détectées alors que nous étions 3 ». L'ancien encodeur
    # (`3dspeaker_..._sv_zh-cn_...`) est entraîné sur des voix **chinoises**
    # uniquement ; sur du français, ses empreintes ne se regroupent pas, et
    # aucun seuil ne rattrape ça — 17 voix à 0,5, encore 7 à 0,9 sur un même
    # quart d'heure. Le nouveau couvre chinois ET anglais et sépare bien mieux :
    # sur le quart d'heure où les trois parlent, **43 % / 27 % / 26 %** de la
    # parole, soit 96 % tenus par trois voix. Le détail des mesures — quatre
    # encodeurs, quatre seuils — est en tête de `script/transcription/diarize.py`.
    #
    # Le fichier vit sur le volume, comme les autres : changer ce défaut suppose
    # qu'il y soit. `Chain.missing` le vérifie, et le vérifie en le LANÇANT
    # (#1082) — un modèle absent est nommé avant que le pipeline ne démarre.
    def embedding_model
      ENV.fetch("DIARIZATION_EMBEDDING_MODEL",
                File.join(root, "models/3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx"))
    end

    # Le SEUIL de regroupement des voix. 0,8 mesuré (cf. ci-dessus) ; 0,5 était
    # le défaut de sherpa-onnx, repris tel quel par le spike. Surchargeable :
    # une réunion à deux voix très proches peut demander plus haut.
    def cluster_threshold = ENV.fetch("DIARIZATION_CLUSTER_THRESHOLD", "0.8")

    # Le NOMBRE de voix, quand on le connaît. -1 = « devine ». On ne l'impose
    # PAS depuis le nombre de participants désignés : sur la réunion qui a
    # ouvert le sujet, l'app en comptait deux là où trois personnes parlaient,
    # et imposer un compte faux est pire que de laisser deviner.
    def num_speakers = ENV.fetch("DIARIZATION_NUM_SPEAKERS", "-1")

    # ── 2026-09-05 — LES TRÈS LONGS ENREGISTREMENTS PASSENT PAR TRANCHES (#1111) ──
    #
    # Michael, le 04/09 : « Le Semisto Day d'aujourd'hui c'est 5 h 30 d'audio :
    # est-ce que le serveur pourrait le gérer ? » Non : la diarisation de 1 h 36
    # avait demandé 9,2 Go la veille et le noyau l'avait tuée (11 Go de RAM).
    # Sa mémoire grimpe avec le CARRÉ de la durée — 972 Mo à 5 min, 1,1 Go à
    # 20 min, 9,2 Go à 96 min. Le pipeline découpe donc le WAV en tranches et
    # recoud les voix (`Slicing`, `Stitching`, `Consolidation`). Chaque réglage
    # ci-dessous est NOMMÉ, dérivé d'une mesure, et surchargeable sans
    # redéployer — la mesure de chacun est dans la PR #1111 et dans l'ISA
    # (ISC-1025→1028).

    # La durée VISÉE d'une tranche. Quinze minutes ont tenu en production la
    # nuit du 03/09 (sept tranches pour 1 h 36, sur une machine où 20 minutes
    # d'un bloc coûtaient 1,1 Go et 96 minutes 9,2 Go). La courbe mesurée dans
    # la PR #1111 — un socle constant plus un terme en carré de la durée —
    # donne à 16 min (cible + fenêtre) un pic sous le PLAFOND DÉCLARÉ de 2 Go
    # avec plusieurs fois la marge sur le terme quadratique ; à 30 min on
    # frôlerait ce plafond, à 60 on le doublerait.
    def slice_seconds = ENV.fetch("DIARIZATION_SLICE_SECONDS", "900").to_f

    # La demi-FENÊTRE autour de la cible où l'on cherche un silence pour caler
    # la coupe. Le relevé du 03/09 compte 1 116 tours de parole en 5 755 s —
    # une frontière de tour toutes les cinq secondes : soixante secondes de
    # part et d'autre trouvent un silence à coup sûr, et bornent la tranche à
    # cible + fenêtre, ce qui est la garantie mémoire.
    def slice_window_seconds = ENV.fetch("DIARIZATION_SLICE_WINDOW_SECONDS", "60").to_f

    # Ce qu'est un SILENCE pour `ffmpeg silencedetect` : au moins tant de
    # secondes sous tant de dB. 0,5 s sépare deux phrases sans jamais tomber
    # dans une respiration (0,2–0,3 s) ; -30 dB est sous le niveau de voix d'un
    # micro de salle et au-dessus de son souffle.
    def silence_seconds = ENV.fetch("DIARIZATION_SILENCE_SECONDS", "0.5").to_f
    def silence_noise_db = ENV.fetch("DIARIZATION_SILENCE_NOISE_DB", "-30").to_f

    # Le cosinus au-dessus duquel une voix d'une tranche et une voix d'une autre
    # sont la MÊME personne. 0,55 est le seuil qui a recousu trois voix sur
    # sept tranches le 03/09 (les miettes restées à part plafonnaient à 0,49) —
    # le même que `VoicePrint::DEFAULT_THRESHOLD`, pour la même raison.
    def stitch_threshold = ENV.fetch("DIARIZATION_STITCH_THRESHOLD", "0.55").to_f

    # La part de la parole totale sous laquelle une voix est une MIETTE à
    # replier. Le relevé du 03/09 : 46 / 31 / 22 % pour les trois vraies voix,
    # 0,0 à 0,2 % pour chacune des huit autres. Un pour cent tient au milieu
    # d'un fossé de deux ordres de grandeur.
    def negligible_share = ENV.fetch("DIARIZATION_NEGLIGIBLE_SHARE", "0.01").to_f

    # La durée sous laquelle un tour ne porte PAS d'empreinte exploitable
    # (passée à `diarize.py`). 1,5 s : c'est ce que le script appliquait déjà
    # en dur, et ce qui a laissé 101 fragments sans empreinte le 03/09 —
    # rattachés à leur voisin par `Consolidation`, jamais érigés en voix.
    def min_embedding_seconds = ENV.fetch("DIARIZATION_MIN_EMBEDDING_SECONDS", "1.5").to_f

    # Le script de diarisation vit DANS le dépôt (donc dans l'image) : seul le
    # venv et les modèles viennent du volume. C'est ce qui permet de corriger la
    # fusion sans retoucher au montage.
    def diarize_script = Rails.root.join("script/transcription/diarize.py").to_s

    def ffmpeg = ENV.fetch("FFMPEG_PATH", "ffmpeg")

    # Le spike a mesuré 1,13× le temps réel à 3 threads en `nice -n 19`, la prod
    # restant indifférente (load ≤ 3,3). On garde ces valeurs par défaut : elles
    # sont mesurées, pas devinées.
    def threads = ENV.fetch("TRANSCRIPTION_THREADS", "3")
    def niceness = ENV.fetch("TRANSCRIPTION_NICE", "19")
    def language = ENV.fetch("TRANSCRIPTION_LANGUAGE", "fr")

    # Les SEPT éléments de la chaîne, dans l'ordre où le pipeline s'en sert.
    # `sonde:` porte le drapeau inoffensif qui fait démarrer le binaire sans
    # rien produire ; son absence signale un simple fichier de données.
    def elements
      [
        { cle: :ffmpeg, nom: "ffmpeg", chemin: ffmpeg, sonde: %w[-version] },
        { cle: :whisper_cli, nom: "whisper-cli", chemin: whisper_cli, sonde: %w[--help] },
        { cle: :whisper_model, nom: "modèle whisper", chemin: whisper_model },
        { cle: :python, nom: "python sherpa-onnx", chemin: python, sonde: [ "-c", "pass" ] },
        { cle: :segmentation_model, nom: "modèle segmentation", chemin: segmentation_model },
        { cle: :embedding_model, nom: "modèle empreintes", chemin: embedding_model },
        { cle: :diarize_script, nom: "script de diarisation", chemin: diarize_script }
      ]
    end

    # L'ÉTAT des sept éléments : présent / démarre / pourquoi pas. C'est la
    # source unique — `missing` et `available?` s'en déduisent, et le
    # diagnostic l'affiche tel quel.
    #
    # Mémorisé, parce qu'une sonde ne doit pas coûter une réunion : le mémo est
    # indexé sur les CHEMINS (les changer le périme) et une chaîne en panne se
    # re-sonde après `retry_after`.
    def report
      GARDE.synchronize do
        @rapport = nil if @signature != signature || perime?
        @signature = signature
        @rapport ||= sonder_tout
      end
    end

    # Ce qui MANQUE, nommément — la liste part dans `error_detail` pour qu'un
    # diagnostic en prod ne demande pas de fouiller les logs. Un élément absent
    # garde exactement le libellé d'avant #1082 ; un élément PRÉSENT qui ne
    # démarre pas porte en plus la raison, et ne se confond donc pas avec lui.
    def missing
      report.reject { |e| e[:demarre] }
            .map { |e| [ "#{e[:nom]} (#{e[:chemin]})", e[:message] ].compact.join(" : ") }
    end

    def available? = missing.empty?

    # Le rapport en clair, sans base ni SSH : `bin/rails transcription:diagnostic`
    # (ou `Transcription::Chain.diagnostic` dans une console). C'est ce qui
    # manquait le 2026-09-03 pour répondre en trente secondes.
    def diagnostic
      report.map do |e|
        etat = if !e[:present]
                 "ABSENT"
        elsif e[:demarre]
                 "ok"
        else
                 "NE DÉMARRE PAS"
        end
        [ format("%-22s %-14s %s", e[:nom], etat, e[:chemin]), e[:message] && "    ↳ #{e[:message]}" ].compact
      end.flatten.join("\n")
    end

    # Repartir de zéro : les tests, et une console qui vient de corriger un
    # montage sans vouloir attendre `retry_after`.
    def oublier!
      GARDE.synchronize { @rapport = nil }
    end

    # Un chemin absolu doit être exécutable ; un nom nu se cherche dans le PATH
    # (c'est le cas de `ffmpeg`).
    def executable?(chemin)
      return File.executable?(chemin) if chemin.to_s.include?(File::SEPARATOR)

      ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)
         .any? { |dossier| File.executable?(File.join(dossier, chemin)) }
    end

    # ── Interne ────────────────────────────────────────────────────────────────

    def signature = elements.map { |e| e[:chemin] }

    def perime?
      return false if @rapport.nil? || @rapport.all? { |e| e[:demarre] }

      Process.clock_gettime(Process::CLOCK_MONOTONIC) - @sonde_a.to_f > retry_after
    end

    def sonder_tout
      @sonde_a = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      elements.map { |element| etat(element) }
    end

    def etat(element)
      present = element[:sonde] ? executable?(element[:chemin]) : File.file?(element[:chemin])
      return element.merge(present: false, demarre: false, message: nil) unless present
      return element.merge(present: true, demarre: true, message: nil) unless element[:sonde]

      demarre, message = lancer([ element[:chemin], *element[:sonde] ])
      element.merge(present: true, demarre: demarre, message: message)
    end

    # Lance une commande et rend `[démarre?, raison]`. Le processus part dans
    # SON groupe : un binaire qui se relance en enfant meurt avec lui quand le
    # délai coupe. La sortie est lue en continu — sans quoi un `--help` bavard
    # remplirait le tuyau et se bloquerait tout seul.
    def lancer(commande)
      lecture, ecriture = IO.pipe
      pid = Process.spawn(*commande, out: File::NULL, err: ecriture, pgroup: true)
      ecriture.close
      moisson = Thread.new { lecture.read.to_s }

      statut = attendre(pid)
      unless statut
        tuer(pid)
        moisson.kill
        lecture.close
        return [ false, "présent mais n'a pas répondu en #{probe_timeout.round} s" ]
      end

      sortie = moisson.value
      lecture.close
      return [ true, nil ] if statut.success?

      [ false, "présent mais ne démarre pas (code #{statut.exitstatus}) : #{premiere_ligne(sortie)}" ]
    rescue Errno::ENOENT, Errno::EACCES, Errno::ENOEXEC => e
      [ false, "présent mais ne démarre pas : #{e.message}" ]
    end

    def attendre(pid)
      fin = Process.clock_gettime(Process::CLOCK_MONOTONIC) + probe_timeout
      loop do
        _, statut = Process.waitpid2(pid, Process::WNOHANG)
        return statut if statut
        return nil if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= fin

        sleep 0.02
      end
    end

    def tuer(pid)
      Process.kill("KILL", -Process.getpgid(pid))
      Process.waitpid(pid)
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end

    # Le message de l'éditeur de liens tient sur une ligne et c'est CELLE-LÀ
    # qui nomme la bibliothèque manquante ; le reste est du bruit d'usage.
    def premiere_ligne(sortie)
      sortie.to_s.lines.map(&:strip).find(&:present?)&.truncate(200) || "aucun message"
    end
  end
end
