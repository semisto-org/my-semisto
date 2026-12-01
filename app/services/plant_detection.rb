# ── #1327 (ISC-1395) — « DÉTECTER LES ESPÈCES SUR CETTE PHOTO » ─────────────
#
# Michael, en visio : « imaginons que tu prends plein de photos de plein de
# plants sur place, on donne tout ça à Claude, on dit fais-nous ce que tu sais
# quand tu es sûr, et on se retrouve déjà avec un tiers des plantes notées […]
# si après on doit juste confirmer, c'est facile. »
#
# Trois partis pris, et chacun a une raison qu'on peut nommer.
#
# ═══ 1. LA PALETTE EST LE VOCABULAIRE ═══════════════════════════════════════
#
# On ne demande pas « qu'est-ce que tu vois ? », on demande « parmi ces 116
# plantes, lesquelles vois-tu ? ». Le cadrage rend la réponse UTILE — elle
# arrive dans le vocabulaire du plan, donc directement plaçable — et HONNÊTE :
# ce qui n'est pas dans la palette est rendu tel quel, en nom latin libre, avec
# la mention qui va avec. Une détection libre aurait produit « un arbre à
# feuilles caduques » là où le plan dit « Malus domestica 'Reinette' ».
#
# ═══ 2. UNE RÉPONSE EN CHAMPS, PAS UNE PHRASE ═══════════════════════════════
#
# `NovaBrain.structured` : un tour, un outil forcé (`report_plants`). Le modèle
# n'a pas le choix de répondre autre chose que l'appel d'outil, et son `input`
# EST la structure. Re-parser une phrase française aurait été le point de
# fragilité de tout ce lot.
#
# ═══ 3. UNE DÉTECTION EST UNE PROPOSITION ═══════════════════════════════════
#
# Rien ici ne pose quoi que ce soit sur le plan. Ce service écrit une
# proposition sur la scène, datée, signée du modèle qui l'a faite et de la
# personne qui l'a déclenchée. Le plant, lui, est composé plus tard par
# quelqu'un qui a cliqué « Placer » — le contenu créé est le sien, Nova n'a
# fait que proposer. C'est la même règle que partout ailleurs : contenu IA
# signé Nova, jamais quelqu'un d'autre.
#
# ═══ CE QUI NE PART PAS DANS LA REQUÊTE (ISC-1400) ══════════════════════════
#
# Ni nom de personne, ni coordonnées GPS, ni nom de projet, ni légende de la
# photo. Le corps envoyé, c'est : l'aperçu borné + la liste de la palette. Un
# test lit le corps réellement émis et le vérifie — pas une intention, une
# mesure.
class PlantDetection
  # Ce que l'écran doit pouvoir distinguer : « Nova n'a pas pu lire la photo »
  # d'un plantage de l'application. Tout ce qui sort d'ici sort typé.
  Error = Class.new(StandardError)
  # L'aperçu n'est pas venu : Immich muet, album détaché, média absent.
  PreviewUnavailable = Class.new(Error)
  # Le modèle n'a pas répondu (clé absente, API en panne après réessais, ou
  # réponse sans appel d'outil).
  ModelUnavailable = Class.new(Error)

  # `task` de `NovaUsageEvent` : POURQUOI cet appel a eu lieu. Trois tâches
  # partagent déjà le même modèle ; sans elle, une facture qui triple ne dit pas
  # laquelle a triplé — et c'est précisément la question que Michael posera.
  TASK = "plant_detection".freeze

  CONFIDENCES = %w[high medium low].freeze
  # Une photo de chantier ne montre pas quarante espèces distinctes ; au-delà,
  # c'est le modèle qui liste le sous-bois, et la liste cesse d'être lisible.
  MAX_PLANTS = 12
  # Assez pour douze plants décrits, pas assez pour une dissertation.
  MAX_TOKENS = 2_000
  MAX_NOTE_CHARS = 200

  # L'OUTIL FORCÉ. Son schéma est le contrat : ce que le modèle peut dire, et
  # rien d'autre. `palette_item_ref` est un entier OU nul — et il est REVALIDÉ
  # ici contre la palette réelle : un modèle qui invente un identifiant ne doit
  # pas pouvoir faire pointer une détection sur le specimen d'un autre chantier.
  TOOL = {
    name: "report_plants",
    description: "Déclare les plantes reconnues sur la photo. Appelle cet outil une seule fois, " \
                 "avec toutes les plantes vues. Si tu ne reconnais aucune plante, mets none à true " \
                 "et laisse plants vide.",
    input_schema: {
      type: "object",
      properties: {
        none: {
          type: "boolean",
          description: "true si aucune plante n'est reconnaissable sur la photo."
        },
        plants: {
          type: "array",
          description: "Une entrée par plante reconnue, au maximum #{MAX_PLANTS}.",
          items: {
            type: "object",
            properties: {
              latin_name: { type: "string", description: "Nom latin (genre + espèce, cultivar si visible)." },
              common_name_fr: { type: "string", description: "Nom commun en français." },
              confidence: { type: "string", enum: CONFIDENCES,
                            description: "high = certaine, medium = probable, low = incertaine." },
              palette_item_ref: {
                type: [ "integer", "null" ],
                description: "Identifiant de la ligne de palette correspondante, ou null si la plante " \
                             "vue n'est dans aucune des lignes proposées."
              },
              bbox: {
                type: "object",
                description: "Boîte englobante de la plante dans l'image, en fractions de 0 à 1.",
                properties: {
                  x: { type: "number" }, y: { type: "number" },
                  w: { type: "number" }, h: { type: "number" }
                },
                required: %w[x y w h]
              },
              note: { type: "string", description: "Une phrase au plus : ce qui fait douter, ou ce qui confirme." }
            },
            required: %w[latin_name confidence]
          }
        }
      },
      required: %w[plants]
    }
  }.freeze

  # Le système : minimal, et SANS le cadrage de conversation de Nova (hub,
  # pièces jointes, `create_document`, web) qui serait faux ici — et qui
  # nommerait Semisto, donc du contexte dont cette requête n'a pas besoin.
  SYSTEM = <<~SYS.freeze
    Tu es un botaniste qui identifie des plantes sur des photos de terrain, dans un jardin-forêt.
    Tu ne déclares QUE ce que tu vois réellement sur l'image. Tu n'inventes jamais une plante
    pour remplir la liste, et tu ne déduis rien d'un contexte que tu n'as pas.
    Quand tu hésites, tu le déclares quand même avec confidence: "low" plutôt que de te taire —
    c'est un humain qui validera ensuite, et une hésitation nommée lui est utile.
    Tu réponds en français pour les noms communs et les notes.
  SYS

  def self.run(media:, concept:, actor:) = new(media: media, concept: concept, actor: actor).run

  def initialize(media:, concept:, actor:)
    @media = media
    @concept = concept
    @actor = actor
  end

  def run
    bloc = image_block
    reponse = appeler(bloc)
    detection = normaliser(reponse)
    @concept.remember_detection!(asset_id: @media.id, payload: detection)
    detection
  end

  private

  def design = @design ||= @concept.recording&.bucket
  def hub = design&.hub

  # L'aperçu d'Immich, borné exactement comme n'importe quelle image de Nova.
  # `NovaFiles` rend une NOTE (un bloc texte) quand l'image est illisible ou
  # trop lourde : on ne l'envoie pas au modèle — une note « je ne sais pas lire
  # ce format » forcerait le modèle à répondre sur du vide.
  def image_block
    client = ImmichClient.new
    raise PreviewUnavailable, "Immich n'est pas configuré" unless client.configured?

    image = client.preview_or_thumbnail(@media.id)
    raise PreviewUnavailable, "aperçu introuvable pour #{@media.id}" if image.nil?

    bloc = NovaFiles.image_block_from_bytes(image[:body], media_type: image[:content_type])
    raise PreviewUnavailable, "aperçu illisible pour #{@media.id}" unless bloc[:type] == "image"

    bloc
  rescue ImmichClient::Error => e
    raise PreviewUnavailable, e.message
  end

  def appeler(bloc)
    NovaBrain.structured(prompt: invite, tool: TOOL, blocks: [ bloc ], system: SYSTEM,
                         hub: hub, project: design, triggered_by: @actor,
                         task: TASK, max_tokens: MAX_TOKENS)
  rescue NovaBrain::Unconfigured, NovaBrain::NoStructuredAnswer, NovaBrain::Refused,
         NovaBrain::ApiError, *NovaBrain::TRANSIENT_ERRORS => e
    Rails.logger.warn("[PlantDetection] appel abandonné : #{e.class} #{e.message}")
    raise ModelUnavailable, e.message
  end

  # ── L'INVITE. Ce qu'elle contient, et RIEN de plus (ISC-1400) ─────────────
  def invite
    lignes = palette_lines
    consigne = +"Regarde cette photo et déclare les plantes que tu reconnais.\n\n"
    if lignes.any?
      consigne << "Voici les plantes prévues au plan. Chaque ligne commence par son identifiant.\n"
      consigne << "Quand la plante que tu vois correspond à l'une d'elles, mets son identifiant dans " \
                  "palette_item_ref. Sinon, laisse palette_item_ref à null et donne le nom latin libre.\n\n"
      consigne << lignes.join("\n")
      consigne << "\n\n"
    else
      consigne << "Aucune plante n'est encore inscrite au plan : donne les noms latins librement, " \
                  "et laisse palette_item_ref à null.\n\n"
    end
    consigne << "Pour chaque plante, donne aussi sa boîte englobante dans l'image (bbox), " \
                "en fractions de 0 à 1 : x et y sont le coin supérieur gauche, w et h la largeur " \
                "et la hauteur. Au maximum #{MAX_PLANTS} plantes."
    consigne
  end

  # Le vocabulaire : identifiant, nom commun, nom latin, strate. Aucun de ces
  # champs ne nomme une personne, un lieu ni un projet.
  def palette_lines
    palette_items.map do |item|
      latin = item.name.to_s
      commun = item.common_name.to_s
      titre = commun.present? && commun != latin ? "#{commun} (#{latin})" : latin
      "##{item.id} — #{titre} · #{item.strata_label}"
    end
  end

  def palette_items
    return [] if design.nil?

    @palette_items ||= design.recordings.active.where(recordable_type: "PaletteItem")
                             .preload(:recordable).map(&:recordable).sort_by { |i| i.name.to_s }
  end

  def palette_by_id = @palette_by_id ||= palette_items.index_by(&:id)

  # ── LA NORMALISATION : on ne fait JAMAIS confiance à la sortie brute ──────
  #
  # Le schéma d'outil est une demande, pas une garantie. Une confiance hors
  # liste, une bbox à 1,7, un identifiant de palette qui n'existe pas, trente
  # entrées : tout ça arrive, et rien de tout ça ne doit atteindre l'écran ni le
  # plan. Ce qui est douteux est ramené dans ses bornes ou écarté, jamais
  # propagé.
  def normaliser(reponse)
    entrees = Array(reponse.input["plants"]).first(MAX_PLANTS)
    entrees = [] if reponse.input["none"] == true

    {
      "at" => Time.current.iso8601,
      "by" => @actor&.id,
      "model" => reponse.model,
      "plants" => entrees.filter_map { |entree| normaliser_plante(entree) }
    }
  end

  def normaliser_plante(entree)
    return nil unless entree.is_a?(Hash)

    latin = entree["latin_name"].to_s.strip
    commun = entree["common_name_fr"].to_s.strip
    return nil if latin.blank? && commun.blank?

    item_id = entree["palette_item_ref"].presence&.to_i
    item = item_id && palette_by_id[item_id]
    item_id = nil if item.nil?

    {
      "latin_name" => latin.presence,
      "common_name_fr" => commun.presence,
      "confidence" => CONFIDENCES.include?(entree["confidence"].to_s) ? entree["confidence"].to_s : "low",
      "palette_item_id" => item_id,
      # La STRATE et le NOM de la ligne de palette sont recopiés dans la
      # détection, et c'est délibéré : la page des photos rend jusqu'à cinquante
      # détections, et aller relire chaque `PaletteItem` à l'affichage en ferait
      # autant de requêtes pour une pastille de couleur. Ce n'est pas une
      # duplication de vérité — la détection est un INSTANTANÉ daté de ce que le
      # modèle a proposé ce jour-là, pas une vue sur la palette d'aujourd'hui.
      "palette_strata" => item&.strata,
      "palette_name" => item&.display_name,
      # Résolu MAINTENANT et non à l'affichage : la page des photos rend jusqu'à
      # cinquante détections, et une requête catalogue par plante en ferait
      # deux cents au chargement. C'est aussi ce qui rend « Ajouter à la
      # palette » possible d'un clic, sans re-chercher.
      "species_id" => item_id ? nil : espece_du_catalogue(latin)&.id,
      "bbox" => normaliser_bbox(entree["bbox"]),
      "note" => entree["note"].to_s.strip.presence&.slice(0, MAX_NOTE_CHARS),
      # La proposition n'a encore rien posé. C'est ce champ qui fait que rejouer
      # la page ne propose pas de replacer un plant déjà là.
      "placed_marker_id" => nil
    }
  end

  def normaliser_bbox(brute)
    return nil unless brute.is_a?(Hash)

    x = borne(brute["x"])
    y = borne(brute["y"])
    w = borne(brute["w"])
    h = borne(brute["h"])
    return nil if w.nil? || h.nil? || x.nil? || y.nil?
    return nil unless w.positive? && h.positive?

    # Une boîte qui déborde du cadre n'est pas une erreur du modèle — c'est une
    # plante coupée par le bord. On la rogne au cadre plutôt que de la jeter.
    { "x" => x, "y" => y, "w" => [ w, 1.0 - x ].min.round(4), "h" => [ h, 1.0 - y ].min.round(4) }
  end

  def borne(valeur)
    return nil unless valeur.is_a?(Numeric) || valeur.to_s.match?(/\A-?\d+(\.\d+)?\z/)

    valeur.to_f.clamp(0.0, 1.0).round(4)
  end

  # Le nom latin rendu par le modèle, cherché au catalogue botanique. Sert au
  # bouton « Ajouter à la palette » : quand l'espèce existe, un clic suffit ;
  # sinon l'écran renvoie vers la création de fiche (#1323).
  def espece_du_catalogue(latin)
    return nil if latin.blank?

    # Le binôme d'abord : le modèle rend souvent « Ribes nigrum 'Andega' », et
    # c'est l'espèce qu'on cherche au catalogue, pas le cultivar.
    binome = latin.to_s[/\A[A-Z][a-zé-]+\s+[a-z×-]+/] || latin
    Plant::Species.matching(binome).order(:latin_name).first
  end
end
