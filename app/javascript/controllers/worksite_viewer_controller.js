import { Controller } from "@hotwired/stimulus"

// 7b.4-V1.x T8 (ISC-530/531, D13) — la visionneuse et le survol synchronisé.
//
// Deux gestes, et rien de plus : survoler une vignette allume son épingle sur le
// plan (et l'inverse), cliquer ouvre la visionneuse. La navigation y est
// CIRCULAIRE (la dernière ramène à la première) — sinon on croit l'album coupé.
export default class extends Controller {
  static targets = ["dialog", "image", "video", "caption", "meta", "counter", "data", "immichLink",
                    "links", "linkAssetField", "detections", "detectAssetField", "detectButton",
                    "stage", "box"]

  connect() {
    this.mediaItems = JSON.parse(this.dataTarget.dataset.media || "[]")
    this.index = 0
    this.onKey = (e) => this.key(e)
    // Échap ferme un <dialog> EN DIRECT, sans passer par notre `close()` : la
    // vidéo continuerait de jouer derrière et `.is-open` resterait collée. On
    // intercepte `cancel` pour que toute fermeture emprunte le même chemin
    // (même motif que `modal_controller`).
    if (this.hasDialogTarget) this.dialogTarget.addEventListener("cancel", this.onCancel)
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKey)
    if (this.hasDialogTarget) this.dialogTarget.removeEventListener("cancel", this.onCancel)
    if (this.closeTimeout) clearTimeout(this.closeTimeout)
  }

  onCancel = (event) => {
    event.preventDefault()
    this.close()
  }

  // Plan ↔ liste : le même média s'allume des deux côtés.
  highlight(event) {
    const id = event.currentTarget.dataset.mediaId
    this.nodesFor(id).forEach((n) => n.classList.add("ring-2", "ring-brand-500", "bg-brand-50"))
    this.nodesFor(id).forEach((n) => { const c = n.querySelector("circle"); if (c) c.setAttribute("r", 14) })
  }

  unhighlight(event) {
    const id = event.currentTarget.dataset.mediaId
    this.nodesFor(id).forEach((n) => n.classList.remove("ring-2", "ring-brand-500", "bg-brand-50"))
    this.nodesFor(id).forEach((n) => { const c = n.querySelector("circle"); if (c) c.setAttribute("r", 9) })
  }

  nodesFor(id) { return Array.from(this.element.querySelectorAll(`[data-media-id="${CSS.escape(id)}"]`)) }

  // ISC-927 — `.tn-modal` N'EST PAS QU'UN STYLE, C'EST UNE MACHINE À ÉTATS.
  // La classe maison porte le `margin: auto` qui centre (le preflight Tailwind
  // v4 écrase celui de la feuille UA), mais `motion/modals.css` la pose aussi à
  // `opacity: 0; transform: scale(…)` et n'en sort QUE sur `.is-open`. Prendre
  // la classe sans son pilote donnait une visionneuse parfaitement centrée et
  // parfaitement invisible — mesuré, pas supposé. On reprend donc le double
  // `requestAnimationFrame` de `modal_controller` : la première frame fait
  // PEINDRE l'état de départ, la seconde bascule ; avec une seule, les deux se
  // fondent parfois dans la même frame et rien ne bouge.
  open(event) {
    const id = event.currentTarget.dataset.mediaId
    const found = this.mediaItems.findIndex((m) => m.id === id)
    this.index = found >= 0 ? found : 0
    this.paint()
    if (this.closeTimeout) {
      clearTimeout(this.closeTimeout)
      this.closeTimeout = null
    }
    this.dialogTarget.classList.remove("is-closing")
    this.dialogTarget.showModal()
    requestAnimationFrame(() => {
      requestAnimationFrame(() => this.dialogTarget.classList.add("is-open"))
    })
    document.addEventListener("keydown", this.onKey)
  }

  // `dialog.close()` retire `[open]` IMMÉDIATEMENT : la boîte disparaîtrait
  // avant que `.is-closing` n'ait joué. On retarde donc la fermeture réelle du
  // temps de la transition, lu depuis le token pour rester synchronisé s'il
  // bouge — et 0 ms en mouvement réduit, sinon le <dialog> piégerait le focus
  // sans plus rien montrer.
  close() {
    const dialog = this.dialogTarget
    if (!dialog.open || dialog.classList.contains("is-closing")) return
    // Une vidéo laissée en lecture derrière une modale fermée continue de jouer
    // — et de tirer des octets à travers le relais.
    this.stopVideo()
    document.removeEventListener("keydown", this.onKey)
    dialog.classList.remove("is-open")
    dialog.classList.add("is-closing")
    this.closeTimeout = setTimeout(() => {
      dialog.classList.remove("is-closing")
      dialog.close()
      this.closeTimeout = null
    }, this.closeDurationMs())
  }

  closeDurationMs() {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return 0
    const raw = getComputedStyle(document.documentElement).getPropertyValue("--duration-quick")
    const ms = parseFloat(raw)
    return Number.isFinite(ms) ? ms : 150
  }

  stopVideo() {
    if (!this.hasVideoTarget) return
    this.videoTarget.pause()
    this.videoTarget.removeAttribute("src")
    this.videoTarget.load()
  }

  next() { this.index = (this.index + 1) % this.mediaItems.length; this.paint() }
  prev() { this.index = (this.index - 1 + this.mediaItems.length) % this.mediaItems.length; this.paint() }

  key(event) {
    if (event.key === "ArrowRight") this.next()
    else if (event.key === "ArrowLeft") this.prev()
    else if (event.key === "Escape") this.close()
  }

  paint() {
    const m = this.mediaItems[this.index]
    if (!m) return

    // ISC-928 — une vidéo se rend comme une vidéo. On échange les deux surfaces
    // plutôt que d'en superposer une morte : `hidden` porte `display: none` par
    // la feuille UA, donc l'inactive ne prend ni place ni clic.
    this.stopVideo()
    const video = m.video && m.source
    this.imageTarget.hidden = video
    if (this.hasVideoTarget) this.videoTarget.hidden = !video
    if (video) {
      this.videoTarget.poster = m.thumb
      this.videoTarget.src = m.source
    } else {
      this.imageTarget.src = m.thumb
      this.imageTarget.alt = m.caption || ""
    }

    // ISC-929 — une photo sans légende le DIT (invite grise) au lieu de laisser
    // un vide dont on ne sait pas s'il est un blanc ou une panne.
    const caption = (m.caption || "").trim()
    this.captionTarget.textContent = caption || this.dataTarget.dataset.noCaptionLabel
    this.captionTarget.classList.toggle("text-loam-800", caption !== "")
    this.captionTarget.classList.toggle("font-semibold", caption !== "")
    this.captionTarget.classList.toggle("text-loam-400", caption === "")
    this.captionTarget.classList.toggle("italic", caption === "")

    // ISC-929 — le lien vise l'ASSET : « Modifier la légende dans Immich » doit
    // tomber sur LA photo qu'on regarde, pas sur l'album.
    if (this.hasImmichLinkTarget) this.immichLinkTarget.href = m.immich || "#"

    this.metaTarget.textContent = [ m.taken_at, m.duration, this.dataTarget.dataset.placedLabel ]
      .filter(Boolean).join(" · ")
    this.counterTarget.textContent = this.dataTarget.dataset.counterTemplate
      .replace("{i}", this.index + 1).replace("{n}", this.mediaItems.length)

    this.paintLinks(m)
    this.paintDetections(m)
  }

  // ISC-931 (#1051) — CE QUE MONTRE LA PHOTO COURANTE.
  //
  // Les listes sont TOUTES rendues par le serveur, une par photo, et cachées :
  // elles portent des formulaires (jeton CSRF, confirmation, libellés i18n) que
  // ce contrôleur n'a aucun moyen de fabriquer sans recopier des chaînes
  // françaises dans du JS. Il n'a donc qu'un geste — montrer la bonne — et un
  // second, poser l'identifiant de la photo dans le formulaire d'ajout, qui est
  // unique pour tout l'album.
  //
  // `hidden` et non une classe utilitaire : l'attribut porte `display: none` par
  // la feuille UA, donc une liste masquée ne prend ni place ni clic, et rien ne
  // dépend de l'ordre des couches Tailwind.
  paintLinks(media) {
    this.linksTargets.forEach((list) => {
      list.hidden = list.dataset.assetId !== media.id
    })
    if (this.hasLinkAssetFieldTarget) this.linkAssetFieldTarget.value = media.id
  }

  // Le bloc de la photo courante vient d'être REMPLACÉ par un `turbo_stream`
  // (une détection qu'on vient de lancer). Il arrive visible et à jour, mais le
  // libellé du bouton, lui, vit en dehors : sans ce rappel, il resterait sur
  // « Détecter les espèces » alors que la photo est désormais analysée.
  detectionsTargetConnected(block) {
    if (!this.mediaItems) return
    const current = this.mediaItems[this.index]
    if (current && block.dataset.assetId === current.id) this.paintDetections(current)
  }

  // ── #1327 (ISC-1396) — LES DÉTECTIONS DE LA PHOTO COURANTE ──────────────
  //
  // Même division du travail que pour les rattachements : les blocs sont rendus
  // par le serveur (formulaires, jetons CSRF, libellés français), ce contrôleur
  // ne fait que montrer le bon, poser l'identifiant de la photo dans le bouton
  // « Détecter » et CHOISIR son libellé parmi les deux que l'ERB lui a donnés en
  // `data-*`. Aucune chaîne de français ne vit dans ce fichier.
  paintDetections(media) {
    let current = null
    this.detectionsTargets.forEach((block) => {
      const sien = block.dataset.assetId === media.id
      block.hidden = !sien
      if (sien) current = block
    })
    if (this.hasDetectAssetFieldTarget) this.detectAssetFieldTarget.value = media.id
    if (this.hasDetectButtonTarget) {
      const alreadyDone = current && current.dataset.detected === "true"
      const d = this.detectButtonTarget.dataset
      this.detectButtonTarget.value = alreadyDone ? d.rerunLabel : d.detectLabel
    }
    this.hideBox()
  }

  // ── LA BOÎTE D'UNE DÉTECTION, AU SURVOL ────────────────────────────────
  //
  // POURQUOI CE CALCUL PLUTÔT QU'UN POURCENTAGE. La `bbox` est en fractions de
  // l'IMAGE ; l'image est en `object-contain` dans une boîte plus large, donc
  // elle est centrée avec des bandes vides sur deux côtés. Un rectangle posé en
  // pourcentages du CONTENEUR tomberait à côté de la plante — d'autant plus
  // loin que la photo est panoramique. On reconstruit donc la boîte réellement
  // peinte à partir du rapport naturel de l'image, ce que seul le navigateur
  // connaît.
  showBox(event) {
    const raw = event.currentTarget.dataset.bbox
    if (!raw || !this.hasBoxTarget || !this.hasStageTarget) return
    const [x, y, w, h] = raw.split(",").map(Number)
    if ([x, y, w, h].some((v) => !Number.isFinite(v))) return

    this.requestedBox = [x, y, w, h]
    this.drawBox()
  }

  // SUR UNE PAGE FROIDE, L'IMAGE N'EST PAS ENCORE MESURÉE. `painted()` a besoin
  // de `naturalWidth`, que le navigateur ne connaît qu'une fois l'aperçu reçu —
  // et l'aperçu passe par Terranova, qui va lui-même le chercher chez Immich.
  // Abandonner là (ce que faisait la première version) laissait le survol SANS
  // EFFET : aucun rectangle, aucune explication, et il fallait ressortir de la
  // ligne puis y revenir pour retenter. On retient donc la boîte demandée et on
  // la dessine dès que l'image a chargé. Attrapé par le banc système au premier
  // passage à froid, pas déduit.
  drawBox() {
    if (!this.requestedBox || !this.hasBoxTarget) return

    const frame = this.painted()
    if (!frame) {
      this.imageTarget.addEventListener("load", () => this.drawBox(), { once: true })
      return
    }

    const [x, y, w, h] = this.requestedBox
    const box = this.boxTarget
    box.style.left = `${frame.left + x * frame.width}px`
    box.style.top = `${frame.top + y * frame.height}px`
    box.style.width = `${Math.max(w * frame.width, 4)}px`
    box.style.height = `${Math.max(h * frame.height, 4)}px`
    box.hidden = false
  }

  // Oublier la boîte demandée fait partie du geste : sans ça, une image qui
  // finit de charger APRÈS que la souris est ressortie repeindrait un rectangle
  // que plus personne ne survole.
  hideBox() {
    this.requestedBox = null
    if (this.hasBoxTarget) this.boxTarget.hidden = true
  }

  // La boîte réellement peinte par `object-contain`, en pixels, relative au
  // conteneur. `null` tant que l'image n'a pas ses dimensions naturelles.
  painted() {
    const img = this.imageTarget
    const nw = img.naturalWidth
    const nh = img.naturalHeight
    const cw = img.clientWidth
    const ch = img.clientHeight
    if (!nw || !nh || !cw || !ch) return null

    const scale = Math.min(cw / nw, ch / nh)
    const width = nw * scale
    const height = nh * scale
    return { left: img.offsetLeft + (cw - width) / 2, top: img.offsetTop + (ch - height) / 2, width, height }
  }
}
