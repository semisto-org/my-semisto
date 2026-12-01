import { Controller } from "@hotwired/stimulus"

// ISC-930 (#1051) — POSER À LA MAIN UNE PHOTO QUI N'A PAS DE POSITION.
//
// Une photo sans coordonnées disparaissait du plan sans que rien ne le dise. Le
// tiroir la nomme ; ce contrôleur porte le geste qui la place, et rien d'autre :
// il ne connaît ni Immich, ni la visionneuse. Il remplit trois champs
// (identifiant, x, y) et soumet le formulaire — la position est écrite par le
// serveur, sur la scène, et la page revient avec l'épingle à sa place.
//
// DEUX CHEMINS POUR UN MÊME DÉPÔT, et ce n'est pas du luxe :
//   · le GLISSER — on presse la vignette, on traîne, on lâche sur le plan ;
//     c'est le geste qu'on essaie d'abord devant un plan ;
//   · le PORTER-PUIS-POSER — une simple pression prend la photo, une pression
//     sur le plan la dépose. C'est le seul qui marche au doigt sur un téléphone
//     tenu d'une main (prouvé au banc par un vrai `touchstart`), et le seul qui
//     se joue au clavier (Entrée, puis Entrée).
// Les deux finissent dans `place()` : une seule vérité, deux entrées.
//
// LES COORDONNÉES SE LISENT SUR LA BOÎTE DU SVG, pas sur le viewBox : le plan
// est fluide (`w-full`), sa largeur à l'écran n'a rien à voir avec ses 1600
// unités. On rend donc une FRACTION (0..1) — le repère dans lequel la scène
// range déjà ses enfants, et celui que le serveur borne à son tour.
export default class extends Controller {
  static targets = ["plan", "surface", "preview", "form", "assetField", "xField", "yField",
                    "banner", "bannerLabel", "data"]

  // Au-delà de ce déplacement, on tient un GLISSEMENT et non un clic. En deçà,
  // le doigt qui tremble ne doit pas transformer une prise en dépôt raté.
  static SEUIL_GLISSEMENT = 6

  connect() {
    // Le témoin de branchement. Un clic tiré avant que Stimulus n'ait connecté
    // ce contrôleur part dans le vide, et l'échec se lit bien plus loin — « le
    // plan ne dépose rien » — au lieu de « la prise n'a pas eu lieu ». Le banc
    // attend ce témoin plutôt que de rejouer des clics en espérant.
    this.element.dataset.worksitePlacementReady = "1"
    this.assetId = null
    this.onMove = (e) => this.pointerMove(e)
    this.onUp = (e) => this.pointerUp(e)
    this.onKey = (e) => { if (e.key === "Escape") this.cancel() }
  }

  disconnect() {
    this.detacherLesEcoutes()
  }

  // ── Prendre ───────────────────────────────────────────────────────────────
  //
  // LE MÊME GESTE ENTRE PAR DEUX ÉVÉNEMENTS, et il faut les deux.
  // `pointerdown` ouvre le glissement — c'est lui qui peut suivre le pointeur.
  // `click` couvre ce que `pointerdown` ne voit pas : la touche Entrée sur un
  // `<button>` (le navigateur n'émet alors AUCUN événement de pointeur), et les
  // clics synthétiques. Sur un vrai clic les deux passent, dans cet ordre, sur
  // la MÊME vignette : la seconde prise est donc idempotente, elle ré-arme ce
  // qui est déjà armé.
  grab(event) {
    if (!this.hasPlanTarget) return
    const bouton = event.currentTarget
    if (bouton.disabled) return
    // Un `pointerdown` non annulé déclencherait la sélection de texte, et le
    // navigateur prendrait le glissement pour un vrai « drag » d'image.
    event.preventDefault()

    this.assetId = bouton.dataset.assetId
    this.glisse = false
    this.armer(bouton.dataset.caption || "")
    if (event.type !== "pointerdown") return

    this.origine = { x: event.clientX, y: event.clientY }
    document.addEventListener("pointermove", this.onMove)
    document.addEventListener("pointerup", this.onUp)
  }

  // La surface, la cible et le plan n'existent QUE si la scène est calée — sans
  // échelle, il n'y a pas de plan à l'écran et le tiroir le dit au lieu d'offrir
  // un geste qui ne peut pas aboutir. Les gardes ci-dessous tiennent ce cas.
  armer(legende) {
    if (!this.hasSurfaceTarget) return
    this.surfaceTarget.classList.remove("hidden")
    this.bannerTarget.classList.remove("hidden")
    this.bannerTarget.classList.add("flex")
    const modele = this.hasDataTarget ? this.dataTarget.dataset.carryingTemplate || "" : ""
    this.bannerLabelTarget.textContent = modele.replace("{c}", legende)
    document.addEventListener("keydown", this.onKey)
  }

  cancel() {
    this.assetId = null
    this.glisse = false
    this.masquerLaPrevisualisation()
    if (this.hasSurfaceTarget) this.surfaceTarget.classList.add("hidden")
    if (this.hasBannerTarget) {
      this.bannerTarget.classList.add("hidden")
      this.bannerTarget.classList.remove("flex")
    }
    this.detacherLesEcoutes()
  }

  detacherLesEcoutes() {
    document.removeEventListener("pointermove", this.onMove)
    document.removeEventListener("pointerup", this.onUp)
    document.removeEventListener("keydown", this.onKey)
  }

  // ── Traîner ───────────────────────────────────────────────────────────────
  pointerMove(event) {
    if (!this.assetId) return
    if (!this.glisse) {
      const d = Math.hypot(event.clientX - this.origine.x, event.clientY - this.origine.y)
      if (d < this.constructor.SEUIL_GLISSEMENT) return
      this.glisse = true
    }
    this.previsualiser(event.clientX, event.clientY)
  }

  // Le survol du plan en mode « porter-puis-poser » : la cible suit le pointeur
  // sur la surface de dépôt.
  track(event) {
    if (!this.assetId || this.glisse) return
    this.previsualiser(event.clientX, event.clientY)
  }

  pointerUp(event) {
    document.removeEventListener("pointermove", this.onMove)
    document.removeEventListener("pointerup", this.onUp)
    if (!this.assetId) return
    // Sans glissement, on RESTE armé : c'était un clic, la photo est prise et
    // attend qu'on désigne l'endroit. Avec glissement, on dépose ici — ou on
    // renonce si le lâcher tombe à côté du plan.
    if (!this.glisse) return
    const point = this.fraction(event.clientX, event.clientY)
    if (point) this.place(point)
    else this.cancel()
  }

  // ── Poser ─────────────────────────────────────────────────────────────────
  drop(event) {
    if (!this.assetId || this.glisse) return
    const point = this.fraction(event.clientX, event.clientY)
    if (point) this.place(point)
  }

  place(point) {
    this.assetFieldTarget.value = this.assetId
    this.xFieldTarget.value = point.x
    this.yFieldTarget.value = point.y
    this.assetId = null
    this.detacherLesEcoutes()
    this.formTarget.requestSubmit()
  }

  // La fraction de scène sous le pointeur — `null` si le pointeur est hors du
  // plan, ce qui vaut renoncement plutôt qu'une position inventée au bord.
  fraction(clientX, clientY) {
    const r = this.planTarget.getBoundingClientRect()
    if (r.width <= 0 || r.height <= 0) return null
    const x = (clientX - r.left) / r.width
    const y = (clientY - r.top) / r.height
    if (x < 0 || x > 1 || y < 0 || y > 1) return null
    return { x: x.toFixed(4), y: y.toFixed(4) }
  }

  previsualiser(clientX, clientY) {
    const point = this.fraction(clientX, clientY)
    if (!point) return this.masquerLaPrevisualisation()
    // Le losange se dessine dans les unités du viewBox, seul repère qui reste
    // vrai quelle que soit la taille du plan à l'écran.
    const vb = this.planTarget.viewBox.baseVal
    const cx = point.x * vb.width
    const cy = point.y * vb.height
    const r = 13
    this.previewTarget.setAttribute("points",
      `${cx},${cy - r} ${cx + r},${cy} ${cx},${cy + r} ${cx - r},${cy}`)
    this.previewTarget.setAttribute("opacity", "1")
  }

  masquerLaPrevisualisation() {
    if (this.hasPreviewTarget) this.previewTarget.setAttribute("opacity", "0")
  }
}
