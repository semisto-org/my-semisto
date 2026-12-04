import { Controller } from "@hotwired/stimulus"

// 2026-10-27 : la carte des stagiaires de Design Labs : une épingle par
// personne disponible (même dessin que la carte de l'annuaire My Semisto) ;
// un clic sur l'épingle mène à sa carte dans la liste, sous la carte.
// 2026-12-04 : chaque épingle est au point de la COMMUNE de la personne (le
// serveur n'envoie rien de plus précis). Des épingles qui se chevaucheraient à
// l'écran (même commune, ou communes voisines à ce zoom) se rangent en grille
// autour du premier point, jamais plus large que la carte, et la carte se
// décale pour que la grille y tienne. Le dessin se refait à chaque zoom.
const PIN_W = 44 // la cible : 44 px de large, l'épingle de 40 px centrée
const PIN_H = 52
const ROW_H = 56
const MARGIN = 8

export default class extends Controller {
  static targets = ["canvas", "data"]
  static values = { tiles: String, attribution: String }

  async connect() {
    this.pins = JSON.parse(this.dataTarget.textContent || "[]")
    const L = await import("leaflet")
    this.L = L
    this.map = L.map(this.canvasTarget, { zoomControl: false, scrollWheelZoom: false }).setView([50.5, 4.7], 8)
    L.control.zoom({ position: "bottomright" }).addTo(this.map)
    L.tileLayer(this.tilesValue, { attribution: this.attributionValue, maxZoom: 19 }).addTo(this.map)
    this.layer = L.layerGroup().addTo(this.map)
    this.map.on("zoomend resize", () => this.draw())

    const points = this.pins.map((p) => [p.lat, p.lng])
    // Sans animation : un recadrage animé finirait APRÈS le décalage qui fait tenir la grille, et l'annulerait.
    if (points.length === 1) this.map.setView(points[0], 11, { animate: false })
    if (points.length > 1) this.map.fitBounds(L.latLngBounds(points), { padding: [50, 50], maxZoom: 12, animate: false })
    this.draw()
  }

  disconnect() {
    this.map?.remove()
    this.map = null
  }

  // Les groupes d'épingles qui se chevaucheraient au zoom courant, dans l'ordre
  // reçu. Une grille prend de la place : deux groupes dont les grilles se
  // toucheraient n'en font qu'un, jusqu'à ce qu'aucune ne se touche plus.
  groups(cols) {
    let groups = []
    this.pins.forEach((p) => {
      const pt = this.map.latLngToLayerPoint([p.lat, p.lng])
      const near = groups.find((g) => Math.abs(g.pt.x - pt.x) < PIN_W && Math.abs(g.pt.y - pt.y) < PIN_H)
      if (near) near.pins.push(p)
      else groups.push({ pt, at: p, pins: [p] })
    })
    const box = (g) => {
      const c = Math.max(1, Math.min(cols, g.pins.length))
      const rows = Math.ceil(g.pins.length / c)
      const w = c * PIN_W
      const h = (rows - 1) * ROW_H + PIN_H
      return { l: g.pt.x - w / 2, r: g.pt.x + w / 2, t: g.pt.y - PIN_H - (h - PIN_H) / 2, b: g.pt.y + (h - PIN_H) / 2 }
    }
    let merged = true
    while (merged) {
      merged = false
      outer: for (let i = 0; i < groups.length; i++) {
        for (let j = i + 1; j < groups.length; j++) {
          const a = box(groups[i])
          const b = box(groups[j])
          if (a.l < b.r && b.l < a.r && a.t < b.b && b.t < a.b) {
            groups[i].pins.push(...groups[j].pins)
            groups = groups.filter((_, k) => k !== j)
            merged = true
            break outer
          }
        }
      }
    }
    return groups
  }

  // Une grille centrée sur le point, au plus `cols` colonnes : [dx, dy] par épingle.
  grid(n, cols) {
    const c = Math.max(1, Math.min(cols, n))
    const rows = Math.ceil(n / c)
    return Array.from({ length: n }, (_, i) => [
      Math.round(((i % c) - (c - 1) / 2) * PIN_W),
      Math.round((Math.floor(i / c) - (rows - 1) / 2) * ROW_H)
    ])
  }

  draw() {
    if (!this.map) return
    const L = this.L
    // L'épingle qui a le focus, retrouvée par son id une fois redessinée : un
    // zoom ou un redimensionnement ne doit pas renvoyer le focus à la page.
    const active = document.activeElement
    const focusedId = active instanceof HTMLElement && this.canvasTarget.contains(active) ? active.dataset.pinId : null
    let toFocus = null
    this.layer.clearLayers()
    const cols = Math.max(1, Math.floor((this.canvasTarget.clientWidth - 2 * MARGIN) / PIN_W))
    let biggest = null
    this.groups(cols).forEach((g) => {
      const icons = []
      this.grid(g.pins.length, cols).forEach(([dx, dy], i) => {
        const p = g.pins[i]
        const icon = L.divIcon({ className: "ms-map-pin", html: this.pinHtml(p), iconSize: [PIN_W, PIN_H], iconAnchor: [PIN_W / 2 - dx, PIN_H - 2 - dy] })
        const marker = L.marker([g.at.lat, g.at.lng], { icon, title: `${p.name}, ${p.place}` }).addTo(this.layer)
        marker.bindTooltip(`${this.esc(p.name)} · ${this.esc(p.place)}`, { direction: "top", offset: [dx, dy - 46] })
        marker.on("click", () => document.getElementById(p.anchor)?.scrollIntoView({ behavior: "smooth", block: "start" }))
        const el = marker.getElement()
        if (el) {
          el.dataset.pinId = String(p.id)
          if (focusedId && el.dataset.pinId === focusedId) toFocus = el
          icons.push(el)
        }
      })
      if (g.pins.length > 1 && (!biggest || g.pins.length > biggest.length)) biggest = icons
    })
    toFocus?.focus({ preventScroll: true })
    // Mesuré à l'image suivante : les épingles viennent d'être posées.
    if (biggest) requestAnimationFrame(() => this.map && this.fit(biggest))
  }

  // Décale la carte pour que la plus grande grille y tienne entière, avec une marge.
  fit(icons) {
    const box = this.canvasTarget.getBoundingClientRect()
    const rects = icons.map((el) => el.getBoundingClientRect())
    const axis = (min, max, start, end) => {
      if (max - min > end - start - 2 * MARGIN) return (min + max) / 2 - (start + end) / 2
      if (min < start + MARGIN) return min - (start + MARGIN)
      if (max > end - MARGIN) return max - (end - MARGIN)
      return 0
    }
    const dx = Math.round(axis(Math.min(...rects.map((r) => r.left)), Math.max(...rects.map((r) => r.right)), box.left, box.right))
    const dy = Math.round(axis(Math.min(...rects.map((r) => r.top)), Math.max(...rects.map((r) => r.bottom)), box.top, box.bottom))
    if (dx || dy) this.map.panBy([dx, dy], { animate: false })
  }

  pinHtml(p) {
    const inner = p.avatar
      ? `<image href="${this.esc(p.avatar)}" x="7" y="5" width="26" height="26" clip-path="url(#i${p.id})" preserveAspectRatio="xMidYMid slice"/>`
      : `<text x="20" y="22.5" text-anchor="middle" font-size="12.5" font-weight="600" fill="#fff" font-family="Inter, sans-serif">${this.esc(p.initials)}</text>`
    return `<svg width="40" height="52" viewBox="0 0 40 52" xmlns="http://www.w3.org/2000/svg" style="display:block;margin:0 auto">
      <defs><clipPath id="i${p.id}"><circle cx="20" cy="18" r="13"/></clipPath></defs>
      <path d="M20 51S37 30.5 37 18A17 17 0 1 0 3 18C3 30.5 20 51 20 51Z" fill="${p.color}" stroke="#fff" stroke-width="2.5"/>
      <circle cx="20" cy="18" r="13" fill="${p.avatar ? "#ffffff" : p.color}"/>
      ${inner}
    </svg>`
  }

  esc(value) {
    return String(value ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c])
  }
}
