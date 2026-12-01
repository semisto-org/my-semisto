# 7b.4-V1 T7c (ISC-504, D9) — une version du plan de conception. « Chaque
# version fige le plan (canvas) et les données Terranova — patches,
# compositions, quantités, palette — au même instant. » Le snapshot couvre la
# géométrie et les données métier ; jamais les commentaires ni la caméra.
# La restauration est ADDITIVE côté palette (un specimen ajouté depuis ne
# disparaît pas — rien n'est perdu) et recréative côté canvas.
class DesignVersion < ApplicationRecord
  include Recordable

  KINDS = %w[named auto].freeze
  validates :kind, inclusion: { in: KINDS }

  def named? = kind == "named"
  def kind_label = I18n.t("conceptio.editor.versions.kinds.#{kind}", default: kind)

  def metrics_label
    I18n.t("conceptio.editor.versions.metrics",
           patches: metrics["patches"].to_i,
           area: ActiveSupport::NumberHelper.number_to_rounded(metrics["area_m2"].to_f, precision: 1, strip_insignificant_zeros: true),
           plants: metrics["plants"].to_i)
  end

  # ── Parité interface ↔ API — PRENDRE ET RESTAURER UNE VERSION ───────────
  #
  # Ces deux gestes vivaient dans `Conception::VersionsController` ; l'API les
  # appelle aussi (`POST /api/v1/conception/designs/{id}/versions`,
  # `POST /api/v1/conception/versions/{id}/restore`).

  # Compose une version (prise de vue de la scène) sous la scène, et trace sa
  # création. Rend le recording de la version.
  def self.capture!(concept_recording, kind:, name:, note:, creator:)
    data = capture(concept_recording)
    recording = Recording.compose!(
      bucket: concept_recording.bucket, creator: creator, parent: concept_recording,
      recordable: new(kind: kind, note: note, snapshot: data[:snapshot], metrics: data[:metrics]),
      title: name
    )
    recording.record_event!(actor: creator, action: "created")
    recording
  end

  # T7c (D9) — restauration en 2 temps : le FILET d'abord (l'état courant devient
  # une version auto nommée `filet_name` — rien n'est perdu), puis l'application
  # pour tous, tracée sur la version restaurée.
  def restaurer!(concept_recording, actor:, filet_name:)
    self.class.capture!(concept_recording, kind: "auto", name: filet_name, note: nil, creator: actor)
    restore_into!(concept_recording, actor: actor)
    recording.record_event!(actor: actor, action: "restored")
  end

  # ── Prise de vue ──────────────────────────────────────────────────────
  # `concept_recording` : le Recording de la scène. Le snapshot référence les
  # items de palette par leur id (ref) — la restauration remappe.
  def self.capture(concept_recording)
    concept = concept_recording.recordable
    children = concept_recording.children.active.preload(:recordable)
    patches = children.select { |r| r.recordable_type == "Patch" }
    features = children.select { |r| r.recordable_type == "CanvasFeature" }
    scene_markers = children.select { |r| r.recordable_type == "PlantMarker" }
    palette_items = concept_recording.bucket.recordings.active
                                     .where(recordable_type: "PaletteItem").preload(:recordable)
    lines_by_patch = Recording.active.where(parent_id: patches.map(&:id), recordable_type: "PatchItem")
                              .preload(:recordable).group_by(&:parent_id)
    markers_by_patch = Recording.active.where(parent_id: patches.map(&:id), recordable_type: "PlantMarker")
                                .preload(:recordable).group_by(&:parent_id)

    area_total = 0.0
    plants_total = 0
    patch_dumps = patches.map do |rec|
      p = rec.recordable
      area_total += concept.area_m2_of(p.normalized_area).to_f
      items = (lines_by_patch[rec.id] || []).map do |line|
        plants_total += line.recordable.quantity
        { "palette_item_ref" => line.recordable.palette_item_id, "quantity" => line.recordable.quantity }
      end
      markers = (markers_by_patch[rec.id] || []).map do |m|
        mk = m.recordable
        # #1324 — `diameter_cm` : le houppier attendu fait partie du plan. Sans
        # lui au snapshot, restaurer une version EFFAÇAIT les houppiers — ceux de
        # l'import legacy compris, qui étaient alors les seuls à exister.
        { "x" => mk.x.to_f, "y" => mk.y.to_f, "number" => mk.number, "diameter_cm" => mk.diameter_cm,
          "species_name" => mk.species_name, "palette_item_ref" => mk.palette_item_id }
      end
      { "name" => p.name, "color" => p.color, "state" => p.state,
        "vertices" => p.vertices, "items" => items, "markers" => markers }
    end

    snapshot = {
      "concept" => { "width_m" => concept.width_m&.to_f, "height_m" => concept.height_m&.to_f,
                     "calibration" => concept.calibration },
      "patches" => patch_dumps,
      # F2 — `notes` : ce qu'on a observé (« passage régulier de blaireaux »)
      # fait partie du plan. Sans elle au snapshot, restaurer une version
      # effacerait l'observation en gardant le point.
      "features" => features.map { |f| { "kind" => f.recordable.kind, "name" => f.recordable.name,
                                         "notes" => f.recordable.notes, "geometry" => f.recordable.geometry } },
      "scene_markers" => scene_markers.map { |m| mk = m.recordable
        { "x" => mk.x.to_f, "y" => mk.y.to_f, "number" => mk.number, "diameter_cm" => mk.diameter_cm,
          "species_name" => mk.species_name, "palette_item_ref" => mk.palette_item_id } },
      "palette" => palette_items.map { |r| i = r.recordable
        { "ref" => i.id, "attrs" => i.attributes.slice(*PALETTE_ATTRS) } }
    }
    # F1 — « plants » compte AUSSI les sujets isolés : une version qui annonce
    # 300 plants là où le plan en porte 306 raconte mal l'état qu'elle fige.
    plants_total += scene_markers.count { |m| m.recordable.palette_item_id.present? }
    { snapshot: snapshot,
      metrics: { "patches" => patches.size, "area_m2" => area_total.round(1), "plants" => plants_total } }
  end

  PALETTE_ATTRS = %w[
    name common_name strata status target_density quantity unit_price_cents
    variety_id harvest_months products supplier conditioning lead_time
    planting_period soil_preparation protection pruning first_year_watering
    recurring_care productivity notes
  ].freeze

  # ── Restauration ──────────────────────────────────────────────────────
  # Le canvas (patches, compositions, marqueurs, calques) est REconstruit ;
  # la palette est remise à l'état du snapshot par id — les specimens créés
  # depuis restent (additif). Retourne le nombre d'objets recréés.
  def restore_into!(concept_recording, actor:)
    concept = concept_recording.recordable
    bucket = concept_recording.bucket

    Recording.transaction do
      concept.update!(width_m: snapshot.dig("concept", "width_m"),
                      height_m: snapshot.dig("concept", "height_m"),
                      calibration: snapshot.dig("concept", "calibration") || {})

      # La palette d'abord : remap ref → item vivant (mis à jour ou recréé).
      palette_map = {}
      Array(snapshot["palette"]).each do |dump|
        item = PaletteItem.joins(:recording)
                          .where(recordings: { bucket_id: bucket.id, status: "active" })
                          .find_by(id: dump["ref"])
        if item
          item.update!(dump["attrs"])
        else
          item = PaletteItem.new(dump["attrs"])
          Recording.compose!(bucket: bucket, creator: actor, parent: palette_root(bucket, actor),
                             recordable: item, title: item.display_name)
        end
        palette_map[dump["ref"]] = item
      end

      # Le canvas : tout ce qui vit sous la scène part à la corbeille, puis
      # renaît du snapshot (les fils d'annotations, EUX, restent — hors périmètre).
      concept_recording.children.active
                       .where(recordable_type: %w[Patch CanvasFeature PlantMarker])
                       .find_each { |r| r.children.active.find_each(&:trash!); r.trash! }

      Array(snapshot["patches"]).each do |dump|
        patch_rec = Recording.compose!(bucket: bucket, creator: actor, parent: concept_recording,
                                       recordable: Patch.new(name: dump["name"], color: dump["color"],
                                                             state: dump["state"], vertices: dump["vertices"]),
                                       title: dump["name"])
        Array(dump["items"]).each do |line|
          item = palette_map[line["palette_item_ref"]]
          next unless item
          Recording.compose!(bucket: bucket, creator: actor, parent: patch_rec,
                             recordable: PatchItem.new(palette_item: item, quantity: line["quantity"]), title: nil)
        end
        Array(dump["markers"]).each do |mk|
          Recording.compose!(bucket: bucket, creator: actor, parent: patch_rec,
                             recordable: PlantMarker.new(x: mk["x"], y: mk["y"], number: mk["number"],
                                                         diameter_cm: mk["diameter_cm"],
                                                         species_name: mk["species_name"],
                                                         palette_item_id: palette_map[mk["palette_item_ref"]]&.id),
                             title: nil)
        end
      end
      Array(snapshot["features"]).each do |dump|
        Recording.compose!(bucket: bucket, creator: actor, parent: concept_recording,
                           recordable: CanvasFeature.new(kind: dump["kind"], name: dump["name"],
                                                         notes: dump["notes"], geometry: dump["geometry"]),
                           title: dump["name"].presence)
      end
      Array(snapshot["scene_markers"]).each do |mk|
        Recording.compose!(bucket: bucket, creator: actor, parent: concept_recording,
                           recordable: PlantMarker.new(x: mk["x"], y: mk["y"], number: mk["number"],
                                                       diameter_cm: mk["diameter_cm"],
                                                       species_name: mk["species_name"],
                                                       palette_item_id: palette_map[mk["palette_item_ref"]]&.id),
                           title: nil)
      end
    end
    true
  end

  private

  def palette_root(bucket, creator)
    (bucket.tools.find_by(kind: "palette") || bucket.install_tool!(kind: "palette", creator: creator)).root_recording
  end
end
