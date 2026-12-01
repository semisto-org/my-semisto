module Transcription
  # #1111 (ISC-1027, ISC-1028) — LA CONSOLIDATION : de « toutes les voix que la
  # machine a distinguées » à « les voix qui parlent vraiment ».
  #
  # Relevé de la réunion du 03/09 (1 h 36, trois personnes), diarisée en sept
  # tranches puis recousue : ONZE voix. Trois vraies — 46 / 31 / 22 % de la
  # parole — et huit miettes de bord de tranche pesant chacune 0,0 à 0,2 %. Plus
  # 101 fragments de moins de 1,5 s, trop courts pour porter une empreinte,
  # étiquetés `speaker_N_tK`. Sans les deux gestes ci-dessous, l'écran demande
  # d'attribuer onze voix pour trois personnes ; avec, il en propose trois. Ces
  # gestes ont été faits À LA MAIN cette nuit-là ; ils sont ici pour ne plus
  # jamais l'être.
  #
  #   1. LE REPLI DES MIETTES (ISC-1027) — une voix qui a une empreinte mais pèse
  #      moins qu'une part nommée de la parole est repliée sur la voix RÉELLE
  #      dont l'empreinte est la plus proche (cosinus). Dans le relevé, les huit
  #      miettes sont allées à leur voisine à des cosinus de 0,15 à 0,49 — sous
  #      tout seuil de recousage, ce qui est précisément pourquoi elles étaient
  #      restées distinctes.
  #   2. LE RATTACHEMENT DES FRAGMENTS (ISC-1028) — un tour dont la voix n'a PAS
  #      d'empreinte prend la voix du tour réel le plus proche dans le TEMPS. Un
  #      « oui » glissé entre deux phrases de la même personne est presque
  #      toujours d'elle ; à voisins différents, le plus proche l'emporte.
  #
  # Fonction PURE, sans binaire ni base.
  module Consolidation
    module_function

    # turns : tours aux étiquettes globales (orphelins `_tK` compris) ·
    # embeddings : { étiquette globale => vecteur } · negligible_share : part de
    # la parole totale (0..1) sous laquelle une voix est une miette.
    # → { "turns", "embeddings" (voix réelles seulement), "folded" => { miette => voix },
    #     "attached" => nombre de fragments rattachés }
    def call(turns:, embeddings:, negligible_share:)
      turns = Array(turns).map(&:dup)
      embeddings = Hash(embeddings)
      parts = shares(turns)
      candidates = embeddings.keys.select { |l| parts[l].positive? }
      reelles = real_voices(candidates, parts, negligible_share)
      return { "turns" => turns, "embeddings" => embeddings, "folded" => {}, "attached" => 0 } if reelles.empty?

      folded = (candidates - reelles).to_h do |miette|
        [ miette, reelles.max_by { |r| VoicePrint.cosine(embeddings[miette], embeddings[r]) } ]
      end
      turns.each { |t| t["speaker"] = folded.fetch(t["speaker"], t["speaker"]) }

      tries = turns.sort_by { |t| [ t["start"].to_f, t["end"].to_f ] }
      reels = tries.each_index.select { |i| reelles.include?(tries[i]["speaker"]) }
      attached = 0
      tries.each_with_index do |t, i|
        next if reelles.include?(t["speaker"])

        t["speaker"] = voisin(tries, reels, i)
        attached += 1
      end

      { "turns" => tries, "embeddings" => embeddings.slice(*reelles), "folded" => folded, "attached" => attached }
    end

    # Les voix réelles : celles qui portent au moins la part nommée. S'il n'y en
    # a aucune (un fichier de miettes, ce qui ne s'est jamais vu), la plus
    # bavarde fait office de vraie voix plutôt que de tout laisser en l'état.
    def real_voices(candidates, parts, negligible_share)
      total = parts.values.sum
      return [] if candidates.empty? || total <= 0

      reelles = candidates.select { |l| parts[l] / total >= negligible_share }
      reelles.empty? ? [ candidates.max_by { |l| parts[l] } ] : reelles
    end

    def shares(turns)
      turns.each_with_object(Hash.new(0.0)) { |t, h| h[t["speaker"]] += [ t["end"].to_f - t["start"].to_f, 0.0 ].max }
    end

    # Le tour réel le plus proche dans le temps : celui d'avant ou celui d'après,
    # au plus petit écart ; à égalité, celui d'avant (la parole continue plus
    # souvent qu'elle ne change). Un seul côté disponible : lui.
    def voisin(tries, reels, i)
      avant = reels.select { |j| j < i }.last
      apres = reels.find { |j| j > i }
      return tries[apres]["speaker"] if avant.nil?
      return tries[avant]["speaker"] if apres.nil?

      gauche = [ tries[i]["start"].to_f - tries[avant]["end"].to_f, 0.0 ].max
      droite = [ tries[apres]["start"].to_f - tries[i]["end"].to_f, 0.0 ].max
      tries[gauche <= droite ? avant : apres]["speaker"]
    end

    # Les étiquettes finales : `speaker_0`, `speaker_1`… dans l'ordre de
    # première prise de parole — après repli et recousage, les numéros d'origine
    # ont des trous, et une voix qui ouvre la réunion mérite la lettre A.
    def renumber(result)
      ordre = result["turns"].map { |t| t["speaker"] }.uniq
      nouveaux = ordre.each_with_index.to_h { |label, i| [ label, "speaker_#{i}" ] }
      result.merge(
        "turns" => result["turns"].map { |t| t.merge("speaker" => nouveaux.fetch(t["speaker"], t["speaker"])) },
        "embeddings" => result["embeddings"].to_h { |label, v| [ nouveaux.fetch(label, label), v ] }
      )
    end
  end
end
