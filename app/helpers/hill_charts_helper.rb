module HillChartsHelper
  # ── La colline (#877 B) ─────────────────────────────────────────────────────
  #
  # AVANT : `48 - sin(πp/100) × 44` — une arche sinusoïdale, symétrique, au
  # sommet relativement pointu et aux départs raides. Elle raconte que le
  # travail démarre vite, culmine brièvement, et finit vite.
  #
  # La colline dit l'inverse, et c'est tout son propos : le début et la fin d'un
  # travail avancent LENTEMENT — on cherche, puis on finit les détails — et le
  # milieu va vite. D'où quatre propriétés, énoncées par Michael le 2026-08-24 :
  # plateau bas au départ · montée qui s'accélère · sommet ARRONDI ET LARGE ·
  # descente qui s'aplatit vers la fin.
  #
  # `smoothstep` (3t² − 2t³) les satisfait toutes les quatre par construction :
  # sa dérivée est NULLE en t=0 et en t=1, ce qui donne un plat au départ et un
  # plat au sommet ; appliquée en miroir sur la seconde moitié, elle donne le
  # plat de fin. Aucun réglage à l'œil : la forme découle des propriétés.
  #
  # Écart mesurable avec l'ancienne courbe, là où le test mord :
  #   p=25  → hauteur 0.50 (smoothstep) contre 0.71 (sinus)
  #   p=12  → hauteur 0.16 contre 0.37
  # Le quart et le douzième sont les abscisses qui séparent une sigmoïde d'une
  # arche ; le sommet, lui, se ressemble et ne prouverait rien.
  BASE_Y = 48.0   # la ligne de sol, dans le viewBox 0..54
  AMPLITUDE = 44.0

  # 3t² − 2t³ sur [0,1] : plate aux deux bouts, raide au milieu.
  def self.smoothstep(t)
    t = t.clamp(0.0, 1.0)
    (3 * t**2) - (2 * t**3)
  end

  # Hauteur relative (0..1) de la colline à l'abscisse `position` (0..100).
  def hill_curve_height(position)
    p = position.to_f.clamp(0.0, 100.0)
    t = p <= 50 ? p / 50.0 : (100.0 - p) / 50.0
    HillChartsHelper.smoothstep(t)
  end

  def hill_curve_y(position)
    (BASE_Y - hill_curve_height(position) * AMPLITUDE).round(2)
  end

  def hill_curve_points
    (0..100).step(2).map { |p| "#{p},#{hill_curve_y(p)}" }.join(" ")
  end
end
