# 7b.4-V1 — une zone de plantation du Concept : polygone normalisé, état
# Esquisse/Validé, et une composition (PatchItem, enfants spine) dont les
# QUANTITÉS sont la saisie maître (D5) — la densité se calcule, jamais l'inverse.
class Patch < ApplicationRecord
  include Recordable

  STATES = %w[sketch validated].freeze

  # ISC-569 — la composition et les plants placés d'une zone n'ont pas de vie
  # propre : ils partent avec elle à la corbeille, et en reviennent avec elle.
  # Déclaré ICI et lu par `Recording#trash!`, donc vrai des trois chemins
  # d'écriture — l'éditeur, la corbeille générique du projet, et l'API
  # polymorphe, qui autrement laisserait des enfants actifs sous un parent
  # disparu (mesuré : 1 ligne et 3 marqueurs restés `active`, hors corbeille).
  def self.trashes_children? = true

  validates :name, presence: true
  validates :state, inclusion: { in: STATES }
  validate :vertices_form_a_polygon

  def validated? = state == "validated"
  def state_label = I18n.t("conceptio.patch_states.#{state}", default: state)

  # La scène porteuse — le Patch est un enfant spine du Concept.
  def concept
    parent&.recordable_type == "Concept" ? parent.recordable : nil
  end

  # Aire du polygone en fraction de la scène (formule du lacet sur coordonnées
  # normalisées 0..1). Zéro si le polygone est dégénéré.
  def normalized_area
    pts = vertices
    return 0.0 if pts.size < 3
    sum = pts.each_index.sum do |i|
      x1, y1 = pts[i]
      x2, y2 = pts[(i + 1) % pts.size]
      (x1.to_f * y2.to_f) - (x2.to_f * y1.to_f)
    end
    (sum.abs / 2.0)
  end

  # Surface réelle — nil tant que la scène n'est pas calée (alerte Échelle).
  def area_m2 = concept&.area_m2_of(normalized_area)

  # Lignes de composition actives (PatchItem), via la spine.
  def item_recordings
    recording ? recording.children.active.where(recordable_type: "PatchItem") : Recording.none
  end

  def quantity_total
    PatchItem.where(id: item_recordings.select(:recordable_id)).sum(:quantity)
  end

  # Densité moyenne (plants/m²) — nil sans calibration ou surface nulle.
  def density
    area = area_m2
    return nil if area.nil? || area.zero?
    (quantity_total / area).round(2)
  end

  # T6 (ISC-499) — un point (normalisé) est-il dans le polygone ? Ray casting
  # classique ; sert au semis des marqueurs et à rien d'autre — la géométrie
  # métier (surfaces) passe par le lacet, jamais par ici.
  def contains?(x, y)
    pts = vertices
    return false if pts.size < 3
    inside = false
    j = pts.size - 1
    pts.each_index do |i|
      xi, yi = pts[i].map(&:to_f)
      xj, yj = pts[j].map(&:to_f)
      if (yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi
        inside = !inside
      end
      j = i
    end
    inside
  end

  # Semis assisté (« placer les {n} ») : une grille au pas √(aire/n), bornée à
  # la bbox, filtrée au polygone — déterministe, ajustable ensuite au drag.
  # Compose les marqueurs en ENFANTS SPINE du patch (le lien ligne↔marqueurs
  # est le parent, rien à synchroniser) ; numéros à la suite de l'existant.
  def seed_markers!(palette_item:, count:, creator:)
    return 0 if count < 1
    xs = vertices.map { |p| p[0].to_f }
    ys = vertices.map { |p| p[1].to_f }
    min_x, max_x = xs.min, xs.max
    min_y, max_y = ys.min, ys.max
    step = Math.sqrt(((max_x - min_x) * (max_y - min_y)) / count.to_f).clamp(0.004, 1.0)
    candidates = []
    y = min_y + step / 2
    while y < max_y
      x = min_x + step / 2
      while x < max_x
        candidates << [ x.round(4), y.round(4) ] if contains?(x, y)
        x += step
      end
      y += step
    end
    # Une grille trop lâche pour le compte demandé se resserre d'un cran.
    if candidates.size < count && step > 0.005
      step /= 2
      candidates = []
      y = min_y + step / 2
      while y < max_y
        x = min_x + step / 2
        while x < max_x
          candidates << [ x.round(4), y.round(4) ] if contains?(x, y)
          x += step
        end
        y += step
      end
    end
    next_number = PlantMarker.next_number_for(recording.bucket_id)
    placed = 0
    candidates.first(count).each_with_index do |(x, y2), i|
      Recording.compose!(
        bucket: recording.bucket, creator: creator, parent: recording,
        recordable: PlantMarker.new(x: x, y: y2, number: next_number + i,
                                    species_name: palette_item.display_name, palette_item_id: palette_item.id),
        title: nil
      )
      placed += 1
    end
    placed
  end

  # Les marqueurs placés de ce patch (enfants spine), tous items confondus.
  def marker_recordings
    recording ? recording.children.active.where(recordable_type: "PlantMarker") : Recording.none
  end

  # ── Parité interface ↔ API — LES PLACEMENTS D'UNE LIGNE DE COMPOSITION ─────
  #
  # T6 (ISC-499). Les deux gestes vivaient dans
  # `Conception::PlantMarkersController` ; l'API les appelle aussi.

  # « Placer les {n} » : sème les plants qui MANQUENT à la ligne de cet item
  # (quantité composée − déjà placés). Une ligne absente du patch → RecordNotFound.
  # Rend le nombre de plants posés.
  def place_missing_markers!(palette_item:, creator:)
    line = recording.children.active.where(recordable_type: "PatchItem")
                    .preload(:recordable).find { |r| r.recordable.palette_item_id == palette_item.id }
    raise ActiveRecord::RecordNotFound unless line

    placed = marker_recordings.preload(:recordable).count { |r| r.recordable.palette_item_id == palette_item.id }
    missing = line.recordable.quantity - placed
    missing.positive? ? seed_markers!(palette_item: palette_item, count: missing, creator: creator) : 0
  end

  # Retrait EN BLOC des placements d'une ligne — corbeille spine, un seul geste
  # plutôt que n suppressions à l'unité. Rend le nombre de plants retirés.
  def trash_line_markers!(palette_item_id)
    marker_recordings.preload(:recordable)
                     .select { |r| r.recordable.palette_item_id == palette_item_id.to_i }
                     .each(&:trash!).size
  end

  private

  # Un patch est un polygone : au moins 3 sommets, chacun un couple [x, y]
  # dans 0..1. La règle vit au modèle — l'API polymorphe écrit par le même chemin.
  def vertices_form_a_polygon
    pts = vertices
    unless pts.is_a?(Array) && pts.size >= 3
      errors.add(:vertices, :too_few_points)
      return
    end
    ok = pts.all? do |p|
      p.is_a?(Array) && p.size == 2 && p.all? { |c| c.is_a?(Numeric) && c >= 0 && c <= 1 }
    end
    errors.add(:vertices, :out_of_bounds) unless ok
  end
end
