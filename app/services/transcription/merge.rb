module Transcription
  # T7 Réunions (ISC-816, #997) — LA FUSION : Whisper dit CE QUI est dit et
  # QUAND ; la diarisation dit QUI parle et QUAND. Aucun des deux ne sait ce
  # que sait l'autre, et personne ne les aligne à notre place.
  #
  # La règle est celle du spike : appariement par RECOUVREMENT TEMPOREL — chaque
  # segment de Whisper va au tour de parole avec lequel il se chevauche le plus.
  # Puis les segments consécutifs d'une même voix se recollent en UNE réplique :
  # c'est la forme que le mockup affiche, et c'est aussi le format `{speaker,
  # text}` que le dépôt manuel accepte — une seule forme dans toute la tranche.
  #
  # Fonction PURE, sans binaire ni base : c'est ici que se prouve la logique
  # d'assemblage, sans jamais lancer whisper ni sherpa-onnx.
  module Merge
    # Sans aucun tour de parole (diarisation muette, un seul locuteur), tout
    # revient à une voix unique plutôt qu'à un transcript sans locuteur : un
    # transcript dont personne ne parle ne s'attribue pas.
    SOLO_LABEL = "speaker_0".freeze

    module_function

    # segments : [{ "start" => f, "end" => f, "text" => "…" }] (whisper -oj)
    # turns    : [{ "start" => f, "end" => f, "speaker" => "…" }] (diarisation)
    # → [{ "speaker" => "…", "text" => "…", "start" => f, "end" => f }]
    def call(segments:, turns:)
      attribues = Array(segments).filter_map do |segment|
        texte = segment["text"].to_s.strip
        next if texte.blank?

        { "speaker" => locuteur_de(segment, turns), "text" => texte,
          "start" => segment["start"].to_f, "end" => segment["end"].to_f }
      end
      recoller(attribues)
    end

    # Le tour de parole qui recouvre LE PLUS ce segment. Aucun recouvrement (un
    # blanc de diarisation, un rire hors tour) → le tour le plus proche dans le
    # temps, jamais « inconnu » : une réplique orpheline ne s'attribue pas.
    def locuteur_de(segment, turns)
      tours = Array(turns)
      return SOLO_LABEL if tours.empty?

      debut = segment["start"].to_f
      fin = segment["end"].to_f
      meilleur = tours.max_by { |tour| recouvrement(debut, fin, tour) }
      return meilleur["speaker"].to_s if recouvrement(debut, fin, meilleur).positive?

      tours.min_by { |tour| [ (tour["start"].to_f - debut).abs, (tour["end"].to_f - fin).abs ].min }["speaker"].to_s
    end

    def recouvrement(debut, fin, tour)
      [ [ fin, tour["end"].to_f ].min - [ debut, tour["start"].to_f ].max, 0.0 ].max
    end

    # Recolle les répliques consécutives d'une même voix — une réplique par
    # prise de parole, pas une par segment de dix secondes.
    def recoller(lignes)
      lignes.each_with_object([]) do |ligne, sortie|
        precedente = sortie.last
        if precedente && precedente["speaker"] == ligne["speaker"]
          precedente["text"] = "#{precedente['text']} #{ligne['text']}".squish
          precedente["end"] = ligne["end"]
        else
          sortie << ligne.dup
        end
      end
    end
  end
end
