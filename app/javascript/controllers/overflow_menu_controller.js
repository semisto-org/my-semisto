import { Controller } from "@hotwired/stimulus"

// Menu ••• (overflow) réutilisable — affordance Basecamp 5 pour regrouper les
// actions secondaires d'un élément. Clic sur le ··· ouvre le panneau ; Échap /
// clic extérieur ferment. Turbo-friendly (attribut `hidden` natif, re-bind au
// connect après une navigation Drive). Même patron que jump-menu, sans recherche.
//
// Mouvement (docs/design-motion.md partie II, classe .tn-menu de
// motion/menus.css) : le panneau grandit depuis son coin d'ancrage. `hidden`
// pilote toujours l'accessibilité et l'espace occupé (display:none) ; les
// classes .is-open/.is-closing pilotent seulement le rendu visuel pendant que
// l'élément est peint. On force un reflow entre le retrait de `hidden` et la
// pose de `.is-open` — sans lui, les deux changements atterrissent dans le
// même tick et le navigateur saute directement à l'état final, sans transition.
//
// ── #1084 — LE PANNEAU NE SORT PLUS DE L'ÉCRAN ───────────────────────────────
//
// L'ancrage est POSÉ DANS LA VUE (`right-0`, ou `left-0` quand l'appelant
// demande `align: "left"`) : le bord du panneau se colle au bord du
// déclencheur, et le panneau pousse dans l'autre sens. C'est juste tant que le
// déclencheur a la place devant lui. Une rangée de contrôles qui se replie sur
// un écran étroit la lui retire d'un coup : le ··· se retrouve EN TÊTE de
// ligne, et un panneau ancré à droite part vers la gauche, dans le vide.
//
// Mesuré le 2026-09-03 sur l'écran To-dos à 390 px : **x = −204 px** pour un
// panneau de 272 — plus de la moitié du menu hors de l'écran, et rien pour le
// dire. `assert_selector` répondait « visible » : le nœud existe, il a une
// boîte. Seule une question de POSITION ou de CLIQUABILITÉ voit le défaut.
//
// CE QUI A ÉTÉ ESSAYÉ, ET POURQUOI CE N'EST PAS CE QUI EST ÉCRIT ICI.
// La piste évidente est la BASCULE D'ALIGNEMENT : le panneau déborde à gauche,
// on l'ancre à gauche, il repart vers la droite. Elle règle le cas mesuré
// (panneau à x = 36, bord droit à 308 dans une fenêtre de 390) et elle a le
// mérite d'être discrète. Elle échoue dès que le panneau est plus large que
// la place des DEUX côtés du déclencheur — le cas d'un ··· au milieu d'une
// rangée étroite : mesuré sur le même écran, déclencheur centré à 179→211 et
// panneau de 272 px, la bascule le poserait à partir de 179 — bord droit à
// **451 px** dans une fenêtre de 390. Elle déplace le débordement, elle
// ne le supprime pas ; et sur un simple dépassement de 10 px elle ferait sauter
// tout le menu de l'autre côté du bouton, sous un doigt qui visait autre chose.
//
// D'où la CONTRAINTE AU VIEWPORT, qui est continue : on ne paie que ce que le
// débordement coûte. Là où l'ancrage tient, RIEN ne bouge — aucun style en
// ligne n'est posé, et le panneau reste au pixel près là où la vue l'a mis
// (c'est ce que le banc exige au bureau). Là où il déborde, le panneau glisse
// juste assez pour rentrer, et sa marge de sécurité est la seule constante du
// fichier.
//
// Le garde-fou vit ICI plutôt que dans `shared/_overflow_menu` parce que c'est
// le contrôleur qui sait mesurer, et parce que CINQ autres menus partagent ce
// contrôleur sans passer par ce partial (le ··· d'un commentaire, celui d'une
// liste de tâches, d'un groupe de tâches, d'une ligne de tâche, et le bloc
// d'abonnés). Un garde-fou écrit dans le partial les aurait laissés nus.
export default class extends Controller {
  static targets = ["panel", "trigger"]

  connect() {
    this._onDocClick = this.closeOnOutside.bind(this)
    this._onKey = this.closeOnEsc.bind(this)
    this._onResize = this.reframe.bind(this)
    this._closeTimeout = null
  }

  disconnect() {
    document.removeEventListener("click", this._onDocClick)
    document.removeEventListener("keydown", this._onKey)
    window.removeEventListener("resize", this._onResize)
    if (this._closeTimeout) clearTimeout(this._closeTimeout)
  }

  toggle(event) {
    event.preventDefault()
    event.stopPropagation()
    this.isOpen ? this.close() : this.open()
  }

  open() {
    if (this._closeTimeout) clearTimeout(this._closeTimeout)
    this.panelTarget.hidden = false
    this.panelTarget.classList.remove("is-closing")
    // #1084 — AVANT le reflow qui amorce la transition : le panneau est déjà
    // dans le flux (l'attribut `hidden` est retiré), donc mesurable, et il n'a
    // pas encore commencé à grandir. Recadrer ici, c'est recadrer une fois,
    // sans que rien de visible ne saute.
    this.reframe()
    // Reflow : force le navigateur à peindre l'état de repos (scale réduit,
    // opacité 0) avant qu'on bascule vers .is-open — sinon pas de transition.
    void this.panelTarget.offsetWidth
    this.panelTarget.classList.add("is-open")
    if (this.hasTriggerTarget) this.triggerTarget.setAttribute("aria-expanded", "true")
    document.addEventListener("click", this._onDocClick)
    document.addEventListener("keydown", this._onKey)
    window.addEventListener("resize", this._onResize)
  }

  close() {
    if (this.panelTarget.hidden) return
    this.panelTarget.classList.remove("is-open")
    this.panelTarget.classList.add("is-closing")
    if (this.hasTriggerTarget) this.triggerTarget.setAttribute("aria-expanded", "false")
    document.removeEventListener("click", this._onDocClick)
    document.removeEventListener("keydown", this._onKey)
    window.removeEventListener("resize", this._onResize)
    // Durée mesurée sur l'élément lui-même : vaut 0 sous prefers-reduced-motion
    // (la garde CSS annule la transition) sans dupliquer cette logique en JS.
    const closeMs = parseFloat(getComputedStyle(this.panelTarget).transitionDuration) * 1000 || 0
    this._closeTimeout = setTimeout(() => {
      this.panelTarget.classList.remove("is-closing")
      this.panelTarget.hidden = true
    }, closeMs)
  }

  // La MARGE DE SÉCURITÉ d'un panneau recalé : il ne se colle pas au bord de
  // l'écran, il s'en tient à distance de l'ombre qu'il porte (`shadow-lg`).
  static EDGE_MARGIN = 8

  // #1084 — CONTRAINDRE LE PANNEAU À LA FENÊTRE, SANS TOUCHER À CE QUI VA BIEN.
  //
  // Trois précautions, chacune payée par une mesure :
  //
  //   1. On remet les styles en ligne à zéro AVANT de mesurer. Sans ça, la
  //      deuxième ouverture mesurerait le recalage de la première et le
  //      cumulerait — le menu dériverait un peu plus à chaque clic.
  //
  //   2. On mesure en géométrie de LAYOUT (`offsetWidth`, `offsetLeft`), jamais
  //      par `getBoundingClientRect()` sur le panneau : à cet instant `.tn-menu`
  //      lui applique `transform: scale(.95)`, et le rectangle client rendrait
  //      la boîte TRANSFORMÉE — 5 % plus étroite, décalée vers son coin
  //      d'ancrage. On recalerait sur une boîte qui n'existe pas encore.
  //
  //   3. Le repère est `offsetParent`, pas `this.element` : quatre menus de ce
  //      dépôt portent le contrôleur sur un `div.contents`, qui ne produit
  //      AUCUNE boîte — son rectangle est nul, et tout calcul qui s'y adosse
  //      est faux. `offsetParent` est, par définition, l'élément auquel le
  //      `left`/`right` du panneau se rapporte.
  //
  // La borne gauche est appliquée EN DERNIER, à dessein : quand un panneau est
  // plus large que la fenêtre entière, aucune position ne le fait tenir, et il
  // vaut mieux qu'il déborde par la droite (là où le doigt le fera défiler) que
  // par la gauche (où il n'existe plus). L'invariant tenu sans condition est
  // donc « x >= MARGE ».
  reframe() {
    if (!this.hasPanelTarget || this.panelTarget.hidden) return
    const panel = this.panelTarget

    panel.style.left = ""
    panel.style.right = ""
    panel.style.transformOrigin = ""
    panel.style.maxHeight = ""
    panel.style.overflowY = ""

    const anchorEl = panel.offsetParent
    if (!anchorEl) return

    this.clamp(panel, anchorEl)

    const viewportBox = document.documentElement.clientWidth
    const base = anchorEl.getBoundingClientRect()
    // `offsetLeft` part du bord INTÉRIEUR de la bordure de l'ancre et ignore
    // son défilement propre ; `getBoundingClientRect()` donne son bord
    // EXTÉRIEUR à l'écran. Les deux corrections remettent les repères d'accord.
    // `decalage` est RELEVÉ MAINTENANT, avant qu'on touche à quoi que ce soit :
    // poser `right: auto` sur un panneau dont `left` est encore `auto` le
    // renvoie à sa position statique, et `offsetLeft` tombe alors à 0. Le lire
    // après, c'est recaler à partir d'un repère qui vient de disparaître —
    // mesuré : le panneau partait à droite au lieu de rentrer dans l'écran.
    const shift = panel.offsetLeft
    const left = base.left + anchorEl.clientLeft - anchorEl.scrollLeft + shift
    const width = panel.offsetWidth

    const margin = this.constructor.EDGE_MARGIN
    let target = left
    if (target + width > viewportBox - margin) target = viewportBox - margin - width
    if (target < margin) target = margin
    if (Math.abs(target - left) < 0.5) return // il y a la place : on ne touche à rien

    panel.style.right = "auto"
    panel.style.left = `${shift + (target - left)}px`

    // Le panneau a glissé, mais il reste LE menu de ce bouton-là : on ramène
    // l'origine du grandissement à l'aplomb du déclencheur, sinon la surface
    // naîtrait d'un coin qui ne désigne plus rien (contrat de mouvement,
    // docs/design-motion.md partie II — « la surface grandit depuis son
    // déclencheur »).
    if (this.hasTriggerTarget) {
      const t = this.triggerTarget.getBoundingClientRect()
      const origine = Math.min(Math.max(t.left + t.width / 2 - target, 0), width)
      panel.style.transformOrigin = `${Math.round(origine)}px top`
    }
  }

  // 2026-10-07 — LA HAUTEUR, pendant de #1084 pour l'axe vertical. Un panneau
  // qui s'ouvre vers le bas et dépasse le bas de l'écran — ou le haut de la My
  // Bar, qui le recouvre (`fixed`, z-index supérieur) — perdait ses dernières
  // entrées : vu sur le ··· d'un projet garni d'outils, dont « Corbeille » et
  // « Archiver » passaient sous la barre. On borne alors sa hauteur à la place
  // réellement disponible, et le panneau défile en lui-même. Comme pour la
  // largeur, un panneau qui tient n'est pas touché.
  //
  // Mesure en géométrie de layout (`offsetTop`, `offsetHeight`), pour la même
  // raison que plus bas : le `scale(.95)` de l'ouverture fausserait le
  // rectangle client. Les panneaux qui s'ouvrent VERS LE HAUT (origine
  // `bottom-*`, ceux de la My Bar) ne sont pas concernés.
  clamp(panel, anchorEl) {
    if ((panel.dataset.origin || "").startsWith("bottom")) return
    const bar = document.querySelector(".tn-my-bar")
    const plancher = bar && !bar.contains(panel)
      ? Math.min(bar.getBoundingClientRect().top, window.innerHeight)
      : window.innerHeight
    const base = anchorEl.getBoundingClientRect()
    const top = base.top + anchorEl.clientTop - anchorEl.scrollTop + panel.offsetTop
    const place = Math.floor(plancher - this.constructor.EDGE_MARGIN - top)
    // Sous 160 px de place, un panneau qui défile ne sert plus à rien : on le
    // laisse déborder plutôt que de le réduire à une fente.
    if (panel.offsetHeight <= place || place < 160) return
    panel.style.maxHeight = `${place}px`
    panel.style.overflowY = "auto"
  }

  get isOpen() {
    return !this.panelTarget.hidden
  }

  closeOnOutside(event) {
    if (!this.element.contains(event.target)) this.close()
  }

  closeOnEsc(event) {
    if (event.key === "Escape") this.close()
  }
}
