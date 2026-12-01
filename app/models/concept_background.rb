# #1325 (ISC-1372→1375) — UN FOND DE PLAN DE LA SCÈNE.
#
# Michael, 2026-09-19 : « j'ai un autre fond qui est la vue drone de l'automne
# 2025, puis encore un autre qui est la vue drone de 2026, et pouvoir choisir mon
# fond en fonction de ce que je suis en train de faire ».
#
# Ce modèle porte tout ce que `Concept` portait au singulier — l'image et ses deux
# variantes, la pyramide de tuiles (#709), l'orientation, les métadonnées de vol —
# plus ce que la liste rend nécessaire : un NOM, un RANG et une POSE.
#
# ── PAS UN RECORDABLE, ET C'EST UNE DÉCISION ────────────────────────────────
#
# Un fond est un RÉGLAGE de la scène, au même titre que la calibration : on ne le
# commente pas, on ne l'@mentionne pas, on ne le cherche pas, on ne le met pas à la
# corbeille. Le faire entrer dans la spine lui donnerait six comportements dont
# aucun n'a de sens, et ferait grossir `Recording.recordable_types` d'un type que
# l'API devrait alors savoir créer.
#
# ── LA POSE, ET POURQUOI ELLE EXISTE ────────────────────────────────────────
#
# La calibration dit ce que le monde 1600×900 représente en mètres ; une image y
# est slice/meet-fittée. Deux clichés de drone n'ont JAMAIS le même cadrage : sans
# pose propre, les plants posés sur le premier tomberaient à côté sur le second.
# La pose est donc la place du fond DANS la scène — et c'est le fond qui vient aux
# plants, jamais l'inverse : `scale`, `dx`, `dy` (fractions de scène) et `rotation`
# ne touchent pas un seul objet du canvas.
class ConceptBackground < ApplicationRecord
  belongs_to :concept

  # Les mêmes deux niveaux qu'avant, aux mêmes réglages — ce ne sont pas les
  # mégaoctets qui coûtent au navigateur, ce sont les PIXELS DÉCODÉS (4 octets
  # chacun quelle que soit la compression). Mesuré : une image de 132 Mpx réclame
  # 0,49 Go de RAM ; à 4096 px elle en réclame 59 Mo pour un rendu identique.
  #
  #   · `display` — la vue d'ensemble, légère, celle qu'on charge toujours
  #   · `detail`  — chargée seulement quand on zoome vraiment
  #
  # Les transformations sont IDENTIQUES à celles que portait `Concept#background` :
  # c'est ce qui fait que la migration de #1325, qui déplace l'attachement sans
  # toucher au blob, retrouve les variantes déjà calculées (le digest de variation
  # est indexé sur le blob).
  has_one_attached :image do |attachable|
    attachable.variant :display, resize_to_limit: [ 2048, 2048 ],
                                 format: :webp, saver: { quality: 82 }, preprocessed: true
    attachable.variant :detail, resize_to_limit: [ 8192, 8192 ],
                                format: :webp, saver: { quality: 80 }, preprocessed: true
  end

  # #709 — un TIFF pyramidal tuilé, en UN SEUL blob : libvips fait de l'accès
  # aléatoire dessus, donc servir une tuile ne décode jamais l'ortho entière.
  has_one_attached :pyramid

  scope :ordered, -> { order(:position, :id) }

  before_validation :assign_position, on: :create

  validates :name, length: { maximum: 120 }

  # ── Le nom ────────────────────────────────────────────────────────────────
  # Jamais vide à l'écran : une ligne de liste sans libellé n'est pas cliquable
  # par quelqu'un qui hésite entre deux vues de drone.
  def display_name = name.presence || I18n.t("conceptio.editor.backgrounds.untitled")

  # ── L'image servie ────────────────────────────────────────────────────────
  #
  # `variable?` ne juge que le CONTENT-TYPE : un JPEG tronqué le passe haut la
  # main, puis la génération lève et l'URL de représentation répond 500 — page sans
  # fond, journaux pleins. On exige donc une analyse réussie : des dimensions
  # connues prouvent que le décodeur a su lire le fichier.
  def source(level = :display)
    return nil unless image.attached?
    transformable? ? image.variant(level) : image
  end

  def transformable?
    image.attached? && image.variable? && image.blob.metadata["width"].to_i.positive?
  end

  # Le détail ne vaut d'être proposé que si l'original a des pixels à donner —
  # sous 2048 px, `display` porte déjà toute l'image.
  def detail_useful? = transformable? && image.blob.metadata["width"].to_i > 2048

  # ── L'orientation ─────────────────────────────────────────────────────────
  # La scène est nord-haut par construction ; un cliché de drone est pris au cap
  # du vol. C'est donc l'image qu'on tourne pour rejoindre la scène.
  #
  # La rotation ne touche PAS la calibration : une rotation conserve les longueurs,
  # donc px_per_m reste vrai.
  def rotated? = rotation.to_f.nonzero?.present?

  def rotate!(degrees:) = update!(rotation: self.class.normalize_rotation(degrees))

  def self.normalize_rotation(degrees) = (degrees.to_f % 360).round(1)

  # ── LA POSE ───────────────────────────────────────────────────────────────
  #
  # Neutre = le cadrage d'aujourd'hui (`scale` 1, aucun décalage) : une scène
  # migrée rend exactement ce qu'elle rendait avant #1325.
  NEUTRAL_POSE = { "scale" => 1.0, "dx" => 0.0, "dy" => 0.0 }.freeze
  # Un fond dix fois trop grand ou dix fois trop petit n'est plus un fond, c'est
  # une saisie fausse : on borne plutôt que d'accepter une scène illisible.
  SCALE_RANGE = (0.05..20.0).freeze
  # Un décalage de plus d'une scène entière sort le fond du cadre — même raison.
  OFFSET_RANGE = (-2.0..2.0).freeze

  def pose_scale = clamp(pose["scale"], SCALE_RANGE, NEUTRAL_POSE["scale"])
  def pose_dx = clamp(pose["dx"], OFFSET_RANGE, NEUTRAL_POSE["dx"])
  def pose_dy = clamp(pose["dy"], OFFSET_RANGE, NEUTRAL_POSE["dy"])

  def neutral_pose? = pose_scale == 1.0 && pose_dx.zero? && pose_dy.zero?

  def pose_state = { "scale" => pose_scale, "dx" => pose_dx, "dy" => pose_dy }

  # L'écriture passe TOUJOURS par ici : le client n'est pas une source de vérité,
  # et un `scale` nul ferait disparaître le fond sans rien dire.
  def update_pose!(scale: nil, dx: nil, dy: nil, rotation: nil)
    next_pose = {
      "scale" => clamp(scale.nil? ? pose_scale : scale, SCALE_RANGE, pose_scale),
      "dx" => clamp(dx.nil? ? pose_dx : dx, OFFSET_RANGE, pose_dx),
      "dy" => clamp(dy.nil? ? pose_dy : dy, OFFSET_RANGE, pose_dy)
    }
    attrs = { pose: next_pose }
    attrs[:rotation] = self.class.normalize_rotation(rotation) unless rotation.nil?
    update!(attrs)
  end

  def reset_pose! = update!(pose: NEUTRAL_POSE.dup, rotation: 0)

  # Le nom d'un fond : nettoyé et borné à 120 caractères, par l'écran comme par l'API.
  def rename!(nom) = update!(name: nom.to_s.strip.first(120))

  # #1325 — l'ORDRE se change par ÉCHANGE avec le voisin (`"up"` / `"down"`),
  # jamais en écrivant un rang absolu venu du client : deux fonds peuvent porter
  # le même `position`, et un rang recopié depuis une page déjà affichée est un
  # rang qui a vieilli. La liste ENTIÈRE est renumérotée : après ce geste,
  # `position` vaut le rang, et l'ordre ne dépend plus de l'`id` en départage.
  # Au modèle depuis la parité interface ↔ API (l'écran et l'API réordonnent).
  def move!(direction)
    list = concept.backgrounds.ordered.to_a
    index = list.index { |b| b.id == id }
    return if index.nil?

    target = direction.to_s == "up" ? index - 1 : index + 1
    return if target.negative? || target >= list.size

    list[index], list[target] = list[target], list[index]
    self.class.transaction { list.each_with_index { |b, rank| b.update!(position: rank) } }
  end

  # Le `transform` SVG du groupe de fond, dans le repère de la scène.
  #
  # L'ordre compte : on translate d'abord (le décalage est une donnée de scène),
  # puis on tourne autour du centre, puis on met à l'échelle autour du centre. À
  # pose neutre, la chaîne se réduit à la `rotate(θ 800 450)` d'avant #1325 — c'est
  # ce qui garantit qu'aucune scène existante ne bouge d'un pixel.
  def svg_transform
    cx = Concept::WORLD_W / 2
    cy = Concept::WORLD_H / 2
    "translate(#{(pose_dx * Concept::WORLD_W).round(3)} #{(pose_dy * Concept::WORLD_H).round(3)}) " \
      "rotate(#{rotation.to_f} #{cx} #{cy}) " \
      "translate(#{cx} #{cy}) scale(#{pose_scale.round(6)}) translate(#{-cx} #{-cy})"
  end

  # ── LA POSE AUTOMATIQUE D'UN CLICHÉ GÉORÉFÉRENCÉ ──────────────────────────
  #
  # Quand la scène est ancrée et que le cliché porte son point Lambert + sa largeur
  # au sol, la pose se CALCULE : centre → `dx`/`dy`, largeur au sol / largeur de
  # scène → `scale`, cap du vol → `rotation`. Elle est PROPOSÉE, jamais imposée :
  # le GPS d'un drone sans RTK se trompe de 2 à 5 m, et l'œil voit mieux.
  #
  # nil quand on ne sait pas — on ne fabrique jamais une pose fausse.
  def suggested_pose
    return nil unless concept.geo_anchored? && concept.calibrated?
    lambert = drone_lambert
    width_m = drone_scene_width_m.to_f
    return nil unless lambert.is_a?(Hash) && lambert["x"].present? && lambert["y"].present?
    return nil unless width_m.positive?

    point = concept.scene_point_from_lambert(lambert["x"].to_f, lambert["y"].to_f)
    return nil if point.nil?

    { "scale" => (width_m / concept.width_m.to_f).round(4),
      "dx" => (point[0] - 0.5).round(4), "dy" => (point[1] - 0.5).round(4),
      "rotation" => self.class.normalize_rotation(drone_north_rotation || 0) }
  end

  # ── Ce que le cliché disait de lui-même ───────────────────────────────────
  # Lu une fois, à l'attachement : les métadonnées ne changent plus ensuite.
  def drone_hint = drone.presence || {}
  def drone_north_rotation = drone_hint["north_rotation"]
  def drone_lambert = drone_hint["lambert"]
  def drone_oblique? = drone_hint.key?("nadir") && !drone_hint["nadir"]
  # L'échelle que le vol propose : la largeur au sol de ce que la scène montre.
  def drone_scene_width_m = drone_hint["scene_width_m"]
  def drone_altitude_m = drone_hint["altitude"]

  # ── La pyramide de tuiles (#709) ──────────────────────────────────────────
  # Le seuil : on tuile quand la variante `detail` ne peut PLUS porter la pleine
  # résolution. Méthode de classe pour être surchargeable en test (fabriquer une
  # ortho de 8193 px en fixture coûterait des secondes par test).
  def self.tile_threshold = 8192

  def tiling_worthwhile?
    return false unless transformable?
    md = image.blob.metadata
    [ md["width"].to_i, md["height"].to_i ].max > self.class.tile_threshold
  end

  # La garde anti-obsolescence : une pyramide ne sert que si elle a été faite À
  # PARTIR de l'image actuellement attachée.
  def tiled?
    tiles["state"] == "ready" && image.attached? &&
      tiles["source_blob_id"] == image.blob.id && pyramid.attached?
  end

  # Le job a été enfilé mais rien ne l'a exécuté. C'est un cas RÉEL :
  # `config/puma.rb` ne lance le superviseur Solid Queue que si
  # `SOLID_QUEUE_IN_PUMA` est posé, et cette variable n'est définie nulle part.
  STALE_PENDING_AFTER = 10.minutes

  def tiles_pending? = tiles["state"] == "pending"

  def tiles_stalled?
    return false unless tiles_pending?
    enqueued = tiles["enqueued_at"].presence && Time.zone.parse(tiles["enqueued_at"])
    enqueued.nil? || enqueued < STALE_PENDING_AFTER.ago
  rescue ArgumentError # horodatage illisible : on considère la file en panne
    true
  end

  # ── L'arrivée d'une image ─────────────────────────────────────────────────
  #
  # À faire dès qu'une image arrive, avant tout affichage. L'analyse est
  # normalement asynchrone — mais tant qu'elle n'a pas eu lieu les dimensions sont
  # inconnues, donc `transformable?` répond non et l'ORIGINAL est servi. Sur une
  # ortho de 80 Mo, cette fenêtre suffirait à écrouler le premier affichage. On la
  # ferme tout de suite : lire l'en-tête d'une image de 132 Mpx coûte 12 ms.
  def prepare!
    return unless image.attached?
    image.blob.analyze unless image.blob.analyzed?
    remember_drone_metadata!
    precompute_display_variant!
    reset_pyramid!
  end

  # La pyramide est un ENRICHISSEMENT, jamais un préalable : tant que le job n'a
  # pas fini, l'éditeur se comporte exactement comme avant. Appelé à CHAQUE
  # attachement : c'est ici que l'ancienne pyramide est purgée.
  def reset_pyramid!
    pyramid.purge_later if pyramid.attached?
    unless tiling_worthwhile?
      update!(tiles: {})
      return
    end
    update!(tiles: { "state" => "pending", "source_blob_id" => image.blob.id,
                     "enqueued_at" => Time.current.iso8601 })
    BackgroundPyramidJob.perform_later(id)
  end

  # La version d'affichage est générée ICI, dans la requête d'upload, et non
  # laissée au job de fond : mesuré en prod sur une ortho de 72 Mo, le premier
  # affichage attendait une minute pendant que la variante se fabriquait sous lui.
  def precompute_display_variant!
    return unless transformable?
    image.variant(:display).processed
  rescue StandardError => e
    Rails.logger.warn("ConceptBackground##{id} variante display: #{e.class} #{e.message}")
  end

  def remember_drone_metadata!
    return unless image.attached?
    data = DroneMetadata.extract(image.blob)
    update!(drone: data ? data.to_h : {})
  end

  private

  def assign_position
    self.position = (concept&.backgrounds&.maximum(:position) || -1) + 1 if position.to_i.zero?
  end

  def clamp(value, range, fallback)
    return fallback if value.nil? || value.to_s.strip.empty?
    Float(value).clamp(range.first, range.last).round(4)
  rescue ArgumentError, TypeError
    fallback
  end
end
