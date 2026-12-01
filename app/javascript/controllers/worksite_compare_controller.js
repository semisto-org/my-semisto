import { Controller } from "@hotwired/stimulus"

// ISC-932 (#1051, phase 3) — LE GLISSEMENT AVANT / APRÈS.
//
// ═══ CE QUE CE CONTRÔLEUR NE FAIT PAS ════════════════════════════════════════
//
// Il n'OUVRE pas la comparaison au sens où il en déciderait : la comparaison
// ouverte est celle que l'URL demande (`?viewpoint=…`), rendue par le serveur.
// C'est ce qui rend « la comparaison se partage par une URL qui la rouvre telle
// quelle » vrai PAR CONSTRUCTION — l'état n'est jamais dans une variable de JS
// qu'un lien devrait ensuite rejouer. Ce contrôleur ne fait que deux choses :
// présenter la boîte en modale (le `<dialog open>` du serveur s'afficherait
// sinon dans le flux, non centré et sans voile), et déplacer la césure.
//
// ═══ LA CÉSURE, ET POURQUOI `clip-path` PLUTÔT QU'UNE BOÎTE QUI RÉTRÉCIT ═════
//
// Le réflexe est un conteneur en `overflow: hidden` dont on change la largeur.
// Il a un défaut qui se voit tout de suite : l'image qu'il contient se redresse
// dans un cadre qui rétrécit, donc elle se DÉPLACE pendant qu'on glisse, et les
// deux vues cessent d'être superposées — on ne compare plus le même cadrage.
// `clip-path: inset()` découpe SANS toucher à la mise en page : les deux images
// gardent exactement la même boîte et le même `object-contain`, donc le même
// pixel est au même endroit des deux côtés de la césure. C'est la condition
// pour qu'un avant/après veuille dire quelque chose.
//
// ═══ DEUX ENTRÉES POUR UN SEUL GESTE ═════════════════════════════════════════
//
// Le GLISSÉ à la souris ou au doigt (le réflexe devant deux images), et le
// CURSEUR natif (`<input type=range>`, seul chemin au clavier et le seul qu'un
// lecteur d'écran sache annoncer). Ils écrivent tous les deux dans `place()` —
// deux implémentations auraient divergé au premier ajustement.
//
// `data-worksite-compare-position` porte la césure en pourcentage sur le cadre.
// C'est l'ORACLE des bancs système : on mesure l'état résultant du geste, pas
// le geste lui-même. Un banc qui vérifie « le pointeur a bougé » passe sur une
// césure immobile.
export default class extends Controller {
  static targets = ["dialog", "frame", "after", "handle", "range"]
  static values = { closeUrl: String }

  connect() {
    if (this.hasFrameTarget) this.place(this.hasRangeTarget ? Number(this.rangeTarget.value) : 50)

    // Le serveur rend `<dialog open>` : sans JS la boîte est là, dans le flux —
    // dégradé lisible plutôt qu'une page qui ne montre rien. Avec JS elle
    // devient une vraie modale (centrée, voilée, piège à focus). `close()` puis
    // `showModal()` : un dialogue déjà ouvert en mode non-modal REFUSE
    // `showModal()` (InvalidStateError), et l'erreur casse le reste du connect.
    if (this.hasDialogTarget) {
      const dialog = this.dialogTarget
      if (dialog.open) dialog.close()
      dialog.showModal()
      requestAnimationFrame(() => {
        requestAnimationFrame(() => dialog.classList.add("is-open"))
      })
      dialog.addEventListener("cancel", this.onCancel)
    }

    // Le TÉMOIN DE BRANCHEMENT, comme la phase 1 : un clic tiré juste après un
    // `visit` peut arriver avant que Stimulus n'ait connecté le contrôleur, et
    // l'échec se lit alors très loin de sa cause.
    this.element.setAttribute("data-worksite-compare-ready", "true")
  }

  disconnect() {
    if (this.hasDialogTarget) this.dialogTarget.removeEventListener("cancel", this.onCancel)
  }

  // Échap ferme un `<dialog>` EN DIRECT, sans passer par nous : la page
  // resterait alors sur une URL qui demande une comparaison plus visible.
  // L'URL est l'état — la fermer, c'est naviguer.
  onCancel = (event) => {
    event.preventDefault()
    this.close()
  }

  close() { this.go(this.closeUrlValue) }

  // OUVRIR UNE COMPARAISON DEPUIS LE PLAN, SANS `<a>` DANS LE SVG.
  //
  // Un `<a href>` SVG aurait l'air plus simple, et c'est un piège mesuré :
  // `SVGAnchorElement.href` est un `SVGAnimatedString`, pas une chaîne, et
  // l'interception de lien de Turbo ne le traite pas comme un lien HTML. On
  // navigue donc explicitement — le point de vue reste une URL, exactement
  // comme le bouton « Comparer » de la liste.
  visit(event) { this.go(event.currentTarget.dataset.url) }

  go(url) {
    if (!url) return
    window.Turbo ? window.Turbo.visit(url) : (window.location = url)
  }

  // ── Le glissé ─────────────────────────────────────────────────────────────
  //
  // `setPointerCapture` : sans lui, sortir du cadre pendant le glissé perd les
  // événements et la césure se fige au bord — le geste semble « accrocher ».
  start(event) {
    this.dragging = true
    this.frameTarget.setPointerCapture?.(event.pointerId)
    this.track(event)
  }

  track(event) {
    if (!this.dragging) return
    event.preventDefault()
    const box = this.frameTarget.getBoundingClientRect()
    if (!box.width) return
    this.place(((event.clientX - box.left) / box.width) * 100)
  }

  stop(event) {
    if (!this.dragging) return
    this.dragging = false
    this.frameTarget.releasePointerCapture?.(event.pointerId)
  }

  // ── Le curseur natif (clavier, lecteur d'écran) ───────────────────────────
  slide(event) { this.place(Number(event.currentTarget.value)) }

  // LA SEULE ÉCRITURE DE LA CÉSURE. Bornée à 0..100 : un glissé qui déborde du
  // cadre rendrait un `inset()` négatif, que les navigateurs traitent
  // différemment.
  place(pourcent) {
    const valeur = Math.min(100, Math.max(0, Number.isFinite(pourcent) ? pourcent : 50))
    const arrondi = Math.round(valeur)

    if (this.hasAfterTarget) this.afterTarget.style.clipPath = `inset(0 0 0 ${valeur}%)`
    if (this.hasHandleTarget) this.handleTarget.style.left = `${valeur}%`
    if (this.hasRangeTarget && Number(this.rangeTarget.value) !== arrondi) this.rangeTarget.value = arrondi
    if (this.hasFrameTarget) this.frameTarget.setAttribute("data-worksite-compare-position", arrondi)
  }
}
