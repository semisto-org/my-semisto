import { Controller } from "@hotwired/stimulus"

// ISC-1387/1388 (#1326) — LA CARTE PUBLIQUE, CÔTÉ NAVIGATEUR.
//
// Pan/zoom à la molette, au pincement et aux boutons, plus l'ouverture de la
// fiche d'un plant. Rien d'autre : ce n'est PAS l'éditeur, et il n'a rien à
// faire ici — pas d'outils, pas de calques, pas de sauvegarde, pas de cable.
//
// La caméra suit EXACTEMENT la convention du canvas de l'éditeur
// (`translate(x y) scale(s)` sur un monde 1600×900), pour que le bouton
// « Utiliser la vue actuelle » du panneau de publication puisse recopier la vue
// de l'éditeur sans conversion. C'est la convention qui est partagée, pas le
// code : l'éditeur pèse 2 200 lignes de gestes d'écriture, et en importer une
// ligne ferait entrer tout le reste dans la page publique.
export default class extends Controller {
  static targets = [ "svg", "world", "sheet", "frame" ]
  static values = { camera: Object }

  static WORLD_W = 1600
  static WORLD_H = 900
  static MIN_SCALE = 0.4
  static MAX_SCALE = 12
  static DRAG_SLOP = 4

  connect() {
    const start = this.hasCameraValue ? this.cameraValue : {}
    this.home = { x: Number(start.x) || 0, y: Number(start.y) || 0, s: this.clamp(Number(start.s) || 1) }
    this.cam = { ...this.home }
    this.pointers = new Map()
    this.apply()
  }

  // ── La caméra ────────────────────────────────────────────────────────────

  clamp(scale) {
    return Math.min(this.constructor.MAX_SCALE, Math.max(this.constructor.MIN_SCALE, scale))
  }

  apply() {
    this.worldTarget.setAttribute("transform", `translate(${this.cam.x} ${this.cam.y}) scale(${this.cam.s})`)
  }

  // Zoomer AUTOUR d'un point du monde : c'est ce qui fait qu'un zoom à la
  // molette garde sous le curseur ce qu'on regardait.
  zoomAround(point, factor) {
    const next = this.clamp(this.cam.s * factor)
    if (next === this.cam.s) return
    this.cam.x = point.x - ((point.x - this.cam.x) * next) / this.cam.s
    this.cam.y = point.y - ((point.y - this.cam.y) * next) / this.cam.s
    this.cam.s = next
    this.apply()
  }

  zoomIn() { this.zoomAround(this.viewportCenter(), 1.25) }
  zoomOut() { this.zoomAround(this.viewportCenter(), 0.8) }

  resetCamera() {
    this.cam = { ...this.home }
    this.apply()
  }

  viewportCenter() {
    const rect = this.svgTarget.getBoundingClientRect()
    return this.toWorld(rect.left + rect.width / 2, rect.top + rect.height / 2)
  }

  // Un point écran → le repère du SVG (1600×900), avant la caméra.
  toWorld(clientX, clientY) {
    const rect = this.svgTarget.getBoundingClientRect()
    const scale = Math.min(rect.width / this.constructor.WORLD_W, rect.height / this.constructor.WORLD_H)
    const offsetX = (rect.width - this.constructor.WORLD_W * scale) / 2
    const offsetY = (rect.height - this.constructor.WORLD_H * scale) / 2
    return {
      x: (clientX - rect.left - offsetX) / scale,
      y: (clientY - rect.top - offsetY) / scale
    }
  }

  // ── Les gestes ───────────────────────────────────────────────────────────

  wheel(event) {
    event.preventDefault()
    this.zoomAround(this.toWorld(event.clientX, event.clientY), event.deltaY < 0 ? 1.12 : 0.89)
  }

  pointerDown(event) {
    this.pointers.set(event.pointerId, { x: event.clientX, y: event.clientY })
    this.dragged = false
    this.origin = { x: event.clientX, y: event.clientY }
    this.camAtStart = { ...this.cam }
    this.pinchStart = this.pointers.size === 2 ? this.pinchDistance() : null
  }

  pointerMove(event) {
    if (!this.pointers.has(event.pointerId)) return
    this.pointers.set(event.pointerId, { x: event.clientX, y: event.clientY })

    if (this.pointers.size >= 2) {
      if (!this.pinchStart) this.pinchStart = this.pinchDistance()
      const now = this.pinchDistance()
      if (this.pinchStart > 0 && now > 0) {
        this.dragged = true
        const center = this.pinchCenter()
        this.zoomAround(this.toWorld(center.x, center.y), now / this.pinchStart)
        this.pinchStart = now
      }
      return
    }

    const dx = event.clientX - this.origin.x
    const dy = event.clientY - this.origin.y
    if (Math.abs(dx) + Math.abs(dy) > this.constructor.DRAG_SLOP) this.dragged = true
    if (!this.dragged) return

    const rect = this.svgTarget.getBoundingClientRect()
    const scale = Math.min(rect.width / this.constructor.WORLD_W, rect.height / this.constructor.WORLD_H)
    this.cam.x = this.camAtStart.x + dx / scale
    this.cam.y = this.camAtStart.y + dy / scale
    this.apply()
  }

  pointerUp(event) {
    this.pointers.delete(event.pointerId)
    if (this.pointers.size < 2) this.pinchStart = null
  }

  pinchDistance() {
    const [ a, b ] = Array.from(this.pointers.values())
    return Math.hypot(a.x - b.x, a.y - b.y)
  }

  pinchCenter() {
    const [ a, b ] = Array.from(this.pointers.values())
    return { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }
  }

  // ── La fiche ─────────────────────────────────────────────────────────────
  //
  // Le clic est intercepté ici, et pas laissé à Turbo : une ancre SVG n'est pas
  // une `HTMLAnchorElement` (son `href` est un `SVGAnimatedString`), et Turbo ne
  // la suit pas dans un frame. Le lien reste un vrai lien — sans JavaScript, il
  // ouvre la page pleine de la fiche.
  openSheet(event) {
    if (this.dragged) { event.preventDefault(); return }
    const url = event.currentTarget.dataset.url
    if (!url || !this.hasFrameTarget) return

    event.preventDefault()
    this.frameTarget.src = url
    this.sheetTarget.classList.remove("hidden")
  }

  closeSheet() {
    if (!this.hasSheetTarget) return
    this.sheetTarget.classList.add("hidden")
    if (this.hasFrameTarget) {
      this.frameTarget.removeAttribute("src")
      this.frameTarget.innerHTML = ""
    }
  }
}
