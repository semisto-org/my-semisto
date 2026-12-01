# ISC-602 — un calque de croquis de la scène Concept : les notes de terrain
# dessinées à main levée sur le plan (crayon, tablette graphique, souris).
# Enfant spine du Concept, comme Patch et CanvasFeature.
#
# `strokes` est un tableau de traits vectoriels :
#   { "tool" => "pen"|"marker", "color" => "#rrggbb", "size" => Float,
#     "points" => [[x, y, pression], …] }
# Coordonnées normalisées 0..1 (la scène fait 1600×900), pression 0..1 —
# enregistrée par point pour que la largeur du trait suive le stylet. Le rendu
# (lissage, contour à largeur variable) est entièrement client : le serveur ne
# fait foi que sur la DONNÉE, jamais sur des pixels.
class SketchLayer < ApplicationRecord
  include Recordable

  # #752 — d'où vient le trait : la main (`sketch`) ou les pieds (`track`, un
  # arpentage GPS converti). Le genre ne change RIEN à la forme de la donnée —
  # un tracé est un croquis comme un autre, il hérite du panneau des calques, de
  # l'œil, du renommage, de la gomme et de la corbeille. Il ne sert qu'à dire à
  # l'écran (et à l'API) ce que ce calque raconte.
  KINDS = %w[sketch track].freeze

  TOOLS = %w[pen marker].freeze
  COLOR_FORMAT = /\A#\h{6}\z/
  # Le nuancier proposé par la barre du crayon — du vocabulaire produit, pas du
  # style : il vit ici et la vue l'itère (le lint d'échelle visuelle interdit
  # les couleurs écrites à la main dans une vue). L'API accepte tout hex :
  # le nuancier propose, il ne borne pas.
  INKS = %w[#1a1a1a #ffffff #d64545 #ef9b0d #ffd43b #1f6b46 #2a6fdb #5b5781].freeze
  # Bornes de salubrité : un calque de terrain chargé reste très en deçà — ces
  # plafonds n'existent que pour qu'une boucle client folle ne gonfle pas la
  # base ni le payload servi à tous les collaborateurs.
  MAX_STROKES = 2_000
  MAX_POINTS = 6_000
  SIZE_RANGE = (0.5..60.0)

  validates :name, presence: true, length: { maximum: 80 }
  # #751 — l'UUID que le navigateur donne à un calque né hors ligne, et qui rend
  # son rejeu idempotent. Borné et unique ; absent pour tous les calques créés
  # en ligne, qui n'en ont pas besoin.
  validates :client_uid, length: { maximum: 64 }, uniqueness: true, allow_nil: true
  validates :kind, inclusion: { in: KINDS }
  validate :strokes_are_sound

  def display_label = name

  def track? = kind == "track"

  private

  # La règle de forme vit au modèle, comme la géométrie de CanvasFeature :
  # l'API polymorphe et le canvas passent par la même porte.
  def strokes_are_sound
    unless strokes.is_a?(Array) && strokes.size <= MAX_STROKES
      errors.add(:strokes, :invalid)
      return
    end
    return if strokes.all? { |stroke| sound_stroke?(stroke) }
    errors.add(:strokes, :invalid)
  end

  def sound_stroke?(stroke)
    return false unless stroke.is_a?(Hash)
    return false unless TOOLS.include?(stroke["tool"])
    return false unless stroke["color"].to_s.match?(COLOR_FORMAT)
    return false unless stroke["size"].is_a?(Numeric) && SIZE_RANGE.cover?(stroke["size"])
    points = stroke["points"]
    return false unless points.is_a?(Array) && points.size.between?(1, MAX_POINTS)
    points.all? do |p|
      p.is_a?(Array) && p.size == 3 &&
        p.all? { |c| c.is_a?(Numeric) } &&
        p[0].between?(0, 1) && p[1].between?(0, 1) && p[2].between?(0, 1)
    end
  end
end
