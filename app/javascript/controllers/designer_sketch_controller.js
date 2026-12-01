import { Controller } from "@hotwired/stimulus"

// Le croquis de terrain de la carte du Semisto Designer (2026-10-07) : le même
// carnet de terrain que la liste « Mes cartes » du Designer — prairie lavée à
// l'aquarelle, contour au crayon, plantes en taches par strate, eau, surface
// écrite à la main et vraie barre d'échelle. Portage du `sketch.ts` du
// Designer, réduit à ce que la tuile reçoit (contour, plantes, eau).
//
// Les couleurs des strates viennent des jetons du design system
// (`--color-strata-*`), comme la bande de palette juste dessous.
const STRATA = ["canopy", "sub_canopy", "shrub", "herbaceous", "ground_cover", "vine", "root", "aquatic"]
const PENCIL = "#4d4a45"
const INK = "#6b665c"
const WATER = "#6f97b6"
const HAND = '"Caveat", "Bradley Hand", "Segoe Print", cursive'
// L'écriture à la main du Designer (Caveat), chargée la première fois qu'un
// croquis se peint — pas sur chaque page de l'app.
const HAND_FONT_URL = "https://fonts.googleapis.com/css2?family=Caveat:wght@500;600&display=swap"

function loadHandFont() {
  if (document.querySelector(`link[href="${HAND_FONT_URL}"]`)) return
  const link = document.createElement("link")
  link.rel = "stylesheet"
  link.href = HAND_FONT_URL
  document.head.appendChild(link)
}
// Une plante sans envergure connue : un mètre et demi, à la taille d'aujourd'hui.
const PLANT_SPREAD_M = 1.5

function seeded(seed) {
  let s = (seed * 9301 + 49297) % 233280
  return () => (s = (s * 9301 + 49297) % 233280) / 233280
}

function projector(rings, w, h, pad) {
  const pts = rings.flat()
  const lat0 = pts.reduce((sum, p) => sum + p[1], 0) / pts.length
  const k = Math.cos((lat0 * Math.PI) / 180)
  const raw = (p) => [p[0] * 111320 * k, -p[1] * 110540]
  let [x0, x1, y0, y1] = [Infinity, -Infinity, Infinity, -Infinity]
  for (const p of pts) {
    const [x, y] = raw(p)
    x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y)
  }
  const scale = Math.min((w - 2 * pad) / Math.max(x1 - x0, 1), (h - 2 * pad) / Math.max(y1 - y0, 1))
  const ox = (w - scale * (x1 - x0)) / 2
  const oy = (h - scale * (y1 - y0)) / 2
  return { scale, project: (p) => { const [x, y] = raw(p); return [ox + (x - x0) * scale, oy + (y - y0) * scale] } }
}

function densify(pts, step) {
  const out = []
  for (let i = 0; i < pts.length - 1; i++) {
    const [a, b] = [pts[i], pts[i + 1]]
    const n = Math.max(1, Math.round(Math.hypot(b[0] - a[0], b[1] - a[1]) / step))
    for (let j = 0; j < n; j++) out.push([a[0] + ((b[0] - a[0]) * j) / n, a[1] + ((b[1] - a[1]) * j) / n])
  }
  if (pts.length) out.push(pts[pts.length - 1])
  return out
}

function wobblyPath(ctx, pts, rand, amp, close) {
  ctx.beginPath()
  pts.forEach(([x, y], i) => {
    const qx = x + (rand() - 0.5) * amp
    const qy = y + (rand() - 0.5) * amp
    if (i) ctx.lineTo(qx, qy)
    else ctx.moveTo(qx, qy)
  })
  if (close) ctx.closePath()
}

function blob(ctx, x, y, radius, color, rand, alpha) {
  ctx.globalAlpha = alpha
  ctx.fillStyle = color
  for (let layer = 0; layer < 3; layer++) {
    ctx.beginPath()
    const n = 9
    const r = radius * (0.85 + rand() * 0.25)
    for (let j = 0; j <= n; j++) {
      const a = (j / n) * Math.PI * 2
      const q = r * (0.82 + rand() * 0.3)
      const px = x + Math.cos(a) * q + (rand() - 0.5) * radius * 0.15
      const py = y + Math.sin(a) * q
      if (j) ctx.lineTo(px, py)
      else ctx.moveTo(px, py)
    }
    ctx.fill()
  }
  ctx.globalAlpha = 1
}

// La prairie du terrain : un lavis plus sombre au bord, un pigment inégal,
// quelques mouchetures.
function meadow(ctx, outline, rand) {
  ctx.globalAlpha = 0.1
  ctx.fillStyle = "#c2cf45"
  for (let i = 0; i < 3; i++) { wobblyPath(ctx, outline, rand, 3, true); ctx.fill() }
  ctx.save()
  wobblyPath(ctx, outline, rand, 2, true)
  ctx.clip()
  const xs = outline.map((p) => p[0])
  const ys = outline.map((p) => p[1])
  const bx = Math.min(...xs), by = Math.min(...ys)
  const bw = Math.max(...xs) - bx, bh = Math.max(...ys) - by
  const tints = ["#afbd00", "#c2cf45", "#8a917a", "#d3dc8f", "#e5c46b"]
  ctx.globalAlpha = 1
  for (let i = 0; i < 14; i++) {
    const x = bx + rand() * bw, y = by + rand() * bh, r = Math.max(1, (0.15 + rand() * 0.35) * Math.max(bw, bh))
    const g = ctx.createRadialGradient(x, y, 0, x, y, r)
    g.addColorStop(0, `${tints[i % tints.length]}40`)
    g.addColorStop(1, `${tints[i % tints.length]}00`)
    ctx.fillStyle = g
    ctx.fillRect(bx, by, bw, bh)
  }
  ctx.fillStyle = "#6d7a00"
  const specks = Math.min(4000, (bw * bh) / 90)
  for (let i = 0; i < specks; i++) { ctx.globalAlpha = 0.05 + rand() * 0.08; ctx.fillRect(bx + rand() * bw, by + rand() * bh, 1, 1) }
  ctx.restore()
  ctx.globalAlpha = 0.28
  ctx.strokeStyle = "#afbd00"
  ctx.lineWidth = 3.5
  wobblyPath(ctx, outline, rand, 1.5, true)
  ctx.stroke()
  ctx.globalAlpha = 1
}

function niceScale(pxPerMetre, maxPx) {
  let best = 1
  for (const m of [1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000]) if (m * pxPerMetre <= maxPx) best = m
  return best
}

export default class extends Controller {
  static targets = ["canvas"]
  static values = { map: Object }

  connect() {
    this.paint = this.paint.bind(this)
    loadHandFont()
    this.paint()
    document.fonts?.load(`600 16px Caveat`).then(this.paint, () => {})
    this.observer = new ResizeObserver(this.paint)
    this.observer.observe(this.canvasTarget)
  }

  disconnect() {
    this.observer?.disconnect()
  }

  strataColors() {
    const style = getComputedStyle(this.element)
    const fallback = { canopy: "#4d5500", sub_canopy: "#7d8900", shrub: "#afbd00", herbaceous: "#ef9b0d",
      ground_cover: "#a9ae98", vine: "#726b9f", root: "#a05f00", aquatic: "#6f97b6" }
    return Object.fromEntries(STRATA.map((s) => {
      const token = style.getPropertyValue(`--color-strata-${s.replace("_", "-")}`).trim()
      return [s, token || fallback[s]]
    }))
  }

  paint() {
    const canvas = this.canvasTarget
    const map = this.mapValue
    const w = canvas.clientWidth
    const h = canvas.clientHeight
    if (!w || !h) return
    const dpr = Math.min(2, window.devicePixelRatio || 1)
    canvas.width = Math.round(w * dpr)
    canvas.height = Math.round(h * dpr)
    const ctx = canvas.getContext("2d")
    if (!ctx) return
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0)
    ctx.clearRect(0, 0, w, h)
    ctx.lineJoin = "round"
    ctx.lineCap = "round"
    const rand = seeded((map.id || 1) * 7 + 3)
    const rings = (map.boundary || []).filter((r) => r.length > 2)

    if (rings.length === 0) {
      // Pas encore de contour : une ellipse au crayon et ce qu'il reste à faire.
      ctx.strokeStyle = INK
      ctx.setLineDash([4, 5])
      ctx.lineWidth = 1.2
      ctx.beginPath()
      ctx.ellipse(w / 2, h / 2, Math.min(w, h) * 0.32, Math.min(w, h) * 0.24, -0.2, 0, Math.PI * 2)
      ctx.stroke()
      ctx.setLineDash([])
      ctx.textAlign = "center"
      ctx.fillStyle = "#5b5781"
      ctx.font = `600 18px ${HAND}`
      ctx.fillText(map.noOutline || "", w / 2, h / 2 + 6)
      return
    }

    const { scale, project } = projector(rings, w, h, Math.max(18, Math.min(w, h) * 0.12))
    const outlines = rings.map((ring) => densify(ring.map(project), 6))
    outlines.forEach((o) => meadow(ctx, o, rand))

    for (const water of map.water || []) {
      const pts = (water.points || []).map(project)
      if (pts.length < 2) continue
      if (water.polygon) {
        ctx.globalAlpha = 0.35
        ctx.fillStyle = "#7fa7c4"
        for (let i = 0; i < 3; i++) { wobblyPath(ctx, pts, rand, 1.5, true); ctx.fill() }
      } else {
        ctx.globalAlpha = 0.45
        ctx.strokeStyle = WATER
        ctx.lineWidth = 1.4
        wobblyPath(ctx, pts, rand, 0.6, false)
        ctx.stroke()
      }
      ctx.globalAlpha = 1
    }

    // Les plantes, grandes strates d'abord pour que le sous-étage se lise dessus.
    const plants = map.plants || []
    const colors = this.strataColors()
    const plantRand = seeded((map.id || 1) * 13 + 1)
    for (const strata of STRATA) {
      for (const [lng, lat, s] of plants) {
        if (s !== strata) continue
        const [x, y] = project([lng, lat])
        blob(ctx, x, y, Math.max(2.2, (PLANT_SPREAD_M / 2) * scale), colors[s] || colors.shrub, plantRand, s === "canopy" ? 0.2 : 0.28)
      }
    }

    // Le contour au crayon, deux fois, comme un croquis.
    ctx.strokeStyle = PENCIL
    ctx.lineWidth = 0.9
    outlines.forEach((o) => {
      ctx.globalAlpha = 0.75; wobblyPath(ctx, o, rand, 1.1, true); ctx.stroke()
      ctx.globalAlpha = 0.35; wobblyPath(ctx, o, rand, 1.6, true); ctx.stroke()
    })
    ctx.globalAlpha = 1

    // La surface, écrite à la main au milieu, tant que rien n'est planté.
    if (!plants.length && map.area) {
      const extent = (o) => Math.max(...o.map((p) => p[0])) - Math.min(...o.map((p) => p[0])) + Math.max(...o.map((p) => p[1])) - Math.min(...o.map((p) => p[1]))
      const ring = outlines.reduce((a, b) => (extent(b) > extent(a) ? b : a))
      const [cx, cy] = ring.reduce((acc, p) => [acc[0] + p[0] / ring.length, acc[1] + p[1] / ring.length], [0, 0])
      ctx.globalAlpha = 0.8
      ctx.fillStyle = "#4d5500"
      ctx.textAlign = "center"
      ctx.font = `600 ${Math.round(Math.max(15, Math.min(24, w / 16)))}px ${HAND}`
      ctx.fillText(map.area, cx, cy + 6)
      ctx.globalAlpha = 1
    }

    // Une vraie barre d'échelle, lettrée à la main.
    ctx.strokeStyle = INK
    ctx.fillStyle = INK
    ctx.lineWidth = 1
    const metres = niceScale(scale, w * 0.22)
    const len = metres * scale
    const sx = 12, sy = h - 12
    ctx.beginPath()
    ctx.moveTo(sx, sy); ctx.lineTo(sx + len, sy)
    ctx.moveTo(sx, sy - 3); ctx.lineTo(sx, sy + 3)
    ctx.moveTo(sx + len, sy - 3); ctx.lineTo(sx + len, sy + 3)
    ctx.stroke()
    ctx.textAlign = "left"
    ctx.font = `600 14px ${HAND}`
    ctx.fillText(`${metres} m`, sx + len + 6, sy + 4)
  }
}
