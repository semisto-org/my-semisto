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
      voice = []
      tours = []

      Array(slices).each_with_index do |slice, k|
        index = slice["index"] || k
        durations = Hash.new(0.0)
        Array(slice["turns"]).each { |t| durations[t["speaker"]] += t["end"].to_f - t["start"].to_f }

        # La voix locale la plus bavarde d'abord : c'est elle qui ancre le
        # mieux une voix globale, et les suivantes se comparent à un état déjà
        # enrichi.
        match = {}
        Hash(slice["embeddings"]).sort_by { |label, _| -durations[label] }.each do |label, vector|
          global, score = plus_proche(voice, vector)
          if global && score >= threshold
            affiner(global, vector, durations[label])
          else
            global = { "label" => "speaker_#{voice.size}", "vector" => normaliser(vector), "weight" => durations[label] }
            voice << global
          end
          match[label] = global["label"]
        end

        Array(slice["turns"]).each do |t|
          tours << t.merge("speaker" => match.fetch(t["speaker"]) { orphan_label(t["speaker"], index) })
        end
      end

      { "turns" => tours.sort_by { |t| [ t["start"].to_f, t["end"].to_f ] },
        "embeddings" => voice.to_h { |v| [ v["label"], v["vector"] ] } }
    end

    # L'étiquette d'une voix locale sans empreinte : la sienne, suffixée de sa
    # tranche — unique dans tout le fichier, et lisible dans un relevé.
    def orphan_label(label, index) = "#{label}_t#{index}"

    def plus_proche(voice, vector)
      return [ nil, -1.0 ] if voice.empty?

      best = voice.max_by { |v| VoicePrint.cosine(v["vector"], vector) }
      [ best, VoicePrint.cosine(best["vector"], vector) ]
    end

    # Moyenne pondérée par la durée, renormalisée. Un poids nul (voix sans
    # tour, ce que le script ne produit pas) compte pour une seconde plutôt
    # que de faire disparaître son apport.
    def affiner(global, vector, weight)
      weight = weight.positive? ? weight : 1.0
      vector = normaliser(vector)
      former = global["vector"]
      total = global["weight"] + weight
      mixed = former.each_with_index.map { |x, i| (x * global["weight"] + vector[i].to_f * weight) / total }
      global["vector"] = normaliser(mixed)
      global["weight"] = total
    end

    def normaliser(vector)
      v = Array(vector).map(&:to_f)
      standard = Math.sqrt(v.sum { |x| x * x })
      standard.zero? ? v : v.map { |x| x / standard }
    end
  end
end
