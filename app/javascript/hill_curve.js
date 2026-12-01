// La colline, côté navigateur — LA MÊME que `HillChartsHelper` côté serveur.
//
// #1035 : les deux contrôleurs du hill chart calculaient encore
// `48 - sin(πp/100) * 44`, l'arche sinusoïdale d'avant #877, pendant que le
// serveur dessinait une `smoothstep`. Un point glissé se posait donc à une
// hauteur, puis se re-rendait à une autre au rechargement — l'écart vaut
// 0,21 de hauteur relative à p=25, soit 9 unités de viewBox. Une seule
// formule, importée par les deux contrôleurs, ne peut plus diverger.
const BASE_Y = 48.0
const AMPLITUDE = 44.0
const VIEWBOX_H = 54.0

// 3t² − 2t³ sur [0,1] : plate aux deux bouts, raide au milieu.
export function smoothstep(t) {
  const c = Math.min(1, Math.max(0, t))
  return 3 * c * c - 2 * c * c * c
}

export function curveY(position) {
  const p = Math.min(100, Math.max(0, Number(position)))
  const t = p <= 50 ? p / 50 : (100 - p) / 50
  return BASE_Y - smoothstep(t) * AMPLITUDE
}

// La hauteur en POURCENTAGE du cadre : les points et leurs étiquettes sont des
// éléments HTML posés sur le SVG étiré, pas des `<circle>` dans son repère.
export function topPercent(position) {
  return (curveY(position) / VIEWBOX_H) * 100
}

// L'ancrage de l'étiquette près des bords — mêmes seuils que le partiel
// `hill_charts/_hill.html.erb`, sinon un point glissé changerait d'ancrage au
// rechargement.
const ANCHORS = ["translate-x-0", "items-start", "-translate-x-full", "items-end", "-translate-x-1/2", "items-center"]

export function anchorLabel(label, position) {
  label.classList.remove(...ANCHORS)
  if (position < 20) label.classList.add("translate-x-0", "items-start")
  else if (position > 80) label.classList.add("-translate-x-full", "items-end")
  else label.classList.add("-translate-x-1/2", "items-center")
}

// Pose un point (et son étiquette éventuelle) à sa position sur la colline.
export function placeDot(dot, label, position) {
  const p = Math.min(100, Math.max(0, Math.round(position)))
  const top = `${topPercent(p).toFixed(3)}%`
  if (dot) {
    dot.style.left = `${p}%`
    dot.style.top = top
    dot.dataset.position = p
  }
  if (label) {
    label.style.left = `${p}%`
    label.style.top = top
    anchorLabel(label, p)
  }
  return p
}
