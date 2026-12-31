# T8 Réunions (ISC-815/831/835, #997) — le COMPTE RENDU : ce qu'on demande à
# Nova, et comment on lit ce qu'elle rend.
#
# TROIS livrables en UN SEUL appel, parce qu'ils se lisent dans la même matière
# et qu'un second appel la relirait pour rien : le compte rendu au gabarit, le
# RÉSUMÉ NARRATIF qui servira « La dernière fois » à la réunion suivante
# (ISC-1091, #1173), et les engagements pris qui ne figurent pas au relevé (les
# « actions oubliées »).
#
# ── LE PROTOCOLE DE RÉPONSE ─────────────────────────────────────────────────
# Deux sections nommées, pas du JSON. Le compte rendu est un long texte en
# markdown, avec des guillemets, des apostrophes et des retours à la ligne :
# glissé dans une chaîne JSON, il ne tient qu'à l'échappement du modèle, et un
# seul caractère mal échappé perd TOUT le travail. Des séparateurs de section se
# lisent avec deux `split`, ne peuvent pas « presque marcher », et dégradent
# proprement : sans marqueur, la réponse entière est prise pour le compte rendu.
module MeetingMinutes
  MINUTES_MARKER = "=== COMPTE RENDU ===".freeze
  # ISC-1091 (#1173) — LE RÉSUMÉ NARRATIF, troisième livrable du MÊME appel.
  # Il sert « La dernière fois » à la réunion SUIVANTE, et il se fabrique ici
  # parce que c'est ici qu'on a lu la matière : un second appel la relirait pour
  # rien, et un résumé calculé ailleurs divergerait du compte rendu.
  SUMMARY_MARKER = "=== RÉSUMÉ ===".freeze
  OMISSIONS_MARKER = "=== ACTIONS OUBLIÉES ===".freeze

  # Ce qu'on demande au résumé, en caractères. Michael, 2026-09-09 : « un résumé
  # un peu plus long, en un ou deux paragraphes, qui nous expliquent ce qui s'est
  # passé à la réunion précédente ».
  MIN_SUMMARY = 400
  MAX_SUMMARY = 900

  # Le plan par DÉFAUT, appliqué quand le hub n'a écrit aucun gabarit. Il vient
  # du mockup Après (« L'essentiel », « Décisions », « Par sujet ») : sans lui,
  # un hub tout neuf recevrait un compte rendu de forme différente à chaque
  # réunion — exactement ce que le gabarit sert à empêcher.
  DEFAULT_TEMPLATE = <<~PLAN.freeze
    ## L'essentiel
    Trois à cinq puces : ce qu'il faut retenir de la réunion, chacune compréhensible seule.

    ## Décisions
    Une puce par décision effectivement prise. Aucune décision inventée ; si rien n'a été décidé, écris « Aucune décision formelle. »

    ## Par sujet
    Un paragraphe par point de l'ordre du jour réellement abordé, titré « Titre du point (Porteur) ».
  PLAN

  INSTRUCTIONS = <<~SYS.freeze
    Tu rédiges le COMPTE RENDU d'une réunion de l'association, à partir de la matière ci-dessous
    et d'elle seule. Règles :
    — n'invente RIEN : pas un chiffre, pas une décision, pas un nom qui ne soit dans la matière ;
      les « Décisions consignées en séance » vont TOUTES, telles quelles, dans la section des décisions ;
    — quand la matière est muette sur une section du gabarit, dis-le en une phrase plutôt que de broder ;
    — écris en français, au présent, dans un style sobre et factuel ; tutoie si tu t'adresses au lecteur ;
    — markdown léger seulement : « ## » pour les sections, « - » pour les puces, des paragraphes ;
    — pas de préambule, pas de conclusion, pas de « voici le compte rendu ».
  SYS

  # ISC-1068 (#1169) — quand un scribe a documenté les points, la matière porte
  # une section « Notes prises par point d'ordre du jour ». On le DIT à Nova
  # plutôt que d'espérer qu'elle le remarque : c'est la structure la plus fiable
  # dont elle dispose, et c'est ce que Michael attend d'un compte rendu issu de
  # notes de séance plutôt que d'une transcription. Le gabarit du hub continue
  # de gouverner la FORME (D4/ISC-835) : cette consigne dit dans quel ordre lire
  # la matière, pas comment présenter le résultat.
  FOLLOW_AGENDA = <<~ODJ.freeze

    (Des notes ont été prises POINT PAR POINT pendant la séance : elles font foi.
    Suis l'ordre du jour, traite les points dans leur ordre, et n'écris sur un point
    que ce que sa note — ou le reste de la matière — dit réellement.)
  ODJ

  # ── La demande ─────────────────────────────────────────────────────────────

  def self.prompt(material, template)
    <<~PROMPT
      #{INSTRUCTIONS}

      # Gabarit à suivre (structure constante, imposée par l'équipe)
      #{template.presence || DEFAULT_TEMPLATE}

      # Matière de la réunion
      #{material}
      #{material.transcript? ? '' : "\n(Aucune transcription : rédige à partir des notes, de l'ordre du jour, du relevé d'actions et du fil.)\n"}#{material.point_notes? ? FOLLOW_AGENDA : ''}
      # Ce que tu rends, exactement dans cette forme

      #{MINUTES_MARKER}
      (le compte rendu en markdown, suivant le gabarit)

      #{SUMMARY_MARKER}
      (UN OU DEUX PARAGRAPHES de prose continue, #{MIN_SUMMARY} à #{MAX_SUMMARY} caractères, qui RACONTENT
      ce qui s'est passé à cette réunion à quelqu'un qui la relira dans trois mois : les sujets
      abordés, les décisions prises, ce qui reste en suspens. Pas de titre, pas de puce, pas de
      markdown — du texte suivi. N'invente rien qui ne soit déjà dans le compte rendu ci-dessus.)

      #{OMISSIONS_MARKER}
      (une ligne par engagement pris pendant la réunion qui ne figure PAS dans le relevé d'actions
      ci-dessus, sous la forme « engagement | phrase de la matière qui le prouve ». Sois exigeante :
      une intention vague n'est pas un engagement. Si tu n'en vois aucun, écris « aucune ».)
    PROMPT
  end

  # LE RÉSUMÉ SEUL, à partir d'un compte rendu DÉJÀ ÉCRIT (ISC-1091) — le geste
  # « Regénérer le résumé ». La matière de la réunion n'est pas relue : on résume
  # ce qui est écrit, précisément parce que ce compte rendu-là peut être celui
  # d'un humain, et que c'est LUI qui fait foi. La réponse porte le même marqueur
  # que la rédaction complète : un seul `parse_summary` pour les deux chemins.
  def self.summary_prompt(minutes_text)
    <<~PROMPT
      Tu résumes le compte rendu d'une réunion de l'association, à partir de lui et de lui seul.
      N'invente RIEN. Écris en français, au présent, dans un style sobre et factuel.

      # Le compte rendu
      #{minutes_text}

      # Ce que tu rends, exactement dans cette forme

      #{SUMMARY_MARKER}
      (UN OU DEUX PARAGRAPHES de prose continue, #{MIN_SUMMARY} à #{MAX_SUMMARY} caractères, qui RACONTENT
      ce qui s'est passé à cette réunion à quelqu'un qui la relira dans trois mois : les sujets
      abordés, les décisions prises, ce qui reste en suspens. Pas de titre, pas de puce, pas de
      markdown — du texte suivi.)
    PROMPT
  end

  # ── La réponse ─────────────────────────────────────────────────────────────

  # Le compte rendu en markdown. Sans marqueur, la réponse ENTIÈRE en tient
  # lieu : un modèle qui oublie l'entête a quand même fait le travail, et
  # jeter sa copie pour un séparateur manquant serait absurde.
  def self.parse_minutes(reply)
    text = reply.to_s.strip
    body = text.include?(MINUTES_MARKER) ? text.split(MINUTES_MARKER, 2).last : text
    body.split(SUMMARY_MARKER, 2).first.to_s.split(OMISSIONS_MARKER, 2).first.to_s.strip
  end

  # LE RÉSUMÉ NARRATIF (ISC-1091). Vide quand le marqueur n'est pas là : à la
  # différence du compte rendu, on ne prend PAS la réponse entière en repli —
  # `MeetingRecap` a le sien, déterministe, et un « résumé » qui serait en fait le
  # compte rendu complet remplirait l'encart de ce qu'il devait justement éviter.
  # Le markdown éventuel est rendu inoffensif (dièses et puces de tête retirés) :
  # ce champ est lu en TEXTE, jamais converti en HTML.
  def self.parse_summary(reply)
    text = reply.to_s
    return "" unless text.include?(SUMMARY_MARKER)

    raw = text.split(SUMMARY_MARKER, 2).last.to_s.split(OMISSIONS_MARKER, 2).first.to_s
    raw.lines.map { |row| row.sub(/\A\s*[-*#]+\s*/, "").rstrip }
        .join("\n").strip.truncate(MAX_SUMMARY, separator: " ")
  end

  # Le markdown de Nova, rendu en HTML pour ActionText.
  #
  # ── POURQUOI UNE NORMALISATION AVANT `NovaHtml` ─────────────────────────────
  # `NovaHtml` découpe sur les LIGNES VIDES et ne reconnaît un titre que s'il
  # est seul dans son bloc. Or un modèle écrit très naturellement
  #
  #     ## L'essentiel
  #     - Le cursus tient sa promesse.
  #
  # sans ligne vide entre les deux — et tout le bloc repartait alors en un seul
  # `<p>` avec les dièses et les tirets VISIBLES dans le compte rendu. Mesuré
  # au banc. On isole donc chaque titre dans son propre bloc avant de convertir :
  # c'est une correction de FORME, elle ne touche pas au texte.
  def self.to_html(markdown)
    isolated = markdown.to_s.gsub(/^(\#{1,3} +.+)$/, "\n\\1\n")
    NovaHtml.format(isolated)
  end

  # Les oublis : « engagement | citation ». Défendu comme le JSON de Planto —
  # une ligne sans texte, une puce vide ou un « aucune » ne remplissent pas la
  # file de suggestions avec du bruit.
  def self.parse_omissions(reply)
    text = reply.to_s
    return [] unless text.include?(OMISSIONS_MARKER)

    text.split(OMISSIONS_MARKER, 2).last.to_s.lines.filter_map do |row|
      body, quote = row.sub(/\A\s*[-*]\s*/, "").split("|", 2).map { |p| p.to_s.strip }
      next if body.blank? || body.length < 4
      next if body.downcase.delete(".").strip.in?([ "aucune", "aucun", "rien" ])

      { body: body, quote: quote.presence }
    end
  end
end
