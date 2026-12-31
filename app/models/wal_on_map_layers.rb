# F5 (retour d'usage de Michael, 2026-08-12) — « Ce serait pratique de pouvoir
# paramétrer, dans Conceptio, les calques WalOnMap disponibles. »
#
# LE CATALOGUE — ce que Conceptio sait afficher — et LE RÉGLAGE — ce que CE hub
# a choisi d'avoir sous la main. Trois calques étaient écrits en dur dans la
# vue (ortho, relief ombré, MNS) ; le Géoportail wallon en publie des centaines,
# et un concepteur de jardin-forêt en veut d'autres : la carte des sols avant de
# choisir des espèces, l'aléa d'inondation avant de creuser une mare, Ferraris
# pour lire les haies et vergers d'avant 1780, les zones de captage parce
# qu'elles CONTRAIGNENT ce qu'on a le droit de planter.
#
# Chaque service ci-dessous a été appelé et a rendu une image PNG (bbox de test
# autour d'Yvoir, 2026-08-13) — aucun n'est là sur la foi d'une documentation.
#
# `dpi` : les couches thématiques du Géoportail portent une PLAGE D'ÉCHELLES et
# ne dessinent rien au-delà. Une scène de jardin fait 50 à 300 m de large, soit
# du 1:500–1:2000 : la carte des sols y rend une image vide. `dpi` recalcule
# l'échelle demandée au serveur SANS toucher à l'emprise (même bbox, même
# géoréférencement) — la couche revient, symbolisée pour une échelle plus
# petite. Mesuré : 230 octets (vide) à 96 dpi, 1 356 octets (dessin) à 192.
#
# L'ORDRE de ce fichier est l'ordre d'empilement à l'écran : image de fond,
# relief, thématiques, puis les courbes de niveau au-dessus de tout. Il est posé
# ici plutôt que réglable — c'est un ordre de lecture cartographique, pas une
# préférence — et le réglage porte sur ce qui est DISPONIBLE et à quelle
# opacité par défaut.
class WalOnMapLayers
  BASE = "https://geoservices.wallonie.be/arcgis/rest/services".freeze

  # `service` nil = calque CALCULÉ par Terranova (les courbes de niveau, tirées
  # de la grille MNT mise en cache) : il se règle comme les autres, il ne se
  # télécharge pas comme les autres.
  Layer = Data.define(:key, :service, :dpi, :default_opacity, :computed) do
    def initialize(key:, service: nil, dpi: nil, default_opacity: 0, computed: false)
      super
    end

    def label = I18n.t("conceptio.editor.data_layers.layers.#{key}")
    def hint = I18n.t("conceptio.editor.data_layers.hints.#{key}", default: "")
  end

  CATALOGUE = [
    Layer.new(key: "ortho", service: "IMAGERIE/ORTHO_LAST", default_opacity: 100),
    Layer.new(key: "ortho_ir", service: "IMAGERIE/ORTHO_LAST_IR"),
    Layer.new(key: "ferraris", service: "CARTES_ANCIENNES/FERRARIS"),
    Layer.new(key: "hillshade", service: "RELIEF/WALLONIE_MNT_2021_2022_HILLSHADE", default_opacity: 55),
    Layer.new(key: "mns", service: "RELIEF/WALLONIE_MNS_2021_2022"),
    Layer.new(key: "soils", service: "SOL_SOUS_SOL/CNSW__PRINC_TYPES_SOLS", dpi: 192),
    Layer.new(key: "flood", service: "EAU/ALEA_INOND", dpi: 192),
    # #1192 — L'ALÉA ET L'ÉVÉNEMENT RÉEL SE LISENT L'UN CONTRE L'AUTRE : la
    # cartographie des crues de juillet 2021 arrive donc collée à l'aléa, pas
    # ailleurs dans la pile. Sept sous-couches (digitalisations, modélisation
    # IDW, enquêtes communes et SPW, Verviers, satellites, zones inondables) ;
    # quatre portent `maxScale: 250` et DISPARAISSENT à l'échelle d'un jardin —
    # c'est le piège décrit en tête de ce fichier, mesuré ici : bbox Pepinster
    # de 60 m, 0 pixel dessiné à 96 dpi, 52 % à 192 dpi.
    Layer.new(key: "flood_2021", service: "EAU/ZONES_INONDEES", dpi: 192),
    Layer.new(key: "hydro", service: "EAU/RHW_SIMPLE", dpi: 192),
    Layer.new(key: "catchment", service: "EAU/PROTECT_CAPT", dpi: 192),
    Layer.new(key: "natura", service: "FAUNE_FLORE/NATURA2000", dpi: 192),
    Layer.new(key: "parcels", service: "AGRICULTURE/SIGEC_PARC_AGRI_LAST", dpi: 192),
    Layer.new(key: "picc", service: "TOPOGRAPHIE/PICC_VDIFF", dpi: 192),
    # #1192 — Le parcellaire cadastral (« dernière situation ») est un TRACÉ DE
    # LIGNES : il se pose au-dessus des aplats thématiques, juste après le PICC
    # qui en est le voisin de nature, et sous les courbes de niveau. Il dessine
    # aux deux dpi (`minScale: 25000`), mais à 192 les traits et les numéros de
    # parcelle sont deux fois plus épais — donc lisibles une fois l'image remise
    # dans le viewport SVG de 1600×900. Mesuré sur bbox Yvoir : 3,75 % de pixels
    # opaques à 96 dpi, 6,10 % à 192.
    Layer.new(key: "cadastre", service: "PLAN_REGLEMENT/CADMAP_PARCELLES", dpi: 192),
    Layer.new(key: "sector_plan", service: "AMENAGEMENT_TERRITOIRE/PDS", dpi: 192),
    Layer.new(key: "topo", computed: true, default_opacity: 100)
  ].freeze

  BY_KEY = CATALOGUE.index_by(&:key).freeze

  # L'état d'AVANT le réglage, à l'identique : un hub qui n'a rien paramétré
  # doit voir exactement ce qu'il voyait hier.
  DEFAULT = { "ortho" => 100, "hillshade" => 55, "mns" => 0, "topo" => 100 }.freeze

  SETTINGS_KEY = "conceptio_wal_on_map_layers".freeze

  def self.find(key) = BY_KEY[key.to_s]

  # Les calques ACTIFS de ce hub, dans l'ordre d'empilement du catalogue :
  # [[Layer, opacité 0..100], …]
  def self.for(hub)
    chosen = stored(hub)
    CATALOGUE.filter_map { |layer| [ layer, chosen[layer.key].to_i ] if chosen.key?(layer.key) }
  end

  def self.stored(hub)
    raw = hub&.settings.is_a?(Hash) ? hub.settings[SETTINGS_KEY] : nil
    raw.is_a?(Hash) && raw.any? ? raw : DEFAULT
  end

  # #1192 (ISC-1209) — LE CATALOGUE GRANDIT, LES RÉGLAGES DÉJÀ POSÉS AUSSI.
  #
  # `stored` est une liste EXPLICITE de clés : un hub qui a paramétré ses neuf
  # calques ne verrait jamais un calque ajouté au catalogue tant qu'un admin
  # n'aurait pas rouvert l'écran de réglages. On les y ajoute donc en une passe,
  # À OPACITÉ 0 — rien ne change à l'écran (0 = éteint), et le calque est là, à
  # un clic d'œil.
  #
  # L'ordre des opérandes de `||` n'est pas décoratif : `addition || existant` laisse
  # gagner l'EXISTANT, si bien qu'un hub qui aurait déjà réglé la clé (rejeu de la
  # passe, réglage posé entre-temps) garde SON opacité. Dans l'autre sens, on la
  # remettrait à zéro. Un hub sans réglage stocké n'est pas touché : il reste sur
  # `DEFAULT`, qui vaut « exactement ce qu'il voyait hier ».
  #
  # En SQL plutôt qu'en Ruby : c'est un `UPDATE` sur une colonne jsonb, il est
  # atomique et il ne réveille aucune validation de `Hub`.
  def self.backfill_stored!(keys)
    retained = Array(keys).map(&:to_s) & BY_KEY.keys
    return 0 if retained.empty?

    # `jsonb_exists(...)` et non l'opérateur `?` : `sanitize_sql_array` prend un
    # `?` pour un paramètre lié et la requête se briserait à la première clé.
    sql = ActiveRecord::Base.sanitize_sql_array([ <<~SQL.squish, { key: SETTINGS_KEY, addition: retained.index_with { 0 }.to_json } ])
      UPDATE hubs
         SET settings = jsonb_set(settings, ARRAY[:key], :addition::jsonb || (settings -> :key))
       WHERE jsonb_exists(settings, :key)
         AND jsonb_typeof(settings -> :key) = 'object'
         AND settings -> :key <> '{}'::jsonb
    SQL
    Hub.connection.update(sql)
  end

  # Écrit le réglage du hub. Les clés inconnues sont ignorées (le catalogue fait
  # foi), les opacités bornées à 0..100 ; un réglage vide revient au défaut
  # plutôt que de laisser une scène sans aucun calque.
  def self.store!(hub, chosen)
    cleaned = CATALOGUE.each_with_object({}) do |layer, acc|
      value = chosen[layer.key]
      next if value.blank?
      acc[layer.key] = value.to_i.clamp(0, 100)
    end
    hub.update!(settings: (hub.settings || {}).merge(SETTINGS_KEY => cleaned.presence || DEFAULT.dup))
  end
end
