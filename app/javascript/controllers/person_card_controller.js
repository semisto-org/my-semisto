import { Controller } from "@hotwired/stimulus"

// LA FICHE D'UNE PERSONNE, EN PANNEAU FLOTTANT (2026-10-06).
//
// Posé UNE fois par le layout, sur un hôte vide. Il écoute tout le document :
// n'importe quel lien `a[data-person-card]` — une @mention dans un message, le
// nom ou l'avatar de l'auteur — ouvre la fiche au lieu de naviguer. Le lien
// reste un vrai lien : sans JavaScript, ou au Cmd/Ctrl-clic, il mène à la fiche
// en page.
//
// Au survol de la souris (2026-10-28, Michael), la fiche s'ouvre sans clic,
// après un court temps d'arrêt — un nom qu'on ne fait que traverser ne
// l'ouvre pas — et se referme quand la souris quitte le nom ET la fiche. Le
// chemin du nom vers la fiche ne la ferme pas : on peut y aller cliquer
// « Envoyer un message ». Un clic l'ÉPINGLE : elle reste alors ouverte
// jusqu'au clic ailleurs ou à Échap, comme avant. Le doigt et le clavier ne
// survolent pas : pour eux, rien ne change.
//
// L'écoute est en phase de CAPTURE : Turbo Drive lit les clics en bulle et
// ignore un clic déjà `defaultPrevented`, si bien que la fiche s'ouvre sans
// que la page parte.
//
// Placement : sous le déclencheur, retournée au-dessus s'il n'y a pas la place,
// contrainte à la fenêtre. Sous 640 px, c'est une feuille posée en bas d'écran
// sur un voile — un panneau ancré à un mot n'a pas de sens au pouce.
export default class extends Controller {
  static EDGE_MARGIN = 8
  static MOBILE = 640
  static HOVER_DELAY = 350
  static EXIT_DELAY = 250

  connect() {
    this.onClick = this.onClick.bind(this)
    this.onKey = this.onKey.bind(this)
    this.close = this.close.bind(this)
    this.follow = this.follow.bind(this)
    this.onHover = this.onHover.bind(this)
    this.onExit = this.onExit.bind(this)
    document.addEventListener("click", this.onClick, true)
    document.addEventListener("pointerover", this.onHover, true)
    document.addEventListener("pointerout", this.onExit, true)
    document.addEventListener("scroll", this.follow, true)
    document.addEventListener("keydown", this.onKey)
    document.addEventListener("turbo:before-visit", this.close)
    document.addEventListener("turbo:before-cache", this.close)
    window.addEventListener("resize", this.close)
  }

  disconnect() {
    document.removeEventListener("click", this.onClick, true)
    document.removeEventListener("pointerover", this.onHover, true)
    document.removeEventListener("pointerout", this.onExit, true)
    document.removeEventListener("scroll", this.follow, true)
    document.removeEventListener("keydown", this.onKey)
    document.removeEventListener("turbo:before-visit", this.close)
    document.removeEventListener("turbo:before-cache", this.close)
    window.removeEventListener("resize", this.close)
    this.close()
  }

  onClick(event) {
    const open = this.element.firstElementChild
    // Un clic DANS une fiche ouverte au survol l'épingle aussi.
    if (open && open.contains(event.target)) {
      if (this.hover) this.pin()
      return
    }

    const link = event.target.closest?.("a[data-person-card]")
    if (!link) {
      if (open) this.close()
      return
    }
    if (event.button > 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return

    event.preventDefault()
    event.stopPropagation()
    clearTimeout(this.wait)
    if (this.trigger === link) {
      // Ouverte (ou en route) au survol : le clic l'épingle, il ne la ferme pas.
      if (this.hover) return this.pin()
      if (open) return this.close()
    }
    this.open(link)
  }

  onHover(event) {
    if (event.pointerType !== "mouse" || window.innerWidth < this.constructor.MOBILE) return
    const open = this.element.firstElementChild
    if (open && open.contains(event.target)) return clearTimeout(this.closing)

    const link = event.target.closest?.("a[data-person-card]")
    if (!link) return
    clearTimeout(this.closing)
    if (this.trigger === link) return
    clearTimeout(this.wait)
    this.wait = setTimeout(() => {
      if (this.trigger === link || (this.trigger && !this.hover)) return
      this.open(link, { hover: true })
    }, this.constructor.HOVER_DELAY)
  }

  onExit(event) {
    if (event.pointerType !== "mouse") return
    const open = this.element.firstElementChild
    const link = event.target.closest?.("a[data-person-card]")
    const fromRecord = open && open.contains(event.target)
    if (!link && !fromRecord) return

    const toward = event.relatedTarget
    if (toward && (link?.contains(toward) || open?.contains(toward) || this.trigger?.contains(toward))) return
    clearTimeout(this.wait)
    if (!this.hover) return
    clearTimeout(this.closing)
    this.closing = setTimeout(() => { if (this.hover) this.close() }, this.constructor.EXIT_DELAY)
  }

  pin() {
    this.hover = false
    clearTimeout(this.closing)
    const carte = this.element.querySelector("[data-testid='person-card']")
    carte?.setAttribute("tabindex", "-1")
    carte?.focus({ preventScroll: true })
  }

  onKey(event) {
    if (event.key === "Escape" && this.element.firstElementChild) {
      event.preventDefault()
      const back = this.trigger
      this.close()
      back?.focus()
    }
  }

  async open(link, { hover = false } = {}) {
    this.close()
    this.trigger = link
    this.hover = hover
    const token = (this.token = Symbol())
    let html
    try {
      const response = await fetch(link.href, { headers: { "X-Requested-With": "XMLHttpRequest", Accept: "text/html" } })
      if (!response.ok) throw new Error(response.status)
      html = await response.text()
    } catch {
      // Au survol, un échec reste muet : on ne quitte pas la page sans clic.
      if (this.token === token && !this.hover) window.location.href = link.href
      return
    }
    if (this.token !== token) return

    const mobile = window.innerWidth < this.constructor.MOBILE
    const container = document.createElement("div")
    container.dataset.testid = "person-card-popover"
    container.className = mobile
      ? "fixed inset-0 z-[70] flex items-end justify-center bg-loam-950/40 p-3 pb-[max(0.75rem,env(safe-area-inset-bottom))]"
      : "fixed z-[70]"
    container.innerHTML = html
    if (mobile) {
      // Toucher le voile ferme ; la fiche elle-même prend toute la largeur.
      container.addEventListener("click", (e) => { if (e.target === container) this.close() })
      container.firstElementChild?.classList.add("!w-full", "max-w-sm")
    }
    this.element.replaceChildren(container)
    if (!mobile) this.place(container, link)

    // Au survol, le focus reste où il est : on ne fait que regarder.
    if (!this.hover) this.pin()
  }

  place(container, link) {
    const m = this.constructor.EDGE_MARGIN
    const anchorEl = link.getBoundingClientRect()
    const box = container.getBoundingClientRect()
    const below = anchorEl.bottom + m + box.height <= window.innerHeight - m
    const above = anchorEl.top - m - box.height >= m
    let top = below || !above ? anchorEl.bottom + m : anchorEl.top - m - box.height
    let left = anchorEl.left
    // Ni dessous ni dessus : à côté du nom plutôt que par-dessus, pour que la
    // souris qui l'a ouverte ne se retrouve pas sous la fiche.
    if (!below && !above && anchorEl.right + m + box.width <= window.innerWidth - m) {
      left = anchorEl.right + m
      top = anchorEl.top + anchorEl.height / 2 - box.height / 2
    }
    top = Math.max(m, Math.min(top, window.innerHeight - m - box.height))
    left = Math.max(m, Math.min(left, window.innerWidth - m - box.width))
    container.style.top = `${top}px`
    container.style.left = `${left}px`
  }

  // Tant qu'elle est ouverte, la fiche suit son déclencheur quand le fil défile
  // (un message qui arrive fait bouger la conversation sous elle).
  follow() {
    const container = this.element.firstElementChild
    if (!container || !this.trigger || container.classList.contains("inset-0")) return
    cancelAnimationFrame(this.image)
    this.image = requestAnimationFrame(() => {
      if (this.trigger?.isConnected) this.place(container, this.trigger)
      else this.close()
    })
  }

  close() {
    clearTimeout(this.wait)
    clearTimeout(this.closing)
    this.token = null
    this.trigger = null
    this.hover = false
    this.element.replaceChildren()
  }
}
