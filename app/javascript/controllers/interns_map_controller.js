import { Controller } from "@hotwired/stimulus"

// 2026-10-27 — la carte des stagiaires de Design Labs : une épingle par
// personne disponible (même dessin que la carte de l'annuaire My Semisto) ;
// un clic sur l'épingle mène à sa carte dans la liste, sous la carte.
export default class extends Controller {
  static targets = ["canvas", "data"]
  static values = { tiles: String, attribution: String }

  async connect() {
    const pins = JSON.parse(this.dataTarget.textContent || "[]")
    const L = await import("leaflet")
    this.map = L.map(this.canvasTarget, { zoomControl: false, scrollWheelZoom: false }).setView([50.5, 4.7], 8)
    L.control.zoom({ position: "bottomright" }).addTo(this.map)
    L.tileLayer(this.tilesValue, { attribution: this.attributionValue, maxZoom: 19 }).addTo(this.map)

    const markers = pins.map((p) => {
      const icon = L.divIcon({ className: "ms-map-pin", html: this.pinHtml(p), iconSize: [40, 52], iconAnchor: [20, 50], popupAnchor: [0, -46] })
      const marker = L.marker([p.lat, p.lng], { icon, title: `${p.name} — ${p.city}` }).addTo(this.map)
      marker.bindTooltip(`${this.esc(p.name)} · ${this.esc(p.city)}`, { direction: "top", offset: [0, -46] })
      marker.on("click", () => document.getElementById(p.anchor)?.scrollIntoView({ behavior: "smooth", block: "start" }))
      return marker
    })
    if (markers.length === 1) this.map.setView(markers[0].getLatLng(), 11)
    if (markers.length > 1) this.map.fitBounds(L.featureGroup(markers).getBounds(), { padding: [50, 50], maxZoom: 12 })
  }

  disconnect() {
    this.map?.remove()
    this.map = null
  }

  pinHtml(p) {
    const inner = p.avatar
      ? `<image href="${this.esc(p.avatar)}" x="7" y="5" width="26" height="26" clip-path="url(#i${p.id})" preserveAspectRatio="xMidYMid slice"/>`
      : `<text x="20" y="22.5" text-anchor="middle" font-size="12.5" font-weight="600" fill="#fff" font-family="Inter, sans-serif">${this.esc(p.initials)}</text>`
    return `<svg width="40" height="52" viewBox="0 0 40 52" xmlns="http://www.w3.org/2000/svg">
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
