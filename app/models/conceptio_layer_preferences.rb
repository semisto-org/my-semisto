# #1192 (ISC-1210→1215) — CE QUE CHAQUE PERSONNE CHOISIT D'AVOIR SOUS LES YEUX
# DANS L'ÉDITEUR CONCEPTION, ET QUI LA SUIT D'UN APPAREIL À L'AUTRE.
#
# ── LE RENVERSEMENT, DATÉ ───────────────────────────────────────────────────
#
# Le patron ISC-554 rangeait cet état dans le `localStorage` du navigateur et
# l'assumait : « c'est un réglage d'APPAREIL — l'iPad du terrain, pas le poste du
# bureau ». Michael dit l'inverse le 2026-09-10 : « j'ai besoin que le
# masquage/visibilité et opacité des calques soient conservés en considérant que
# chaque utilisateur a ses préférences. Ces réglages sont donc user scoped. »
#
# Le terrain lui donne raison sur trois points mesurés en production le même
# jour : l'iPad et le poste avaient chacun leur réglage, une navigation privée
# n'en gardait aucun, et deux personnes sur le même poste héritaient l'une de
# l'autre. Et surtout, les cinq calques de dessin (WASPA) n'étaient persistés
# NULLE PART — `toggleLayer` posait un `style.display` dans un DOM que le premier
# aller-retour serveur détruisait. C'est ce défaut-là que Michael a signalé.
#
# ── UNE SEULE MÉCANIQUE, TROIS FAMILLES ────────────────────────────────────
#
# Le rangement existait déjà et n'avait pas à être réinventé : `User#view_preferences`
# (jsonb), la clé portant son écran — `schedule:<id>`, `todoset:<id>`, et ici
# `conceptio:layers:<design_id>`, la même chaîne que le localStorage d'hier. Les
# trois familles de calques de l'éditeur y vivent côte à côte plutôt que dans
# trois rangements parallèles :
#
#   waspa  → les cinq calques de dessin : œil (`hidden`) et cadenas (`locked`)
#   geo    → les calques WalOnMap : opacité `v` (0 = éteint) et `last` (la
#            dernière opacité utile, pour que l'œil rallume là où on avait laissé)
#   sketch → les croquis : calque actif, yeux, couleur et taille du crayon
#   backgrounds → #1325 (ISC-1374) : LE FOND DE PLAN QUE JE REGARDE. Une scène
#            porte plusieurs fonds ; le choix est personnel (« au jardin d'ici,
#            sur la vue drone de la plantation, on voit tous les ronds de
#            compost »), pendant que le fond PAR DÉFAUT reste une décision de
#            conception, écrite sur la scène. Deux choses, deux rangements.
#
# ── CE QUI N'EST PAS DEDANS, ET POURQUOI ───────────────────────────────────
#
# Le réglage DU HUB (quels calques sont disponibles, à quelle opacité de départ)
# reste au hub, écrit par les admins : la préférence se pose PAR-DESSUS, elle ne
# le remplace pas. Un calque absent d'ici prend l'opacité servie par le hub.
#
# Le mode offline (`cn-offline-<concept_id>`) reste, lui, dans le navigateur :
# « ce plan est pré-chargé sur CET appareil » est une vérité d'appareil, pas de
# personne. Le renversement porte sur ce qu'on REGARDE, pas sur ce qu'on stocke.
#
# ── ÉCRITURES CONCURRENTES ─────────────────────────────────────────────────
#
# `User#remember_view_preference!` fait un lire-modifier-écrire : deux réglages
# posés en même temps (deux onglets, l'œil et le curseur) se perdraient l'un
# l'autre. D'où `User#merge_view_preference!`, qui verrouille la ligne et fusionne
# en profondeur — c'est lui qu'on appelle ici, jamais l'écriture plate.
#
# ── UNE QUATRIÈME SECTION : `ui` (#1322) ───────────────────────────────────
#
# Michael, 2026-09-19 : « La colonne à gauche avec les calques et la palette doit
# pouvoir être masquée par l'utilisateur, pour que l'écran soit disponible dans
# toute sa largeur pour l'outil de plan. » Ce repli est exactement ce que ce
# rangement porte déjà — un réglage de VUE, propre à une personne et à un
# chantier — et il n'avait donc aucune raison d'ouvrir un second magasin. Il
# entre sous `ui`, à côté des trois familles de calques, avec la même
# sanitisation et le même rendu serveur : le rail replié arrive replié, sans
# clignotement (ISC-1214 vaut pour lui aussi).
class ConceptioLayerPreferences
  SECTIONS = %w[waspa geo sketch ui backgrounds].freeze
  WASPA_KEYS = ConceptioHelper::WASPA_LAYERS.map(&:first).freeze
  WASPA_FLAGS = %w[hidden locked].freeze
  SKETCH_SIZES = [ 2.5, 5, 10 ].freeze
  # Le rail gauche a DEUX états, et pas un de plus : une largeur variable serait
  # un autre réglage (hors périmètre #1322).
  RAIL_STATES = %w[open collapsed].freeze
  # #1384 (ISC-1483) — la liste des calques WASPA, repliable seule : deux états
  # aussi, et le même vocabulaire que le rail pour ne pas en inventer un second.
  LAYERS_STATES = %w[open collapsed].freeze
  # Un utilisateur n'a pas mille calques de croquis sur une scène ; borner évite
  # qu'un client bavard fasse grossir le jsonb sans fin.
  MAX_SKETCH_EYES = 200

  def self.key_for(design_id) = "conceptio:layers:#{design_id}"

  def self.for(user, design_id)
    stored = user&.view_preference(key_for(design_id))
    new(stored.is_a?(Hash) ? stored : {})
  end

  # Écrit un DELTA. Le client envoie ce qu'il vient de changer, pas tout l'état :
  # deux onglets réglant deux calques différents ne s'effacent donc pas.
  def self.merge!(user:, design_id:, patch:)
    cleaned = sanitize(patch)
    return if cleaned.empty?

    user.merge_view_preference!(key_for(design_id), cleaned)
  end

  # LE CLIENT N'EST PAS UNE SOURCE DE VÉRITÉ. Tout ce qui arrive est ramené au
  # catalogue (clés connues), aux bornes (0..100) et aux types attendus — sans
  # quoi le jsonb d'un utilisateur deviendrait un dépotoir ouvert au navigateur.
  def self.sanitize(patch)
    patch = patch.to_h.deep_stringify_keys if patch.respond_to?(:to_h)
    return {} unless patch.is_a?(Hash)

    { "waspa" => sanitize_waspa(patch["waspa"]),
      "geo" => sanitize_geo(patch["geo"]),
      "sketch" => sanitize_sketch(patch["sketch"]),
      "ui" => sanitize_ui(patch["ui"]),
      "backgrounds" => sanitize_backgrounds(patch["backgrounds"]) }.compact_blank
  end

  # #1325 (ISC-1374) — un entier, et RIEN d'autre. L'appartenance du fond à la
  # scène ne se vérifie PAS ici mais à la LECTURE (`Concept#background_for`) :
  # une préférence écrite aujourd'hui peut désigner demain un fond supprimé — ou
  # un fond d'une autre scène si la requête a été forgée — et c'est la lecture
  # qui doit, dans les deux cas, rendre le fond par défaut plutôt qu'un vide.
  def self.sanitize_backgrounds(raw)
    return nil unless raw.is_a?(Hash)
    return { "active" => nil } if raw.key?("active") && raw["active"].blank?
    return nil unless raw["active"].to_s.match?(/\A\d+\z/)

    { "active" => raw["active"].to_i }
  end

  def self.sanitize_waspa(raw)
    return nil unless raw.is_a?(Hash)

    raw.slice(*WASPA_KEYS).filter_map do |key, flags|
      next unless flags.is_a?(Hash)
      kept = flags.slice(*WASPA_FLAGS).transform_values { |v| ActiveModel::Type::Boolean.new.cast(v) == true }
      [ key, kept ] if kept.any?
    end.to_h.presence
  end

  def self.sanitize_geo(raw)
    return nil unless raw.is_a?(Hash)

    raw.slice(*WalOnMapLayers::BY_KEY.keys).filter_map do |key, entry|
      next unless entry.is_a?(Hash)
      kept = entry.slice("v", "last").filter_map { |k, v| [ k, v.to_i.clamp(0, 100) ] unless v.nil? || v == "" }.to_h
      [ key, kept ] if kept.any?
    end.to_h.presence
  end

  def self.sanitize_sketch(raw)
    return nil unless raw.is_a?(Hash)

    kept = {}
    kept["active"] = raw["active"].to_s if raw["active"].to_s.match?(/\A\d+\z/)
    kept["active"] = nil if raw.key?("active") && raw["active"].blank?
    kept["color"] = raw["color"] if SketchLayer::INKS.include?(raw["color"])
    kept["size"] = raw["size"].to_f if SKETCH_SIZES.include?(raw["size"].to_f)
    if raw["eyes"].is_a?(Hash)
      eyes = raw["eyes"].filter_map { |id, open| [ id.to_s, open.to_i.clamp(0, 1) ] if id.to_s.match?(/\A\d+\z/) }
      kept["eyes"] = eyes.first(MAX_SKETCH_EYES).to_h if eyes.any?
    end
    kept.presence
  end

  # Deux valeurs admises, rien d'autre : `ui: { rail: "banane" }` repart vide,
  # comme une clé qu'on n'aurait jamais entendue.
  def self.sanitize_ui(raw)
    return nil unless raw.is_a?(Hash)

    kept = {}
    kept["rail"] = raw["rail"] if RAIL_STATES.include?(raw["rail"])
    kept["layers"] = raw["layers"] if LAYERS_STATES.include?(raw["layers"])
    kept.presence
  end

  private_class_method :sanitize_waspa, :sanitize_geo, :sanitize_sketch, :sanitize_ui, :sanitize_backgrounds

  def initialize(stored)
    @stored = stored
  end

  attr_reader :stored

  def waspa_hidden?(key) = section("waspa").dig(key.to_s, "hidden") == true
  def waspa_locked?(key) = section("waspa").dig(key.to_s, "locked") == true

  # L'opacité d'un calque WalOnMap : celle de l'utilisateur s'il en a une, sinon
  # celle que le hub a servie. `0` est une valeur, pas une absence — d'où le
  # `key?` plutôt qu'un `||`, qui rallumerait un calque volontairement éteint.
  def geo_opacity(key, hub_opacity)
    entry = section("geo")[key.to_s]
    return hub_opacity.to_i unless entry.is_a?(Hash) && entry.key?("v")

    entry["v"].to_i.clamp(0, 100)
  end

  # Un calque de croquis est VISIBLE tant que personne n'a fermé son œil : une
  # scène fraîchement ouverte montre tout ce qui a été dessiné dessus.
  def sketch_eye_open?(id) = sketch_eyes[id.to_s] != 0
  def sketch_eyes = section("sketch")["eyes"].is_a?(Hash) ? section("sketch")["eyes"] : {}
  def sketch_active = section("sketch")["active"].presence

  # #1322 — le rail gauche (calques + palette) replié. Ouvert par défaut : qui
  # n'a jamais rien demandé retrouve l'éditeur d'hier.
  def rail_collapsed? = section("ui")["rail"] == "collapsed"

  # #1384 (ISC-1483) — la liste des calques WASPA repliée dans le rail, pour
  # rendre sa hauteur à la palette. Ouverte par défaut, comme le rail. Les deux
  # replis sont INDÉPENDANTS : replier le rail entier (#1322) ne touche pas à
  # celui-ci, et inversement.
  def layers_collapsed? = section("ui")["layers"] == "collapsed"

  # Ce que le client rejoue au montage et garde en miroir pour le hors-ligne
  # (ISC-1216) — le serveur reste la source, ce JSON en est la copie servie.
  # #1325 (ISC-1374) — le fond choisi par cette personne sur cette scène. nil
  # quand elle n’a rien choisi : c’est le fond par défaut qui sert alors.
  def active_background_id = section("backgrounds")["active"].presence&.to_i

  def to_json_state
    { "waspa" => section("waspa"), "geo" => section("geo"), "sketch" => section("sketch"),
      "ui" => section("ui"), "backgrounds" => section("backgrounds") }
  end

  private

  def section(name) = @stored[name].is_a?(Hash) ? @stored[name] : {}
end
