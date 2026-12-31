import { Controller } from "@hotwired/stimulus"

// 2026-10-23 — LA LISEUSE DES CARNETS. Le PDF est dessiné page par page en
// canvas avec PDF.js (vendorisé) : pas de visionneuse du navigateur, donc pas
// de bouton « Télécharger » ni « Imprimer », pas de texte sélectionnable, pas
// de menu contextuel. Les pages se dessinent quand elles approchent de l'écran.
export default class extends Controller {
  static targets = ["pages", "status", "zoom"]
  static values = { url: String, worker: String, loading: String, error: String, pageLabel: String }

  async connect() {
    this.scale = 1
    this.element.addEventListener("contextmenu", this.block)
    try {
      const pdfjs = await import("pdfjs")
      pdfjs.GlobalWorkerOptions.workerSrc = this.workerValue
      this.doc = await pdfjs.getDocument({ url: this.urlValue, withCredentials: true }).promise
      this.statusTarget.hidden = true
      await this.build()
    } catch (error) {
      console.error(error)
      this.statusTarget.textContent = this.errorValue
    }
  }

  disconnect() {
    this.element.removeEventListener("contextmenu", this.block)
    this.observer?.disconnect()
    this.doc?.destroy()
  }

  block = (event) => event.preventDefault()

  zoomIn() { this.setScale(Math.min(this.scale + 0.25, 2.5)) }
  zoomOut() { this.setScale(Math.max(this.scale - 0.25, 0.5)) }

  async setScale(scale) {
    this.scale = scale
    if (this.hasZoomTarget) this.zoomTarget.textContent = `${Math.round(scale * 100)} %`
    await this.build()
  }

  // Une place par page, à la bonne taille, puis le dessin à l'approche.
  async build() {
    this.observer?.disconnect()
    this.pagesTarget.innerHTML = ""
    const width = this.pagesTarget.clientWidth || 800
    this.observer = new IntersectionObserver((entries) => {
      entries.filter((e) => e.isIntersecting).forEach((e) => this.draw(e.target))
    }, { rootMargin: "800px 0px" })

    for (let n = 1; n <= this.doc.numPages; n++) {
      const page = await this.doc.getPage(n)
      const base = page.getViewport({ scale: 1 })
      const fit = Math.min(width / base.width, 1.6) * this.scale
      const slot = document.createElement("div")
      slot.className = "notebook-page"
      slot.dataset.page = n
      slot.dataset.scale = fit
      slot.style.aspectRatio = `${base.width} / ${base.height}`
      slot.style.width = `${base.width * fit}px`
      slot.setAttribute("aria-label", this.pageLabelValue.replace("%{n}", n).replace("%{total}", this.doc.numPages))
      this.pagesTarget.appendChild(slot)
      this.observer.observe(slot)
    }
  }

  async draw(slot) {
    if (slot.dataset.drawn) return
    slot.dataset.drawn = "1"
    const page = await this.doc.getPage(Number(slot.dataset.page))
    const ratio = window.devicePixelRatio || 1
    const viewport = page.getViewport({ scale: Number(slot.dataset.scale) * ratio })
    const canvas = document.createElement("canvas")
    canvas.width = viewport.width
    canvas.height = viewport.height
    slot.appendChild(canvas)
    await page.render({ canvasContext: canvas.getContext("2d"), viewport }).promise
  }
}
