import { Controller } from "@hotwired/stimulus"

// Un <select> qui gagne une RECHERCHE, sans cesser d'être un <select>.
//
// Amélioration progressive, comme `contact-picker` : le <select> reste dans le
// DOM et reste ce que le formulaire soumet. Sans JS, il fonctionne tel quel —
// avec ses <optgroup>, donc déjà groupé et trié. Le contrôleur ne fait que
// poser une autre façon de le manipuler par-dessus.
//
// La liste est construite EN LISANT le <select> : les groupes, l'ordre et les
// libellés viennent du serveur, jamais d'un second rendu. Un jour où le tri
// changera côté serveur, il n'y aura rien à changer ici.
//
// Pas de dépendance externe (la règle du projet interdit tout CDN, et une
// bibliothèque de combobox pour une liste de projets serait disproportionnée).
//
// Cibles : select · button · label · panel · input · list · empty
//          dot · submit (facultatives, #1030) · avatar (facultative, 2026-10-28)
export default class extends Controller {
  // #1030 — deux cibles FACULTATIVES, ajoutées pour le filtre par projet :
  //   · `dot`    — la pastille ronde à la couleur du pôle, devant le libellé du
  //                bouton. Les lignes de la liste portent la leur, lue sur
  //                `data-color` de l'<option> : la couleur vient du serveur,
  //                comme les libellés et l'ordre.
  //   · `submit` — le bouton de soumission de SECOURS. Un filtre qui compte sur
  //                `onchange` ne filtre plus sans JavaScript ; le bouton est
  //                donc rendu par le serveur, et masqué ici une fois le
  //                contrôleur connecté. Même contrat que le <select multiple>
  //                de `people-picker`.
  //   · `avatar` — la pastille ronde de la PERSONNE choisie (« Voir l'agenda
  //                de… » du calendrier). Une <option> qui porte `data-initial`
  //                devient une ligne avec avatar : initiales sur `data-color`,
  //                photo `data-avatar` posée par-dessus quand elle existe.
  static targets = ["select", "button", "label", "panel", "input", "list", "empty", "dot", "submit", "avatar"]
  // ISC-1453 — `groupSearch` : la recherche lit AUSSI le libellé de l'<optgroup>.
  // Dans la modale « Ranger la tâche », les groupes sont des PROJETS et les
  // lignes des LISTES : taper « pépinière » doit remonter les listes de la
  // Pépinière-école, même si aucune ne porte ce mot. Opt-in, parce qu'ailleurs
  // le groupe est un pôle ou un type de projet, et qu'y chercher élargirait la
  // liste au lieu de la réduire.
  //
  // 2026-10-30 — `openOnConnect` : le panneau est déjà ouvert, la recherche
  // prête à taper. Pour un choix qu'on vient de demander (« Déplacer » de « Mes
  // tâches ») : le formulaire n'existe que pour ce choix, un clic de plus pour
  // déplier la liste ne servirait à rien.
  static values = { groupSearch: Boolean, openOnConnect: Boolean }

  connect() {
    this.selectTarget.classList.add("sr-only")
    this.selectTarget.setAttribute("tabindex", "-1")
    // Le `required` du <select> part avec lui : une fois rangé en `sr-only`, la
    // validation native ancrerait sa bulle sur une boîte d'un pixel — et sur
    // certains mobiles n'afficherait rien du tout, en bloquant l'envoi EN
    // SILENCE. C'est le serveur qui refuse un choix vide, avec un message dans
    // le panneau (`timesheets#create`). Le bouton garde l'intention pour les
    // lecteurs d'écran.
    if (this.selectTarget.required) {
      this.selectTarget.required = false
      this.buttonTarget.setAttribute("aria-required", "true")
    }
    this.buttonTarget.hidden = false
    if (this.hasSubmitTarget) this.submitTarget.hidden = true
    this.build()
    this.reflect()
    this.onDocumentClick = (e) => { if (!this.element.contains(e.target)) this.close() }
    document.addEventListener("click", this.onDocumentClick)
    // Sans défilement : c'est à l'écran qui l'accueille de dire où regarder
    // (`frame-scroll` dans la popup « Mes tâches »).
    if (this.openOnConnectValue) this.open({ preventScroll: true })
  }

  disconnect() {
    document.removeEventListener("click", this.onDocumentClick)
  }

  // Une entrée par <option>, précédée de l'en-tête de son <optgroup>. L'en-tête
  // est rattaché à son groupe (`data-group`) pour disparaître avec lui quand la
  // recherche vide le groupe — un titre de section sans section est un mensonge.
  build() {
    this.listTarget.replaceChildren()
    Array.from(this.selectTarget.children).forEach((node, index) => {
      if (node.tagName === "OPTGROUP") {
        const titre = document.createElement("p")
        titre.className = "px-2 pb-0.5 pt-2 text-xs font-semibold uppercase tracking-wide text-loam-400"
        titre.textContent = node.label
        titre.dataset.groupHeader = index
        this.listTarget.append(titre)
        Array.from(node.children).forEach((opt) => this.listTarget.append(this.row(opt, index, node.label)))
      } else if (node.tagName === "OPTION" && !node.dataset.placeholder) {
        // L'INVITE (« Choisir un projet… », `data-placeholder`) n'est pas un
        // choix : elle ne devient pas une ligne. Une option à valeur vide SANS ce
        // marqueur reste une ligne — « tous les projets » du filtre (#1030).
        this.listTarget.append(this.row(node, null))
      }
    })
  }

  row(option, group, groupLabel = "") {
    const bouton = document.createElement("button")
    // Le texte CHERCHÉ peut être plus large que le texte AFFICHÉ (voir
    // `groupSearch`) : il voyage à part, pour que la ligne continue de ne
    // montrer que le libellé de l'option.
    if (this.groupSearchValue && groupLabel) bouton.dataset.search = `${groupLabel} ${option.textContent}`
    // L'<option> peut aussi porter son propre texte cherché (`data-search`) :
    // le libellé d'une personne est son prénom, mais taper son nom de famille
    // ou son e-mail doit la trouver.
    else if (option.dataset.search) bouton.dataset.search = `${option.textContent} ${option.dataset.search}`
    bouton.type = "button"
    bouton.className = "tn-pick flex w-full items-center gap-2 rounded px-2 py-1.5 text-left text-sm"
    // #1030 — la pastille de couleur, quand l'<option> en porte une. Composée en
    // DOM et non par concaténation de HTML : la couleur vient du serveur, mais
    // le libellé est une donnée saisie par une personne — une chaîne assemblée
    // ici serait une injection en attente.
    if (option.dataset.initial !== undefined) {
      bouton.append(this.#avatar(option))
    } else if (option.dataset.color) {
      const pastille = document.createElement("span")
      pastille.className = "h-2.5 w-2.5 flex-none rounded-full"
      pastille.style.background = option.dataset.color
      pastille.setAttribute("aria-hidden", "true")
      bouton.append(pastille)
    }
    const nom = document.createElement("span")
    // `data-muted` : un libellé de repli (une adresse e-mail faute de nom), dit
    // en registre atténué pour ne pas se faire passer pour un nom.
    nom.className = `min-w-0 flex-1 truncate${option.dataset.muted ? " text-loam-500" : ""}`
    nom.textContent = option.textContent
    bouton.append(nom)
    bouton.dataset.value = option.value
    if (option.dataset.color) bouton.dataset.color = option.dataset.color
    if (group !== null) bouton.dataset.group = group
    bouton.dataset.action = "click->select-search#choose"
    return bouton
  }

  toggle() { this.panelTarget.hidden ? this.open() : this.close() }

  open({ preventScroll = false } = {}) {
    this.panelTarget.hidden = false
    this.buttonTarget.setAttribute("aria-expanded", "true")
    this.inputTarget.value = ""
    this.filter()
    this.inputTarget.focus({ preventScroll })
  }

  close() {
    this.panelTarget.hidden = true
    this.buttonTarget.setAttribute("aria-expanded", "false")
  }

  choose(event) {
    this.selectTarget.value = event.currentTarget.dataset.value
    // `change` à la main : poser `.value` en JS ne le déclenche pas, et un jour
    // où quelque chose écoutera le projet choisi, il faut qu'il l'apprenne.
    this.selectTarget.dispatchEvent(new Event("change", { bubbles: true }))
    this.reflect()
    this.close()
    this.buttonTarget.focus()
  }

  reflect() {
    const choisi = this.selectTarget.selectedOptions[0]
    this.labelTarget.textContent = choisi ? choisi.textContent : ""
    // Tant que l'invite est « choisie », le bouton la peint en registre atténué :
    // un libellé au poids des vrais choix dirait qu'un projet est déjà posé.
    this.labelTarget.classList.toggle("text-loam-400", !!(choisi && choisi.dataset.placeholder))
    // La pastille du bouton suit le choix : sans elle, la couleur ne dirait le
    // pôle que dans la liste ouverte — c'est-à-dire jamais, une fois refermée.
    if (this.hasDotTarget) {
      this.dotTarget.style.background = (choisi && choisi.dataset.color) || "transparent"
    }
    if (this.hasAvatarTarget) {
      const personne = choisi && choisi.dataset.initial !== undefined
      this.avatarTarget.replaceChildren(...(personne ? [ this.#avatar(choisi) ] : []))
      this.avatarTarget.hidden = !personne
    }
    this.listTarget.querySelectorAll("[data-value]").forEach((r) => {
      r.setAttribute("aria-current", r.dataset.value === this.selectTarget.value ? "true" : "false")
    })
  }

  // L'avatar d'une personne, composé en DOM (le libellé est une donnée saisie) :
  // les initiales sur la couleur, la photo par-dessus. Si la photo ne charge
  // pas, on la retire et les initiales réapparaissent — le repli de
  // `shared/_avatar` et de `people-picker`.
  #avatar(option) {
    const rond = document.createElement("span")
    rond.className = "relative inline-flex h-5 w-5 flex-none items-center justify-center overflow-hidden rounded-full text-[0.625rem] font-semibold text-white"
    rond.style.background = option.dataset.color || "#9ca3af"
    rond.setAttribute("aria-hidden", "true")
    rond.textContent = option.dataset.initial
    if (option.dataset.avatar) {
      const photo = document.createElement("img")
      photo.src = option.dataset.avatar
      photo.alt = ""
      photo.loading = "lazy"
      photo.className = "absolute inset-0 h-full w-full object-cover"
      photo.addEventListener("error", () => photo.remove())
      rond.append(photo)
    }
    return rond
  }

  // #1030 — le repli d'accents, le même que celui de `people-picker` : chercher
  // « pepiniere » doit trouver « Pépinière-école ». Sans lui, la recherche est un
  // piège pour qui tape vite, sur une liste où presque tous les noms sont
  // accentués.
  #fold(value) {
    return (value || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
  }

  filter() {
    const q = this.#fold((this.inputTarget.value || "").trim())
    const vus = new Set()
    let visibles = 0
    this.listTarget.querySelectorAll("[data-value]").forEach((r) => {
      const ok = q === "" || this.#fold(r.dataset.search || r.textContent).includes(q)
      r.hidden = !ok
      if (ok) { visibles += 1; if (r.dataset.group) vus.add(r.dataset.group) }
    })
    this.listTarget.querySelectorAll("[data-group-header]").forEach((h) => {
      h.hidden = !vus.has(h.dataset.groupHeader)
    })
    this.emptyTarget.hidden = visibles > 0
  }

  // Échap referme ; Entrée choisit la première ligne encore visible — le geste
  // « je tape trois lettres et je valide » doit aboutir sans viser à la souris.
  keydown(event) {
    if (event.key === "Escape") { event.preventDefault(); this.close(); this.buttonTarget.focus() }
    if (event.key === "Enter") {
      event.preventDefault()
      const premier = Array.from(this.listTarget.querySelectorAll("[data-value]")).find((r) => !r.hidden)
      if (premier) premier.click()
    }
  }
}
