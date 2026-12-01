// #1325 (ISC-1375) — LA POSE D'UN FOND DE PLAN, côté client.
//
// Une scène porte plusieurs fonds, et chacun a sa place : deux clichés de drone
// n'ont jamais le même cadrage. La pose est `scale` (1 = le cadrage d'avant
// #1325), `dx`/`dy` (fractions de scène) et une rotation en degrés.
//
// La chaîne est écrite ICI, une seule fois, et sa jumelle serveur est
// `ConceptBackground#svg_transform` : deux rendus du même fond ne peuvent pas
// diverger. C'est exactement le défaut du 2026-09-10 (le cadrage des tuiles
// recopié à la main, resté en `slice` après le passage en `meet`) — on ne
// recopie pas, on partage.
//
// À pose neutre, la chaîne se réduit à `rotate(θ 800 450)` : aucune scène
// existante ne bouge d'un pixel.
export const WORLD_W = 1600
export const WORLD_H = 900

export function poseOf(element) {
  if (!element) return { scale: 1, dx: 0, dy: 0 }
  const number = (raw, fallback) => {
    const value = Number(raw)
    return Number.isFinite(value) ? value : fallback
  }
  return {
    scale: number(element.dataset.poseScale, 1) || 1,
    dx: number(element.dataset.poseDx, 0),
    dy: number(element.dataset.poseDy, 0)
  }
}

export function poseTransform(pose, degrees) {
  const cx = WORLD_W / 2
  const cy = WORLD_H / 2
  const tx = Math.round(pose.dx * WORLD_W * 1000) / 1000
  const ty = Math.round(pose.dy * WORLD_H * 1000) / 1000
  const scale = Math.round(pose.scale * 1e6) / 1e6
  return `translate(${tx} ${ty}) rotate(${degrees} ${cx} ${cy}) ` +
    `translate(${cx} ${cy}) scale(${scale}) translate(${-cx} ${-cy})`
}

// Repeint un élément (image de fond, couche de tuiles) à la pose donnée, et
// laisse les `data-*` en miroir — c'est là que le canvas relit la géométrie.
export function applyPose(element, pose, degrees) {
  if (!element) return
  element.dataset.poseScale = pose.scale
  element.dataset.poseDx = pose.dx
  element.dataset.poseDy = pose.dy
  element.dataset.rotationDegrees = degrees
  element.setAttribute("transform", poseTransform(pose, degrees))
}
