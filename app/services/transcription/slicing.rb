module Transcription
  # #1111 (ISC-1025) — LE PLAN DE COUPE d'un long enregistrement.
  #
  # Pourquoi couper : la diarisation de sherpa-onnx tient une matrice de
  # distances entre TOUS les segments d'un fichier — sa mémoire grimpe avec le
  # carré de la durée. Mesuré en prod : 972 Mo à 5 min, 1,1 Go à 20 min, et
  # 9,2 Go à 1 h 36 — tué par le noyau sur une machine de 11 Go (dmesg,
  # 2026-09-03). Whisper, lui, tient en 910 Mio quelle que soit la durée. Une
  # journée d'équipe (5 h 30) ne passera jamais d'un bloc ; par tranches d'un
  # quart d'heure, elle passe — c'est ce qui a été fait à la main la nuit du
  # 03/09, et c'est ce que ce module rend automatique.
  #
  # Où couper : PAS à heure fixe. Une coupe à 900,000 s tombe au milieu d'un
  # mot et fait chevaucher un tour de parole sur deux tranches. On vise la
  # durée cible, puis on cale la coupe sur le SILENCE le plus long trouvé dans
  # une fenêtre autour de la cible (relevé par `ffmpeg -af silencedetect`). Le
  # plan est donc borné par construction : aucune tranche ne dépasse
  # cible + fenêtre, et c'est cette borne qui tient le plafond mémoire.
  #
  # Fonction PURE, sans binaire ni base — comme `Merge` : c'est ici que se
  # prouve le découpage, sans jamais lancer ffmpeg.
  module Slicing
    module_function

    # duration : durée totale du WAV (s) · silences : [[debut, fin], …] · target :
    # durée visée d'une tranche (s) · window : demi-fenêtre de recherche d'un
    # silence autour de chaque cible (s).
    # → [{ "index" => 0, "start" => 0.0, "end" => 902.4 }, …] — contigu, sans
    #   trou ni recouvrement, du début à la fin du fichier.
    def plan(duration:, target:, window:, silences: [])
      duration = duration.to_f
      target = target.to_f
      raise ArgumentError, "durée de tranche invalide : #{target}" unless target.positive?

      # Une fenêtre plus large que la moitié de la cible pourrait faire reculer
      # une coupe derrière la précédente ; on la borne plutôt que de boucler.
      window = window.to_f.clamp(0.0, target / 2.0)

      cut = []
      position = 0.0
      # Tant que le reste dépasse ce qu'une tranche peut tenir, on coupe ; le
      # reste final (≤ cible + fenêtre) devient la dernière tranche telle
      # quelle — une queue de 5 minutes n'a pas à faire une tranche à elle
      # seule ni à en rallonger une au-delà de la borne.
      while duration - position > target + window
        the_target = position + target
        cut << (silence_pour(silences, the_target, window) || the_target)
        position = cut.last
      end

      [ 0.0, *cut, duration ].each_cons(2).with_index.map do |(start, finish), index|
        { "index" => index, "start" => start, "end" => finish }
      end
    end

    # Le milieu du silence le plus LONG dont le milieu tombe dans la fenêtre —
    # à durée égale, le plus proche de la cible. Aucun silence dans la fenêtre :
    # nil, et la coupe tombe sur la cible (mieux vaut un mot coupé qu'une
    # tranche hors borne).
    def silence_pour(silences, target, window)
      candidates = Array(silences).map { |s| [ s[0].to_f, s[1].to_f ] }.select do |the_start, the_finish|
        the_finish > the_start && ((the_start + the_finish) / 2.0).between?(target - window, target + window)
      end
      return nil if candidates.empty?

      start, finish = candidates.min_by { |d, f| [ -(f - d), ((d + f) / 2.0 - target).abs ] }
      (start + finish) / 2.0
    end

    # La sortie de `ffmpeg -af silencedetect` (sur stderr), telle quelle :
    #
    #   [silencedetect @ 0x…] silence_start: 897.31
    #   [silencedetect @ 0x…] silence_end: 898.02 | silence_duration: 0.71
    #
    # → [[897.31, 898.02], …]. Un `silence_start` sans `silence_end` (silence
    # qui court jusqu'à la fin du fichier) est ignoré : on ne coupe pas dedans.
    def silences_from(stderr)
      starts = []
      stderr.to_s.each_line.each_with_object([]) do |row, pairs|
        if (m = row.match(/silence_start:\s*(-?\d+(?:\.\d+)?)/))
          starts << m[1].to_f
        elsif (m = row.match(/silence_end:\s*(-?\d+(?:\.\d+)?)/)) && (start = starts.shift)
          pairs << [ start, m[1].to_f ]
        end
      end
    end
  end
end
