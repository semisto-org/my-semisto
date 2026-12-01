module Transcription
  # #1111 (ISC-1026) — LE RECOUSAGE des voix d'une tranche à l'autre.
  #
  # Diariser par tranches a un prix que l'on ne peut pas escamoter : les
  # étiquettes sont LOCALES à leur tranche — `speaker_0` de la tranche 3 n'est
  # pas `speaker_0` de la tranche 5. La seule chose qui rende deux voix
  # comparables d'une tranche à l'autre est leur empreinte, que `diarize.py`
  # rend déjà normalisée (moyenne pondérée des tours ≥ 1,5 s). Chaque voix
  # locale rejoint donc la voix globale dont l'empreinte est la plus proche
  # (cosinus ≥ seuil), ou en ouvre une nouvelle.
  #
  # L'empreinte globale s'AFFINE à chaque tranche : moyenne pondérée par la
  # durée de parole, renormalisée — une voix entendue sept fois est mieux
  # connue qu'une voix entendue une fois, et c'est cette empreinte-là qui part
  # dans `VoicePrint` pour les réunions suivantes.
  #
  # Une voix locale SANS empreinte (aucun de ses tours n'atteint la durée
  # minimale) ne peut se recoudre à rien : ses tours gardent une étiquette
  # propre à leur tranche (`speaker_2_t3`), que `Consolidation` rattache
  # ensuite à leur voisin dans le temps plutôt que de les attribuer au hasard.
  #
  # Fonction PURE, sans binaire ni base.
  module Stitching
    module_function

    # slices : [{ "index" => 0, "turns" => [{start, end, speaker}], "embeddings" => { label => [floats] } }, …]
    #   — les temps sont déjà ABSOLUS (décalés par le pipeline à la persistance).
    # threshold : cosinus minimal pour tenir deux voix pour une seule.
    # → { "turns" => [tours aux étiquettes globales], "embeddings" => { "speaker_N" => vecteur } }
    def call(slices:, threshold:)
      voix = []
      tours = []

      Array(slices).each_with_index do |slice, k|
        index = slice["index"] || k
        durees = Hash.new(0.0)
        Array(slice["turns"]).each { |t| durees[t["speaker"]] += t["end"].to_f - t["start"].to_f }

        # La voix locale la plus bavarde d'abord : c'est elle qui ancre le
        # mieux une voix globale, et les suivantes se comparent à un état déjà
        # enrichi.
        correspondance = {}
        Hash(slice["embeddings"]).sort_by { |label, _| -durees[label] }.each do |label, vecteur|
          globale, score = plus_proche(voix, vecteur)
          if globale && score >= threshold
            affiner(globale, vecteur, durees[label])
          else
            globale = { "label" => "speaker_#{voix.size}", "vector" => normaliser(vecteur), "weight" => durees[label] }
            voix << globale
          end
          correspondance[label] = globale["label"]
        end

        Array(slice["turns"]).each do |t|
          tours << t.merge("speaker" => correspondance.fetch(t["speaker"]) { orphan_label(t["speaker"], index) })
        end
      end

      { "turns" => tours.sort_by { |t| [ t["start"].to_f, t["end"].to_f ] },
        "embeddings" => voix.to_h { |v| [ v["label"], v["vector"] ] } }
    end

    # L'étiquette d'une voix locale sans empreinte : la sienne, suffixée de sa
    # tranche — unique dans tout le fichier, et lisible dans un relevé.
    def orphan_label(label, index) = "#{label}_t#{index}"

    def plus_proche(voix, vecteur)
      return [ nil, -1.0 ] if voix.empty?

      meilleur = voix.max_by { |v| VoicePrint.cosine(v["vector"], vecteur) }
      [ meilleur, VoicePrint.cosine(meilleur["vector"], vecteur) ]
    end

    # Moyenne pondérée par la durée, renormalisée. Un poids nul (voix sans
    # tour, ce que le script ne produit pas) compte pour une seconde plutôt
    # que de faire disparaître son apport.
    def affiner(globale, vecteur, poids)
      poids = poids.positive? ? poids : 1.0
      vecteur = normaliser(vecteur)
      ancien = globale["vector"]
      total = globale["weight"] + poids
      mixte = ancien.each_with_index.map { |x, i| (x * globale["weight"] + vecteur[i].to_f * poids) / total }
      globale["vector"] = normaliser(mixte)
      globale["weight"] = total
    end

    def normaliser(vecteur)
      v = Array(vecteur).map(&:to_f)
      norme = Math.sqrt(v.sum { |x| x * x })
      norme.zero? ? v : v.map { |x| x / norme }
    end
  end
end
