# 7b.4-V1 — un élément de calque WASPA du Concept : eau (polygone), accès
# (polyligne), structure et faune (points). La géométrie vit en coordonnées
# normalisées 0..1, comme tout le canvas.
#
# F2 (retour de Michael, 2026-08-12) — un élément se DÉCRIT. « J'ai posé un
# point et je veux préciser qu'il s'agit de la présence régulière de blaireaux » :
# `name` est le libellé porté sur le plan, `notes` ce qui n'y tient pas. Sans
# eux, une épingle de faune n'était qu'un point, et la seule façon d'en dire
# quelque chose était de poser un commentaire ancré à côté — un contournement.
class CanvasFeature < ApplicationRecord
  include Recordable

  KINDS = %w[water access structure animal].freeze
  MIN_POINTS = { "water" => 3, "access" => 2, "structure" => 1, "animal" => 1 }.freeze

  validates :kind, inclusion: { in: KINDS }
  validate :geometry_matches_kind

  def points = Array(geometry["points"])
  def kind_label = I18n.t("conceptio.feature_kinds.#{kind}", default: kind)

  # Ce qui s'écrit sur le plan et dans la spine (titre du recording, recherche,
  # activité, corbeille) : le libellé du designer quand il l'a donné, la nature
  # de l'élément sinon — jamais un blanc.
  def display_label = name.presence || kind_label

  # L'ancre de l'étiquette sur la scène, en coordonnées normalisées : le point
  # pour structure/faune, le centre de l'emprise pour une surface ou une ligne.
  def label_anchor
    pts = points
    return nil if pts.empty?
    return pts.first if pts.size == 1
    xs = pts.map { |p| p[0].to_f }
    ys = pts.map { |p| p[1].to_f }
    [ (xs.min + xs.max) / 2, (ys.min + ys.max) / 2 ]
  end

  private

  # La règle par nature d'élément vit au modèle : un plan d'eau exige un
  # polygone (≥ 3 points), un accès une ligne (≥ 2), structure et faune un
  # point unique — et chaque point reste dans la scène (0..1).
  def geometry_matches_kind
    return if kind.blank? # l'inclusion parle déjà
    pts = points
    min = MIN_POINTS.fetch(kind, 1)
    exact_one = %w[structure animal].include?(kind)

    if !pts.is_a?(Array) || pts.size < min || (exact_one && pts.size != 1)
      errors.add(:geometry, :wrong_point_count)
      return
    end
    ok = pts.all? do |p|
      p.is_a?(Array) && p.size == 2 && p.all? { |c| c.is_a?(Numeric) && c >= 0 && c <= 1 }
    end
    errors.add(:geometry, :out_of_bounds) unless ok
  end
end
