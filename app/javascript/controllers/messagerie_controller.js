import { Controller } from "@hotwired/stimulus"

// La colonne de la Messagerie (2026-10-05) — l'« Aller à… » de Slack.
// ⌘K y place le curseur (keyboard_controller) ; le filtre lui-même est celui
// de `list-filter`. Ici : Entrée ouvre la première ligne encore visible, ↓ et ↑
// passent d'une ligne à l'autre, Échap vide la recherche.
//
// Ouvrir un canal (Michael, 2026-10-28 : « il faut parfois 1 seconde pour que
// la page s'ouvre et pendant ce temps, rien ne se passe visuellement ») : dès
// le clic, la ligne prend l'allure de la ligne ouverte et le panneau montre un
// squelette du fil. La visite Turbo remplace le tout quand la page arrive.
//
// La colonne GARDE SA POSITION (Michael, 2026-11-17 : « si je clique sur un
// message privé tout en bas de la sidebar, je veux rester là »). La visite
// Turbo remplace tout le <body>, colonne comprise : la nouvelle repartirait en
// haut. On note la position au clic, la colonne qui arrive la reprend dans son
// `connect`, avant que le navigateur ne peigne. Même chose dans le panneau de
// la My Bar, dont le cadre garde ce module entre ses visites. Seulement après
// un clic DANS la colonne, et récent : arriver dans la Messagerie d'ailleurs,
// ou après une recherche (la liste filtrée n'a plus la même hauteur), part
// d'en haut comme avant.
const DUREE_POSITION_MS = 30_000
let positionGardee = null

export default class extends Controller {
  static targets = [ "recherche" ]

  static ACTIVE = [ "bg-info-bg", "font-semibold", "text-brand-800" ]
  // `transition` aussi : le changement doit se voir tout de suite, pas en
  // fondu.
  static INACTIVE = [ "transition", "hover:bg-loam-100", "font-bold", "text-loam-900", "text-loam-600", "text-loam-400" ]

  connect() {
    this.ouvrir = this.ouvrir.bind(this)
    this.nettoyer = () => this.#retirerSquelette()
    this.element.addEventListener("click", this.ouvrir)
    // Le squelette ne doit pas finir dans l'instantané que Turbo garde pour
    // le retour arrière.
    document.addEventListener("turbo:before-cache", this.nettoyer)
    this.#reprendrePosition()
  }

  disconnect() {
    this.element.removeEventListener("click", this.ouvrir)
    document.removeEventListener("turbo:before-cache", this.nettoyer)
  }

  ouvrir(event) {
    const lien = event.target.closest("a[data-testid='messagerie-canal'], a[data-testid='messagerie-direct'], a[data-testid='messagerie-entree-fils']")
    if (!lien || !this.element.contains(lien)) return
    // Un nouvel onglet, une nouvelle fenêtre : la page courante ne change pas.
    if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
    if (lien.getAttribute("aria-current") === "page") return

    this.element.querySelectorAll("a[aria-current='page']").forEach((courant) => {
      courant.removeAttribute("aria-current")
      courant.classList.remove("transition", ...this.constructor.ACTIVE)
      courant.classList.add("hover:bg-loam-100", "text-loam-600")
    })
    lien.setAttribute("aria-current", "page")
    lien.classList.remove(...this.constructor.INACTIVE)
    lien.classList.add(...this.constructor.ACTIVE)
    lien.querySelector("[data-testid='messagerie-non-lus'], [data-testid='messagerie-fils-non-lus']")?.remove()
    this.#poserSquelette()
    this.#garderPosition()
  }

  #garderPosition() {
    positionGardee = this.hasRechercheTarget && this.rechercheTarget.value.trim() !== ""
      ? null
      : { haut: this.element.scrollTop, quand: Date.now() }
  }

  #reprendrePosition() {
    const gardee = positionGardee
    // Un canal déjà visité s'affiche d'abord depuis le cache de Turbo (aperçu),
    // puis la vraie page arrive : la position doit servir aux deux.
    if (!document.documentElement.hasAttribute("data-turbo-preview")) positionGardee = null
    if (!gardee || Date.now() - gardee.quand > DUREE_POSITION_MS) return
    this.element.scrollTop = gardee.haut
  }

  #panneau() {
    return this.element.closest("[data-testid='messagerie']")?.querySelector("[data-testid='messagerie-panneau']")
  }

  #poserSquelette() {
    const panneau = this.#panneau()
    if (!panneau || panneau.querySelector("[data-testid='messagerie-squelette']")) return
    panneau.classList.add("relative")
    panneau.setAttribute("aria-busy", "true")
    const squelette = document.createElement("div")
    squelette.dataset.testid = "messagerie-squelette"
    squelette.className = "absolute inset-0 z-30 flex flex-col bg-white"
    squelette.setAttribute("role", "status")
    const ligne = (largeur) => `
      <div class="flex items-start gap-2">
        <div class="h-9 w-9 flex-none rounded-md bg-loam-100"></div>
        <div class="flex-1 space-y-2 pt-1">
          <div class="h-3 w-28 rounded bg-loam-100"></div>
          <div class="h-3 ${largeur} rounded bg-loam-100"></div>
        </div>
      </div>`
    squelette.innerHTML = `
      <span class="sr-only">${panneau.dataset.chargement || ""}</span>
      <div class="flex h-14 flex-none items-center gap-3 border-b border-loam-200 px-4">
        <div class="h-4 w-48 rounded bg-loam-100"></div>
      </div>
      <div class="flex flex-1 animate-pulse flex-col justify-end gap-5 overflow-hidden px-4 py-4">
        ${[ "w-3/4", "w-1/2", "w-2/3", "w-5/6", "w-1/3", "w-3/5" ].map(ligne).join("")}
      </div>
      <div class="m-3 mt-0 h-12 flex-none rounded-lg border-2 border-loam-200"></div>`
    panneau.appendChild(squelette)
  }

  #retirerSquelette() {
    const panneau = this.#panneau()
    panneau?.querySelector("[data-testid='messagerie-squelette']")?.remove()
    panneau?.removeAttribute("aria-busy")
  }

  clavier(event) {
    if (event.key === "Enter") {
      const premiere = this.#visibles()[0]
      if (premiere) { event.preventDefault(); premiere.click() }
    } else if (event.key === "ArrowDown") {
      const premiere = this.#visibles()[0]
      if (premiere) { event.preventDefault(); premiere.focus() }
    } else if (event.key === "Escape") {
      this.rechercheTarget.value = ""
      this.rechercheTarget.dispatchEvent(new Event("input", { bubbles: true }))
      this.rechercheTarget.blur()
    }
  }

  // ↓ / ↑ depuis une ligne focalisée.
  naviguer(event) {
    if (!["ArrowDown", "ArrowUp"].includes(event.key)) return
    const lignes = this.#visibles()
    const i = lignes.indexOf(event.target.closest("a"))
    if (i < 0) return
    event.preventDefault()
    if (event.key === "ArrowUp" && i === 0) return this.rechercheTarget.focus()
    lignes[event.key === "ArrowDown" ? Math.min(i + 1, lignes.length - 1) : i - 1].focus()
  }

  #visibles() {
    return Array.from(this.element.querySelectorAll("[data-list-filter-target='row']")).filter((a) => !a.hidden && !a.closest("[hidden]"))
  }
}
