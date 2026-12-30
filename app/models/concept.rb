# 7b.4-V1 (D15) — la scène cartographique d'un projet design : fond de plan,
# calibration d'échelle, et les enfants Patch/CanvasFeature/PlantMarker via la
# spine. Absorbe l'ancien recordable Plan (migration AbsorbPlanIntoConcept) —
# le libellé utilisateur reste « Plan » (le concept EST le plan du projet).
class Concept < ApplicationRecord
  include Recordable

  # ── #1325 (ISC-1372) : LES FONDS DE PLAN ──────────────────────────────
  #
  # Une scène portait UN fond, soudé à elle. Elle en porte maintenant une LISTE,
  # et chaque personne regarde celui qu'elle veut (ISC-1374). Tout ce que ce
  # modèle savait du fond — variantes, pyramide de tuiles, orientation,
  # métadonnées de vol — vit désormais dans `ConceptBackground`, avec en plus ce
  # que la liste rend nécessaire : un nom, un rang et une POSE.
  #
  # Ce qui RESTE ici : la calibration (`width_m`/`height_m`), l'ancrage géo et
  # l'album. Ce sont des vérités de la SCÈNE, pas de l'image — c'est même ce qui
  # rend plusieurs fonds possibles : le monde 1600×900 dit ce qu'il représente en
  # mètres, et chaque image vient s'y poser.
  has_many :backgrounds, -> { ordered }, class_name: "ConceptBackground",
           dependent: :destroy, inverse_of: :concept
  belongs_to :default_background, class_name: "ConceptBackground", optional: true

  def background? = default_background&.image&.attached? == true

  # LA DÉLÉGATION QUI RESTE (ISC-1372). Le PDF, le mode hors ligne (#751) et la
  # future page publique (#1326) demandent « le fond de cette scène » sans rien
  # savoir de la liste : ils reçoivent celui par défaut. Un appelant qui ignore
  # la liste ne doit jamais tomber sur un écran sans fond.
  def background_source(level = :display) = default_background&.source(level)

  # Le fond que REGARDE quelqu'un : sa préférence si elle pointe un fond de CETTE
  # scène, le défaut sinon. La garde d'appartenance est ici et pas au client : une
  # préférence forgée ne doit jamais faire servir le fond d'un autre hub.
  def background_for(user)
    chosen = ConceptioLayerPreferences.for(user, recording&.bucket_id).active_background_id
    (chosen && backgrounds.find_by(id: chosen)) || default_background
  end

  # Le geste d'ajout, en un seul endroit : c'est lui qui pose le premier fond
  # comme défaut, lit les métadonnées du cliché et enfile la pyramide.
  def add_background!(attachable, name: nil)
    background = backgrounds.create!(name: name.to_s.strip.first(120))
    background.image.attach(attachable)
    background.prepare!
    update!(default_background: background) if default_background.nil?
    background
  end

  # L'IMPORT LEGACY (`Legacy::AttachmentImporter`) vise un RECEVEUR, pas un
  # geste : il ouvre le fichier lui-même puis appelle `attach`. Il lui faut donc
  # le fond par défaut, créé au besoin — et c'est `single?` côté importeur qui
  # garantit qu'un second passage ne remplace jamais le fichier déjà importé.
  def import_background_slot
    default_background || begin
      background = backgrounds.create!(name: I18n.t("conceptio.editor.backgrounds.imported"))
      update!(default_background: background)
      background
    end
  end

  # Supprimer le défaut ne laisse pas la scène sans fond tant qu'il en reste un :
  # le suivant prend la place. Le dernier parti, la scène redevient « sans fond »
  # — l'état vide d'avant, qui n'a pas changé.
  def reassign_default_background!
    return if default_background && backgrounds.exists?(id: default_background_id)
    update!(default_background: backgrounds.ordered.first)
  end

  # Une scène est calée quand son étendue réelle est connue (ISC-496). Les
  # coordonnées stockées restent normalisées 0..1 : la conversion en mètres
  # n'existe que par ici, jamais dans les enfants.
  def calibrated? = width_m.present? && height_m.present?

  # Surface réelle (m²) d'une aire exprimée en fraction de la scène (0..1).
  # nil tant que la scène n'est pas calée — l'alerte Échelle porte ce vide,
  # on ne fabrique jamais un chiffre faux.
  def area_m2_of(normalized_area)
    return nil unless calibrated?
    (normalized_area.to_f * width_m * height_m).round(1)
  end

  # T6 (ISC-496) — le calage : un segment tracé sur la scène + sa distance
  # réelle ⇒ px/m ⇒ étendue de la scène. Deux points suffisent : le fond est
  # isotrope (pixels carrés, slice-fit) et sans rotation à ajuster — le
  # « 3 points » du badge prototype n'apportait rien au modèle (consigné ISA).
  WORLD_W = 1600.0
  WORLD_H = 900.0

  def calibrate!(ax:, ay:, bx:, by:, distance_m:)
    attrs = self.class.calibration_attributes(ax: ax, ay: ay, bx: bx, by: by, distance_m: distance_m)
    raise ActiveRecord::RecordInvalid.new(self) unless attrs
    update!(attrs)
  end

  # T7d (ISC-502) — signal de mutation aux sessions connectées d'un design : les
  # autres éditeurs rafraîchissent leurs calques sans recharger. Au modèle depuis
  # la parité interface ↔ API — un geste fait par jeton doit réveiller les
  # canvas ouverts exactement comme un geste fait à l'écran.
  def self.broadcast_change!(design_id, kind: "mutation", payload: {})
    ActionCable.server.broadcast("conception_#{design_id}", { "kind" => kind }.merge(payload))
  end

  # La même math, sans écriture — partagée avec l'import legacy (scale_data
  # ISC-508). nil quand le calage est inexploitable (distance nulle, points
  # confondus) : l'appelant décide (calibrate! lève, l'import saute).
  def self.calibration_attributes(ax:, ay:, bx:, by:, distance_m:)
    return nil if distance_m.to_f <= 0
    px = Math.hypot((bx - ax) * WORLD_W, (by - ay) * WORLD_H)
    return nil if px < 1
    px_per_m = px / distance_m.to_f
    { width_m: (WORLD_W / px_per_m).round(2), height_m: (WORLD_H / px_per_m).round(2),
      calibration: { "points" => [ [ ax, ay ], [ bx, by ] ], "distance_m" => distance_m.to_f,
                     "px_per_m" => px_per_m.round(2) } }
  end

  def px_per_m = calibration["px_per_m"] || (calibrated? ? (WORLD_W / width_m).round(2) : nil)

  # Ce que le cliché du fond PAR DÉFAUT disait de lui-même. Le calage de la scène
  # depuis les données de vol le lit encore : c'est une écriture de SCÈNE (la
  # largeur au sol) déclenchée par une métadonnée d'IMAGE, d'où la délégation.
  delegate :drone_north_rotation, :drone_lambert, :drone_oblique?,
           :drone_scene_width_m, :drone_altitude_m, to: :default_background, allow_nil: true

  # L'ajustement à l'œil, pendant de `nudge_anchor!` pour l'échelle. Après un
  # calage approximatif, l'ortho WalOnMap dit immédiatement si le fond est trop
  # grand ou trop petit — mais rien ne permettait de corriger sans refaire un
  # calage deux points complet. On agit sur la largeur réelle de la scène ;
  # hauteur et px/m en découlent.
  def rescale_by!(percent)
    raise ActiveRecord::RecordInvalid.new(self) unless calibrated?
    factor = 1 + (percent.to_f / 100.0)
    raise ActiveRecord::RecordInvalid.new(self) unless factor.positive?
    calibrate_from_width!(width_m.to_f * factor)
  end

  # Caler par l'emprise plutôt que par deux points : la scène fait une largeur
  # connue, le reste en découle (le fond est isotrope, la scène a un ratio fixe).
  def calibrate_from_width!(metres)
    metres = metres.to_f
    raise ActiveRecord::RecordInvalid.new(self) unless metres.positive?
    update!(width_m: metres.round(2), height_m: (metres * WORLD_H / WORLD_W).round(2),
            calibration: { "source" => "drone", "width_m" => metres.round(2),
                           "px_per_m" => (WORLD_W / metres).round(2) })
  end

  # Le geste « échelle de la scène » tel que l'écran le reçoit : UNE des quatre
  # formes, dans cet ordre de priorité — une largeur saisie, un pas en
  # pourcentage, le calage depuis les données de vol, ou un segment tracé et sa
  # distance réelle. Renvoie ce qui a été fait (`:rescaled`,
  # `:calibrated_from_drone`, `:calibrated`), ou nil si rien n'était demandé.
  # Une valeur inexploitable lève `RecordInvalid`.
  #
  # L'aiguillage vivait dans `ConceptsController#update` ; parité interface ↔
  # API (2026-10-05) : l'écran et le jeton l'appellent.
  def recalibrate!(scene_width_m: nil, rescale_percent: nil, from_drone: false, segment: nil)
    if scene_width_m.present?
      calibrate_from_width!(scene_width_m)
      :rescaled
    elsif rescale_percent.present?
      rescale_by!(rescale_percent)
      :rescaled
    elsif from_drone.present?
      calibrate_from_width!(drone_scene_width_m)
      :calibrated_from_drone
    elsif segment.present?
      seg = segment.to_h.with_indifferent_access
      calibrate!(ax: seg[:ax].to_f, ay: seg[:ay].to_f, bx: seg[:bx].to_f, by: seg[:by].to_f,
                 distance_m: seg[:distance_m].to_f)
      :calibrated
    end
  end

  # ── T8b (ISC-500) : WalOnMap ──────────────────────────────────────────
  # `geo` : { "anchor" => {"x","y"} (centre Lambert 72), "grid" => [[alt]],
  # "fetched_at" } — le cache par projet : les courbes se recalculent de la
  # grille cachée, zéro appel au réaffichage.
  def geo_anchored? = geo["anchor"].present? && geo["grid"].present?

  # ── T8 V1.x (ISC-529, D13) — l'album de chantier Immich ───────────────────
  def album_id = album["id"].presence
  def album_name = album["name"].presence
  def album_offset = album["offset"] || {}
  def album_synced_at = album["synced_at"].present? ? Time.zone.parse(album["synced_at"]) : nil

  def link_album!(id:, name:)
    update!(album: album.merge("id" => id, "name" => name, "synced_at" => Time.current.iso8601))
  end

  # Le détachement rend l'album, PAS le travail de placement : les positions
  # sont clés par identifiant Immich, elles ne coûtent rien et un album
  # re-rattaché retrouve exactement ce qu'on avait posé à la main. Les effacer
  # ferait perdre en silence un geste que personne ne pense à refaire.
  # #1327 — les DÉTECTIONS suivent le même raisonnement que les positions, et
  # pour la même raison : elles sont clées par identifiant Immich, elles ont
  # coûté un appel de modèle chacune, et un album re-rattaché doit les
  # retrouver. Les effacer ferait repayer en silence un travail déjà fait.
  def unlink_album! = update!(album: album.slice("positions", "detections"))

  def touch_album_sync! = update!(album: album.merge("synced_at" => Time.current.iso8601))

  def shift_album!(dx_m:, dy_m:)
    update!(album: album.merge("offset" => { "x" => dx_m.to_f.round(2), "y" => dy_m.to_f.round(2) }))
  end

  # ── ISC-930 (#1051) — LES POSITIONS POSÉES À LA MAIN ──────────────────────
  #
  # Une photo sans coordonnées (GPS coupé, photo d'un tiers, scan) n'a aucune
  # place sur le plan et disparaissait de la carte sans que rien ne le dise. On
  # lui en donne une à la main — et cette position vit ICI, côté Terranova,
  # jamais dans Immich : le module est en lecture seule là-bas, à toutes les
  # phases (décision Michael, 2026-09-02).
  #
  # LA CLÉ EST L'IDENTIFIANT IMMICH, et c'est tout le contrat de persistance.
  # Terranova ne garde aucune ligne par média : l'album est relu à chaque
  # affichage, et un « Rafraîchir » fabrique des objets `Media` neufs. Une clé
  # locale (index dans la liste, id de ligne) serait donc perdue au premier
  # rafraîchissement — celle d'Immich, non : elle survit à la relecture, au
  # filtrage par année et au détachement de l'album.
  #
  # LES COORDONNÉES SONT DES FRACTIONS DE SCÈNE (0..1), le repère des enfants du
  # canvas — et non des mètres depuis le centre de l'album comme la projection
  # GPS. C'est délibéré : une position posée à l'œil sur le plan est déjà juste,
  # elle ne doit pas bouger quand on décale le calque GPS pour rattraper une
  # dérive de téléphone (`shift_album!`). Les deux corrections sont
  # indépendantes parce que les deux erreurs le sont.
  def album_positions = album["positions"] || {}

  def album_position_for(asset_id) = album_positions[asset_id.to_s]

  def place_media!(asset_id:, x:, y:)
    asset_id = asset_id.to_s
    raise ActiveRecord::RecordInvalid.new(self) if asset_id.blank?
    point = { "x" => self.class.clamp_fraction(x), "y" => self.class.clamp_fraction(y) }
    update!(album: album.merge("positions" => album_positions.merge(asset_id => point)))
  end

  def unplace_media!(asset_id:)
    update!(album: album.merge("positions" => album_positions.except(asset_id.to_s)))
  end

  # Hors de la scène, une épingle n'existe pas : on borne plutôt que d'accepter
  # une position que le plan ne montrerait jamais.
  def self.clamp_fraction(value) = value.to_f.clamp(0.0, 1.0).round(4)

  # ── #1327 (ISC-1395/1397/1398) — CE QUE NOVA A CRU VOIR SUR UNE PHOTO ──────
  #
  # Même contrat de persistance que les positions manuelles, et pour la même
  # raison : Terranova ne garde AUCUNE ligne par média, l'album est relu à
  # chaque affichage et « Rafraîchir » fabrique des objets `Media` neufs. La clé
  # est donc l'identifiant IMMICH, qui survit à la relecture. Une table
  # `plant_detections` aurait dû, elle, réconcilier ses lignes à chaque lecture
  # d'album — pour des données qui ne sont qu'une PROPOSITION, jamais un fait.
  #
  # Et c'est bien tout ce que c'est : une proposition. Rien ici ne se pose sur
  # le plan ; ce qui se pose, c'est un `PlantMarker` composé par la personne qui
  # a cliqué « Placer » (`placed_marker_id` ci-dessous en garde la trace, pour
  # que rejouer la page ne propose pas de replacer deux fois).
  #
  # Forme d'une entrée : { "at", "by" (user id), "model", "plants" => [...] } —
  # et « error » à la place de « plants » quand un lot n'a pas pu lire la photo.
  def album_detections = album["detections"] || {}

  def album_detection_for(asset_id) = album_detections[asset_id.to_s]

  def remember_detection!(asset_id:, payload:)
    asset_id = asset_id.to_s
    raise ActiveRecord::RecordInvalid.new(self) if asset_id.blank?

    update!(album: album.merge("detections" => album_detections.merge(asset_id => payload)))
  end

  def forget_detection!(asset_id:)
    update!(album: album.merge("detections" => album_detections.except(asset_id.to_s)))
  end

  # Le plant n° `index` de cette photo a été posé sur le plan (ou en a été
  # retiré : `marker_recording_id: nil`). On réécrit l'entrée entière plutôt que
  # d'aller modifier le JSON en place — `jsonb` est remplacé, pas muté, et un
  # `dup` oublié rendrait l'écriture invisible à Active Record.
  def mark_detection_placed!(asset_id:, index:, marker_recording_id:)
    detection = album_detection_for(asset_id)
    return nil if detection.blank?

    plants = Array(detection["plants"]).map { |p| p.dup }
    plant = plants[index.to_i]
    return nil if plant.nil?

    plant["placed_marker_id"] = marker_recording_id
    remember_detection!(asset_id: asset_id, payload: detection.merge("plants" => plants))
  end

  # ── Le verrou de lot (ISC-1398) ───────────────────────────────────────────
  #
  # Un lot de 50 photos, c'est 50 appels facturés. Deux clics sur le bouton, ce
  # sont 100 appels pour un seul travail — d'où un verrou porté par la scène.
  # Il est RAMASSÉ au bout d'une heure : un conteneur redéployé au milieu d'un
  # lot laisserait sinon un verrou éternel, et la seule issue serait une console.
  BATCH_STALE_AFTER = 1.hour

  def detections_batch = album["detections_batch"].presence

  def detections_batch_running?
    batch = detections_batch
    return false if batch.blank?

    started = Time.zone.parse(batch["started_at"].to_s)
    started.present? && started > BATCH_STALE_AFTER.ago
  rescue ArgumentError, TypeError
    false
  end

  def start_detections_batch!(job_id:, total: 0)
    update!(album: album.merge("detections_batch" => {
      "started_at" => Time.current.iso8601, "job_id" => job_id.to_s, "done" => 0, "total" => total.to_i
    }))
  end

  def advance_detections_batch!(done:, total:)
    batch = detections_batch
    return if batch.blank?

    update!(album: album.merge("detections_batch" => batch.merge("done" => done.to_i, "total" => total.to_i)))
  end

  def finish_detections_batch! = update!(album: album.except("detections_batch"))

  # La bbox Lambert 72 de la scène : le centre ancré + l'étendue calibrée.
  def geo_bbox
    return nil unless calibrated? && geo["anchor"].present?
    x = geo["anchor"]["x"].to_f
    y = geo["anchor"]["y"].to_f
    { xmin: (x - width_m / 2).round(1), ymin: (y - height_m / 2).round(1),
      xmax: (x + width_m / 2).round(1), ymax: (y + height_m / 2).round(1) }
  end

  # #752 — LE POINT GPS POSÉ SUR LA SCÈNE. Conversion EXACTE, et la seule qui
  # fasse foi : `Lambert72.from_wgs84` puis l'ancrage. Ce qu'on persiste passe
  # par ici ; `geo_affine` ne sert qu'à l'affichage live pendant la marche.
  def scene_point_from_wgs84(lat:, lon:)
    x, y = Lambert72.from_wgs84(lat: lat, lon: lon)
    scene_point_from_lambert(x, y)
  end

  # Lambert 72 → fractions de scène 0..1. Le centre de la scène EST l'ancrage
  # (`geo_bbox` pose l'emprise autour de lui, sans rotation) ; Y descend à
  # l'écran quand le nord monte, d'où le signe. Hors emprise, on rend quand
  # même — c'est à l'appelant de décider ce qu'il fait d'un point hors cadre.
  #
  # `to_f` sur l'étendue, et ce n'est pas décoratif : `width_m` est une colonne
  # décimale, donc un `BigDecimal`, et un `BigDecimal` posé dans une colonne
  # jsonb ressort en CHAÎNE. Un tracé enregistré ainsi passe la validation des
  # traits par la petite porte et se rend en NaN au navigateur.
  def scene_point_from_lambert(x, y)
    return nil unless calibrated? && geo["anchor"].present?
    [ 0.5 + (x - geo["anchor"]["x"].to_f) / width_m.to_f,
      0.5 - (y - geo["anchor"]["y"].to_f) / height_m.to_f ]
  end

  # #752 — les coefficients affines WGS84 → scène, pour le tracé live d'un
  # arpentage. nil tant que la scène n'est pas ancrée et calée : sans ancrage,
  # aucun point GPS ne sait où se poser.
  def geo_affine
    return nil unless calibrated? && geo["anchor"].present?
    GeoAffine.for(anchor_x: geo["anchor"]["x"].to_f, anchor_y: geo["anchor"]["y"].to_f,
                  width_m: width_m.to_f, height_m: height_m.to_f)
  end

  # Le réglage fin de l'ancrage. Le GPS d'un drone sans RTK se trompe de 2 à
  # 5 m : aucun calcul ne rattrape ça, seul l'œil le peut, en comparant le fond
  # aux calques. On décale donc le CENTRE de la scène — pas l'image — pour que
  # les calques ET les épingles photo suivent le même référentiel corrigé.
  # Lambert 72 est métrique : un mètre au sol est un mètre en X/Y, l'est étant
  # les X croissants et le nord les Y croissants.
  def nudge_anchor!(dx_m:, dy_m:)
    raise ActiveRecord::RecordInvalid.new(self) unless geo["anchor"].present?
    anchor_and_cache_geo!(lambert_x: geo["anchor"]["x"].to_f + dx_m.to_f,
                          lambert_y: geo["anchor"]["y"].to_f + dy_m.to_f)
  end

  def anchor_and_cache_geo!(lambert_x:, lambert_y:)
    raise ActiveRecord::RecordInvalid.new(self) unless calibrated?
    update!(geo: geo.merge("anchor" => { "x" => lambert_x.to_f, "y" => lambert_y.to_f }))
    bbox = geo_bbox
    grid = WalOnMapClient.fetch_grid(**bbox)
    update!(geo: geo.merge("grid" => grid, "fetched_at" => Time.current.iso8601))
  end

  def contours(equidistance:)
    return [] unless geo_anchored?
    ContourGenerator.generate(geo["grid"], equidistance: equidistance)
  end

  def altitude_range
    return nil unless geo_anchored?
    flat = geo["grid"].flatten
    [ flat.min, flat.max ]
  end
end
