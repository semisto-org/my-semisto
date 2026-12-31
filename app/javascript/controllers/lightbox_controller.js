import { Controller } from "@hotwired/stimulus"

// Aperçu en lightbox (Docs & Files, art. 1069) : cliquer une image ou un PDF du
// coffre l'ouvre dans une modale plein écran plutôt que de naviguer/télécharger.
// Échap et clic sur le fond ferment ; ← / → passent d'un aperçu à l'autre.
// Le contrôleur enveloppe les déclencheurs (cible `trigger`, qui porte les
// params url/type/title/download) ET la modale : la liste ordonnée des cibles
// EST l'ordre de navigation, donc l'ordre affiché dans la grille du coffre.
export default class extends Controller {
  //
  // Le chat (PDF joints, `shared/chat_file`) monte le même contrôleur sur un fil
  // qui GRANDIT : une ligne diffusée par Turbo apporte un nouveau déclencheur,
  // d'où le recompte des flèches à chaque arrivée ou départ de cible. Et comme
  // le fil est en `column-reverse` (le plus récent en tête du DOM), `reverse`
  // remet la navigation dans l'ordre de lecture : → va vers le plus récent.
  //
  // La GALERIE d'un chat (Michael, 2026-10-13) : une image du fil (cible
  // `photo`, geste `openPhoto`) s'ouvre avec, sous elle, les vignettes de toutes
  // les images de la conversation (cibles `vignette`, rendues par le serveur
  // dans `strip`). Tant qu'elle est ouverte, ← / → et le compteur parcourent
  // les vignettes, pas les PDF : les images ne sont pas des `trigger`.
  static targets = ["modal", "panel", "image", "frame", "page", "title", "trigger", "nav", "counter", "fullsize", "fullsizeLabel", "download",
                    "photo", "strip", "thumbnail", "template"]
  static values = { reverse: Boolean }

  connect() {
    this.index = 0
    this.gallery = false
    this.refreshNav()
  }

  triggerTargetConnected() { this.refreshNav() }
  triggerTargetDisconnected() { this.refreshNav() }

  // Les flèches et le compteur n'ont pas de sens sur un aperçu isolé.
  refreshNav() {
    const several = (this.gallery ? this.thumbnailTargets : this.triggerTargets).length > 1
    this.navTargets.forEach((el) => { el.hidden = !several })
    if (this.hasCounterTarget) this.counterTarget.hidden = !several
  }

  get triggers() {
    return this.reverseValue ? [...this.triggerTargets].reverse() : this.triggerTargets
  }

  open(event) {
    event.preventDefault()
    // Un navigateur qui ne sait pas afficher un PDF dans la page (Chrome sur
    // Android) montrerait une visionneuse vide : il ouvre le fichier dans un
    // onglet, où son lecteur natif le prend en charge.
    if (event.currentTarget.dataset.lightboxTypeParam === "pdf" && navigator.pdfViewerEnabled === false) {
      window.open(event.currentTarget.dataset.lightboxUrlParam, "_blank", "noopener")
      return
    }
    this.setGalerie(false)
    const from = this.triggers.indexOf(event.currentTarget)
    this.show(from >= 0 ? from : 0)
    this.reveal()
  }

  // Une image du fil : la visionneuse, en mode galerie. Sans galerie rendue
  // (un écran qui ne la monte pas), le lien suit son cours : un onglet.
  openPhoto(event) {
    if (!this.hasStripTarget || event.metaKey || event.ctrlKey || event.shiftKey) return
    event.preventDefault()
    this.completeGallery()
    this.setGalerie(true)
    const key = event.currentTarget.dataset.lightboxKey
    const from = this.thumbnailTargets.findIndex((v) => v.dataset.key === key)
    this.showThumbnail(from >= 0 ? from : 0)
    this.reveal()
  }

  choose(event) {
    this.showThumbnail(this.thumbnailTargets.indexOf(event.currentTarget))
  }

  // Une image arrivée en direct (diffusion Turbo) n'était pas dans la galerie
  // rendue avec la page : elle y entre, au bout, dans l'ordre de lecture.
  completeGallery() {
    if (!this.hasTemplateTarget) return
    const known = new Set(this.thumbnailTargets.map((v) => v.dataset.key))
    const photos = this.reverseValue ? [...this.photoTargets].reverse() : this.photoTargets
    photos.forEach((photo) => {
      const { lightboxCle: key, lightboxUrl: url, lightboxTitle: title, lightboxDownload: download } = photo.dataset
      if (known.has(key)) return
      known.add(key)
      const thumbnail = this.templateTarget.content.firstElementChild.cloneNode(true)
      Object.assign(thumbnail.dataset, { key, url, title: title || "", download: download || "" })
      thumbnail.title = title || ""
      thumbnail.setAttribute("aria-label", photo.querySelector("img")?.alt || title || "")
      thumbnail.querySelector("img").src = url
      this.stripTarget.appendChild(thumbnail)
    })
  }

  setGalerie(on) {
    this.gallery = on
    if (this.hasStripTarget) this.stripTarget.hidden = !on || this.thumbnailTargets.length < 2
    this.refreshNav()
  }

  showThumbnail(i) {
    const thumbnail = this.thumbnailTargets[i]
    if (!thumbnail) return
    this.index = i
    const { url, title, download } = thumbnail.dataset
    if (this.hasTitleTarget) this.titleTarget.textContent = title || ""
    if (this.hasPanelTarget) this.panelTarget.removeAttribute("data-pdf")
    if (this.hasPageTarget) { this.pageTarget.hidden = true; this.pageTarget.src = "" }
    this.frameTarget.hidden = true
    this.frameTarget.src = ""
    this.imageTarget.src = url
    this.imageTarget.alt = title || ""
    this.imageTarget.hidden = false
    if (this.hasFullsizeTarget) this.fullsizeTarget.href = url
    if (this.hasFullsizeLabelTarget) this.fullsizeLabelTarget.textContent = this.fullsizeLabelTarget.dataset.default
    if (this.hasDownloadTarget) {
      this.downloadTarget.href = download || url
      this.downloadTarget.hidden = !download
    }
    if (this.hasCounterTarget) this.counterTarget.textContent = `${i + 1} / ${this.thumbnailTargets.length}`
    this.thumbnailTargets.forEach((v, j) => v.setAttribute("aria-current", j === i ? "true" : "false"))
    thumbnail.scrollIntoView({ block: "nearest", inline: "center" })
  }

  reveal() {
    this.modalTarget.hidden = false
    document.removeEventListener("keydown", this._onKey)
    this._onKey = (e) => {
      if (e.key === "Escape") this.close()
      else if (e.key === "ArrowRight") this.next()
      else if (e.key === "ArrowLeft") this.previous()
    }
    document.addEventListener("keydown", this._onKey)
  }

  // Affiche le i-ème aperçu en lisant ses params sur le déclencheur lui-même,
  // ce qui évite de dupliquer les URLs dans un second jeu de données.
  show(i) {
    const trigger = this.triggers[i]
    if (!trigger) return
    this.index = i
    const { lightboxUrlParam: url, lightboxTypeParam: type, lightboxTitleParam: title,
            lightboxDownloadParam: download, lightboxFullsizeParam: fullsize,
            lightboxFullsizeLabelParam: fullsizeLabel } = trigger.dataset

    if (this.hasTitleTarget) this.titleTarget.textContent = title || ""
    // Un PDF ou un document Google se lit : la visionneuse prend presque tout l'écran.
    if (this.hasPanelTarget) this.panelTarget.toggleAttribute("data-pdf", type === "pdf" || type === "google")
    // Un document Google : sa page d'aperçu, dans un cadre (#1460).
    if (this.hasPageTarget) {
      this.pageTarget.hidden = type !== "google"
      if (type === "google") this.pageTarget.src = url
      else this.pageTarget.src = ""
    }
    if (type === "google") {
      this.frameTarget.hidden = true
      this.frameTarget.src = ""
      this.imageTarget.hidden = true
      this.imageTarget.src = ""
    } else if (type === "pdf") {
      this.frameTarget.src = url
      this.frameTarget.hidden = false
      this.imageTarget.hidden = true
      this.imageTarget.src = ""
    } else {
      this.imageTarget.src = url
      this.imageTarget.alt = title || ""
      this.imageTarget.hidden = false
      this.frameTarget.hidden = true
      this.frameTarget.src = ""
    }
    // « Taille réelle » d'un document Google l'ouvre dans Google, pas sa page d'aperçu.
    if (this.hasFullsizeTarget) this.fullsizeTarget.href = fullsize || url
    if (this.hasFullsizeLabelTarget) {
      this.fullsizeLabelTarget.textContent = fullsizeLabel || this.fullsizeLabelTarget.dataset.default
    }
    if (this.hasDownloadTarget) {
      this.downloadTarget.href = download || url
      this.downloadTarget.hidden = !download
    }
    if (this.hasCounterTarget) this.counterTarget.textContent = `${i + 1} / ${this.triggers.length}`
  }

  next() { this.step(1) }
  previous() { this.step(-1) }

  // Navigation cyclique : au bout de la grille on revient au premier aperçu.
  step(delta) {
    const n = (this.gallery ? this.thumbnailTargets : this.triggers).length
    if (n < 2) return
    const i = (this.index + delta + n) % n
    if (this.gallery) this.showThumbnail(i)
    else this.show(i)
  }

  close() {
    this.modalTarget.hidden = true
    this.imageTarget.src = ""
    this.frameTarget.src = ""
    if (this.hasPageTarget) this.pageTarget.src = ""
    document.removeEventListener("keydown", this._onKey)
  }

  // Fermer si on clique le fond (pas le contenu).
  backdrop(event) {
    if (event.target === this.modalTarget) this.close()
  }
}
