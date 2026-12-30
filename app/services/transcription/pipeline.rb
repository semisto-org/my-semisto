require "open3"
require "tmpdir"

module Transcription
  # T7 Réunions (ISC-816, #997) — LE PIPELINE : l'audio déposé devient un
  # transcript exploitable, en étapes SÉQUENTIELLES, exactement celles que le
  # spike ISC-809 a mesurées.
  #
  #   1. ffmpeg      → WAV 16 kHz mono (whisper.cpp et sherpa-onnx n'acceptent
  #                    que ça ; un .m4a de téléphone ne se donne pas tel quel)
  #   2. plan        → le WAV est découpé en TRANCHES calées sur des silences
  #                    (`Slicing`, #1111) ; le plan est persisté avec le transcript
  #   3. par tranche : ffmpeg extrait la tranche
  #                    whisper-cli → segments horodatés (large-v3-turbo q5_0, FR)
  #                    sherpa-onnx → tours de parole + une empreinte par voix
  #                    … et la tranche est persistée (`work`), donc acquise
  #   4. assemblage  → les voix se recousent d'une tranche à l'autre
  #                    (`Stitching`), les miettes se replient et les fragments
  #                    rejoignent leur voisin (`Consolidation`), puis la fusion
  #                    (`Merge`) rend `{speaker, text}`, la forme unique
  #
  # ── Pourquoi des tranches (#1111) ────────────────────────────────────────────
  # La diarisation de 1 h 36 a demandé 9,2 Go et le noyau l'a tuée sur une
  # machine de 11 Go (dmesg, 2026-09-03) : sa mémoire grimpe avec le carré de
  # la durée. Par tranches d'un quart d'heure, elle plafonne — et c'est le SEUL
  # moyen pour qu'une journée d'équipe de 5 h 30 passe. Le pipeline ne donne
  # jamais plus d'une tranche à Python, n'en garde jamais plus d'une extraite
  # sur le disque, et persiste chaque tranche terminée : un job relancé après
  # un redéploiement reprend à la première tranche manquante (ISC-1029) au lieu
  # de rejouer cinq heures de calcul.
  #
  # Tout part en `nice -n 19` : le spike a montré que la prod y reste
  # indifférente (load ≤ 3,3 pendant les benchs). Rien n'est parallélisé — le
  # job est seul en queue (concurrence 1, `TranscriptionJob`).
  #
  # Chaque échec est NOMMÉ (`Failure` porte un code) : l'écran traduit ce code
  # en une phrase, jamais une trace nue.
  class Pipeline
    class Failure < StandardError
      attr_reader :code

      def initialize(code, message = nil)
        @code = code.to_s
        super(message || code.to_s)
      end
    end

    def initialize(transcript)
      @transcript = transcript
    end

    def call
      raise Failure.new(:no_audio, "aucun audio attaché") unless @transcript.audio.attached?

      start = maintenant
      @secondes_tranches = 0
      @transcript.start_processing!

      Dir.mktmpdir("transcription") do |folder|
        source = telecharger(folder)
        wav = convertir(source, folder)
        plan = @transcript.slice_plan.presence || planifier!(wav)
        plan.each do |tranche|
          next if @transcript.slice_done?(tranche["index"])

          traiter(tranche, wav, folder)
        end
        assembler!(plan, start)
      end
      @transcript
    end

    private

    def telecharger(folder)
      path = File.join(folder, "source#{File.extname(@transcript.audio.filename.to_s)}")
      File.binwrite(path, @transcript.audio.download)
      path
    end

    # 16 kHz mono, 16 bits signés : la seule entrée que whisper.cpp et
    # sherpa-onnx acceptent tous les deux.
    def convertir(source, folder)
      wav = File.join(folder, "audio.wav")
      executer([ Chain.ffmpeg, "-y", "-i", source, "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le", wav ],
               code: :ffmpeg_failed)
      raise Failure.new(:ffmpeg_failed, "WAV vide") unless File.size?(wav)

      wav
    end

    # ── Le plan de coupe (#1111) ─────────────────────────────────────────────
    # Calculé UNE fois par audio et persisté avec le transcript : un job
    # relancé retrouve les mêmes bornes, donc les mêmes tranches acquises.
    def planifier!(wav)
      duration = duree_de(wav)
      raise Failure.new(:ffmpeg_failed, "WAV sans durée") unless duration.positive?

      silences = Slicing.silences_from(detecter_silences(wav))
      plan = Slicing.plan(duration: duration, silences: silences,
                          target: Chain.slice_seconds, window: Chain.slice_window_seconds)
      @transcript.plan_slices!(plan, duration_seconds: duration.round)
      plan
    end

    # Les silences, relevés par ffmpeg sur stderr — un passage sur le fichier
    # entier, sans rien décoder de lourd.
    def detecter_silences(wav)
      filter = format("silencedetect=noise=%sdB:d=%s", Chain.silence_noise_db, Chain.silence_seconds)
      _, error = executer2([ Chain.ffmpeg, "-nostats", "-i", wav, "-af", filter, "-f", "null", "-" ],
                            code: :ffmpeg_failed)
      error
    end

    # La durée d'un WAV que NOUS avons produit (PCM 16 bits, mono, 16 kHz) se
    # lit dans son en-tête, sans lancer un binaire de plus : la taille du bloc
    # `data` divisée par le débit. Un fichier tronqué rend ce qu'il contient.
    def duree_de(wav)
      File.open(wav, "rb") do |f|
        header = f.read(12).to_s
        return 0.0 unless header[0, 4] == "RIFF" && header[8, 4] == "WAVE"

        debit = nil
        while (block = f.read(8)) && block.bytesize == 8
          name, size = block.unpack("a4V")
          if name == "fmt "
            fmt = f.read(size)
            _, channels, frequency, _, _, bits = fmt.unpack("vvVVvv")
            debit = channels * frequency * (bits / 8)
          elsif name == "data"
            actual = [ size, File.size(wav) - f.pos ].min
            return debit.to_i.positive? ? actual.to_f / debit : 0.0
          else
            f.seek(size + (size.odd? ? 1 : 0), IO::SEEK_CUR)
          end
        end
      end
      0.0
    end

    # ── Une tranche (#1111) ──────────────────────────────────────────────────
    # Extraite, transcrite, diarisée, PERSISTÉE — puis effacée du disque. Les
    # temps sont ramenés à l'absolu ici, à la persistance, pour que tout ce qui
    # suit (recousage, fusion, écran) ignore qu'il y a eu des tranches.
    def traiter(tranche, wav, folder)
      top = maintenant
      offset = tranche["start"].to_f
      path = extraire(wav, tranche, folder)
      segments = transcrire(path, folder, tranche["index"]).map { |s| decaler(s, offset) }
      diarisation = diariser(path)
      tours = Array(diarisation["turns"]).map { |t| decaler(t, offset) }
      seconds = (maintenant - top).round
      @secondes_tranches += seconds
      @transcript.slice_done!(tranche["index"], segments: segments, turns: tours,
                              embeddings: diarisation["embeddings"] || {}, seconds: seconds)
    ensure
      File.delete(path) if path && File.exist?(path)
    end

    def extraire(wav, tranche, folder)
      path = File.join(folder, "tranche-#{tranche['index']}.wav")
      executer([ Chain.ffmpeg, "-y", "-i", wav, "-ss", tranche["start"].to_s,
                 "-t", (tranche["end"].to_f - tranche["start"].to_f).to_s, "-c:a", "pcm_s16le", path ],
               code: :ffmpeg_failed)
      raise Failure.new(:ffmpeg_failed, "tranche #{tranche['index']} vide") unless File.size?(path)

      path
    end

    def decaler(item, offset)
      item.merge("start" => item["start"].to_f + offset, "end" => item["end"].to_f + offset)
    end

    # whisper-cli écrit `<prefixe>.json` à côté ; `-oj` seul écrirait sur
    # l'entrée, ce qui rend le nettoyage du tmpdir hasardeux.
    def transcrire(wav, folder, index)
      prefix = File.join(folder, "transcript-#{index}")
      executer([ Chain.whisper_cli, "-t", Chain.threads, "-l", Chain.language,
                 "-m", Chain.whisper_model, "-f", wav, "-oj", "-of", prefix ],
               code: :whisper_failed)
      raw = lire_json("#{prefix}.json", :whisper_failed)
      Array(raw["transcription"]).map do |segment|
        offsets = segment["offsets"] || {}
        { "start" => offsets["from"].to_f / 1000, "end" => offsets["to"].to_f / 1000,
          "text" => segment["text"].to_s }
      end
    ensure
      File.delete("#{prefix}.json") if prefix && File.exist?("#{prefix}.json")
    end

    # Le script vit dans le dépôt, le venv et les modèles dans le volume : la
    # fusion peut être corrigée sans retoucher au montage. Il ne reçoit JAMAIS
    # qu'une tranche (#1111) — c'est ce qui tient le plafond mémoire.
    def diariser(wav)
      output = executer([ Chain.python, Chain.diarize_script,
                          "--wav", wav,
                          "--segmentation", Chain.segmentation_model,
                          "--embedding", Chain.embedding_model,
                          "--threads", Chain.threads,
                          "--cluster-threshold", Chain.cluster_threshold,
                          "--num-speakers", Chain.num_speakers,
                          "--min-embedding-seconds", Chain.min_embedding_seconds ],
                        code: :diarization_failed)
      JSON.parse(output)
    rescue JSON::ParserError => e
      raise Failure.new(:diarization_failed, e.message)
    end

    # ── L'assemblage (#1111) ─────────────────────────────────────────────────
    # Recousage des voix entre tranches, repli des miettes, rattachement des
    # fragments, renumérotation, puis la fusion avec les segments de whisper.
    # `processing_seconds` additionne les tranches de TOUS les runs (une
    # reprise après redéploiement ne remet pas le compteur à zéro) et le
    # temps hors tranche de celui-ci.
    def assembler!(plan, start)
      tranches = @transcript.slices_in_order
      recousu = Stitching.call(slices: tranches, threshold: Chain.stitch_threshold)
      consolidated = Consolidation.renumber(
        Consolidation.call(turns: recousu["turns"], embeddings: recousu["embeddings"],
                           negligible_share: Chain.negligible_share)
      )
      segments = tranches.flat_map { |t| Array(t["segments"]) }
      rows = Merge.call(segments: segments, turns: consolidated["turns"])
      outside_tranche = (maintenant - start).round - @secondes_tranches
      @transcript.mark_ready!(
        lines: rows,
        embeddings: consolidated["embeddings"],
        duration_seconds: plan.last["end"].to_f.round,
        processing_seconds: @transcript.slices_seconds + [ outside_tranche, 0 ].max
      )
    end

    def lire_json(path, code)
      raise Failure.new(code, "sortie absente : #{path}") unless File.file?(path)

      JSON.parse(File.read(path))
    rescue JSON::ParserError => e
      raise Failure.new(code, e.message)
    end

    def maintenant = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    # Tout shell-out passe ici : `nice -n 19`, pas de shell (tableau d'argv,
    # donc aucune injection possible par un nom de fichier), et un code d'échec
    # nommé plutôt qu'une trace.
    def executer(command, code:)
      executer2(command, code: code).first
    end

    def executer2(command, code:)
      output, error, status = Open3.capture3("nice", "-n", Chain.niceness, *command.map(&:to_s))
      raise Failure.new(code, error.to_s.truncate(500)) unless status.success?

      [ output, error ]
    rescue Errno::ENOENT => e
      raise Failure.new(code, e.message)
    end
  end
end
