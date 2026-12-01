import { Controller } from "@hotwired/stimulus"

// #780 — « Qui participe » : UN SEUL sélecteur de personnes, dynamique et multiple.
//
// Il remplace les deux champs indépendants (Nom + Email) qui demandaient de saisir
// deux fois la même personne, dont une fois pour rien : seul l'email comptait côté
// serveur, si bien que choisir un NOM dans la liste échouait sur « email requis ».
//
// AMÉLIORATION PROGRESSIVE : le <select multiple> et le champ e-mail de secours
// restent la soumission par défaut ; ils ne sont masqués qu'ici, une fois le
// contrôleur connecté. Sans JS, l'écran reste utilisable.
//
// Chaque personne choisie devient un jeton portant son propre champ caché —
// `user_ids[]` pour quelqu'un du hub, `emails[]` pour une adresse à inviter — de
// sorte que le lot voyage sans état JS partagé avec le serveur.
//
// Combobox accessible : role=combobox + listbox, aria-expanded, aria-activedescendant,
// ↑/↓ pour parcourir, Entrée pour choisir, Retour arrière pour retirer le dernier
// jeton, Échap pour refermer. Aucune dépendance externe.
export default class extends Controller {
  static targets = ["fallback", "panel", "input", "list", "tokens", "source"]
  // #874 — `invite` : proposer « inviter cette adresse » n'a de sens que là où
  // le formulaire sait inviter. Un groupe d'utilisateurs ne contient que des
  // membres du hub ; l'écran des groupes pose donc `invite: false` plutôt que
  // d'offrir une option qui ne ferait rien. Défaut `true` : les usages
  // existants (invitation à un projet) ne changent pas.
  // #876 — `fieldName` : le nom du champ caché que porte chaque jeton. Il valait
  // `user_ids[]` en dur, ce qui bornait le composant à l'invitation projet. Les
  // organisateurs et les participants d'un événement postent
  // `schedule_entry[organizer_ids][]`, les assigné·e·s d'une tâche
  // `todo[assignee_ids][]` : c'est le même geste, sur un autre paramètre.
  // #1030 — `single` et `submitOnChange` : un FILTRE par personne ne choisit
  // qu'un nom, et il filtre au moment du choix. C'est une option du composant,
  // pas une seconde implémentation — la leçon de #876 vaut aussi pour la
  // variante à un seul jeton.
  static values = { inviteLabel: String, removeLabel: String, emptyLabel: String,
                    invite: { type: Boolean, default: true },
                    single: { type: Boolean, default: false },
                    submitOnChange: { type: Boolean, default: false },
                    fieldName: { type: String, default: "user_ids[]" },
                    emailFieldName: { type: String, default: "emails[]" } }

  connect() {
    this.candidates = Array.from(this.sourceTarget.content.querySelectorAll("[data-id]")).map((el) => ({
      id: el.dataset.id,
      name: el.dataset.name,
      // Le nom COMPLET, pour la recherche seule — jamais affiché (#1085).
      search: el.dataset.search || el.dataset.name,
      email: el.dataset.email,
      initial: el.dataset.initial,
      color: el.dataset.color,
      avatar: el.dataset.avatar,
    }))
    this.activeIndex = -1
    this.options = []
    this.fallbackTarget.hidden = true
    // Un <select> masqué reste soumis : on le neutralise vraiment, sinon le lot
    // partirait avec des ids fantômes choisis avant que le JS ne prenne la main.
    this.fallbackTarget.querySelectorAll("select, input").forEach((el) => { el.disabled = true })
    this.panelTarget.hidden = false
  }

  focus() {
    this.inputTarget.focus()
  }

  open() {
    this.render()
  }

  // Le blur est différé : cliquer une option DÉCLENCHE d'abord le blur du champ,
  // et fermer tout de suite ferait disparaître l'option sous le curseur.
  blur() {
    this.blurTimer = setTimeout(() => this.close(), 150)
  }

  filter() {
    this.activeIndex = 0
    this.render()
  }

  keydown(event) {
    switch (event.key) {
      case "ArrowDown":
        event.preventDefault()
        this.move(1)
        break
      case "ArrowUp":
        event.preventDefault()
        this.move(-1)
        break
      case "Enter":
        // On n'intercepte Entrée QUE si une option est sous la main : sinon le
        // formulaire doit pouvoir se soumettre au clavier comme n'importe quel autre.
        if (this.options[this.activeIndex]) {
          event.preventDefault()
          this.choose(this.options[this.activeIndex])
        }
        break
      case "Escape":
        this.close()
        break
      case "Backspace":
        if (this.inputTarget.value === "") {
          const tokens = this.tokensTarget.querySelectorAll("[data-token]")
          if (tokens.length) tokens[tokens.length - 1].remove()
        }
        break
    }
  }

  move(step) {
    if (this.listTarget.hidden) return this.render()
    if (!this.options.length) return

    this.activeIndex = (this.activeIndex + step + this.options.length) % this.options.length
    this.paintActive()
  }

  // Clic sur une ligne du panneau.
  pick(event) {
    clearTimeout(this.blurTimer)
    const index = Number(event.currentTarget.dataset.index)
    this.choose(this.options[index])
  }

  choose(option) {
    if (!option) return

    // En sélection unique, choisir REMPLACE : deux jetons enverraient deux
    // valeurs pour un paramètre qui n'en attend qu'une, et la dernière gagnerait
    // en silence.
    if (this.singleValue) this.tokensTarget.replaceChildren()
    this.tokensTarget.insertAdjacentHTML("beforeend", this.#tokenHTML(option))
    this.inputTarget.value = ""
    this.activeIndex = 0
    this.render()
    this.inputTarget.focus()
    this.#submitIfAsked()
    // Un voisin peut vouloir réagir au choix : le composer d'événement copie un
    // organisateur dans les participants (2026-10-28).
    this.dispatch("chosen", { detail: { id: option.id, kind: option.kind || "user" } })
  }

  // Pose un jeton depuis l'extérieur (un autre champ), sans prendre le focus.
  // Une personne déjà choisie, ou inconnue de ce champ, ne change rien.
  addById(id) {
    if (id === undefined || id === null) return
    const candidate = this.candidates.find((c) => String(c.id) === String(id))
    if (!candidate || this.#taken().includes(String(candidate.id))) return

    if (this.singleValue) this.tokensTarget.replaceChildren()
    this.tokensTarget.insertAdjacentHTML("beforeend", this.#tokenHTML(candidate))
  }

  remove(event) {
    event.preventDefault()
    event.target.closest("[data-token]").remove()
    this.inputTarget.focus()
    // Retirer le jeton d'un filtre, c'est RETIRER le filtre : il faut donc
    // re-soumettre, sinon la croix efface l'affichage sans rien changer au fil.
    this.#submitIfAsked()
  }

  #submitIfAsked() {
    if (!this.submitOnChangeValue) return

    this.element.closest("form")?.requestSubmit()
  }

  close() {
    this.listTarget.hidden = true
    this.inputTarget.setAttribute("aria-expanded", "false")
    this.inputTarget.removeAttribute("aria-activedescendant")
  }

  render() {
    const query = this.inputTarget.value.trim()
    const taken = this.#taken()
    const matches = this.candidates
      // En sélection unique, la personne choisie RESTE proposée : sinon, changer
      // d'avis obligerait à retirer le jeton d'abord, et l'on ne verrait plus
      // dans la liste celui qu'on est en train de remplacer.
      .filter((c) => this.singleValue || !taken.includes(c.id))
      .filter((c) => this.#matches(c, query))

    this.options = matches.map((c) => ({ kind: "user", ...c }))
    // Inviter une personne NOUVELLE reste possible : une saisie qui a la forme
    // d'une adresse et ne correspond à personne devient une option explicite.
    if (this.#invitable(query, matches, taken)) {
      this.options.push({ kind: "email", email: query.toLowerCase(), name: query.toLowerCase() })
    }

    if (!this.options.length) {
      this.listTarget.innerHTML = `<li class="px-3 py-2 text-sm text-loam-400">${this.#escape(this.emptyLabelValue)}</li>`
      this.listTarget.hidden = false
      this.inputTarget.setAttribute("aria-expanded", "true")
      this.inputTarget.removeAttribute("aria-activedescendant")
      return
    }

    if (this.activeIndex < 0 || this.activeIndex >= this.options.length) this.activeIndex = 0
    this.listTarget.innerHTML = this.options.map((o, i) => this.#optionHTML(o, i)).join("")
    this.listTarget.hidden = false
    this.inputTarget.setAttribute("aria-expanded", "true")
    this.paintActive()
  }

  paintActive() {
    this.listTarget.querySelectorAll("[role=option]").forEach((el, i) => {
      const active = i === this.activeIndex
      // Les états s'écrivent en classes utilitaires posées ICI, jamais dans
      // @layer components : sous Tailwind v4 les utilitaires y gagnent en silence.
      el.classList.toggle("bg-brand-50", active)
      el.setAttribute("aria-selected", active ? "true" : "false")
      if (active) {
        this.inputTarget.setAttribute("aria-activedescendant", el.id)
        el.scrollIntoView({ block: "nearest" })
      }
    })
  }

  // Même repli que le « Filtrer… » des autres écrans : insensible à la casse ET
  // aux accents, sur le nom COMME sur l'email — chercher « eric » ou « eric@ »
  // doit trouver la même personne.
  #matches(candidate, query) {
    if (!query) return true

    const needle = this.#fold(query)
    return this.#fold(candidate.search || candidate.name).includes(needle) ||
           this.#fold(candidate.email).includes(needle)
  }

  #fold(value) {
    return (value || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
  }

  #invitable(query, matches, taken) {
    if (!this.inviteValue) return false
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(query)) return false

    const email = this.#fold(query)
    if (matches.some((c) => this.#fold(c.email) === email)) return false
    // Une adresse déjà posée en jeton ne se propose pas deux fois — ni côté
    // adresses libres, ni côté personnes du hub déjà choisies.
    if (this.#takenEmails().includes(email)) return false

    return !this.candidates.some((c) => this.#fold(c.email) === email && taken.includes(c.id))
  }

  #taken() {
    return Array.from(this.tokensTarget.querySelectorAll("input[data-kind=user]")).map((i) => i.value)
  }

  #takenEmails() {
    return Array.from(this.tokensTarget.querySelectorAll("input[data-kind=email]")).map((i) => this.#fold(i.value))
  }

  // #874 — l'écran des groupes rend UN sélecteur PAR GROUPE. Les identifiants
  // d'option étaient en dur (`pp-picker-option-0`) : plusieurs sélecteurs sur la
  // même page produisaient des id dupliqués, invalides en HTML et trompeurs pour
  // `aria-activedescendant`. Ils dérivent maintenant de l'id du champ, qui est
  // déjà unique par sélecteur.
  get #prefix() {
    return this.inputTarget.id || "pp-picker"
  }

  #optionHTML(option, index) {
    const label = this.#escape(option.name)
    if (option.kind === "email") {
      const text = this.inviteLabelValue.replace("%{email}", option.email)
      return `
        <li id="${this.#prefix}-option-${index}" role="option" aria-selected="false" data-index="${index}"
            data-action="mousedown->people-picker#pick"
            class="mt-1 flex cursor-pointer items-center gap-2 border-t border-loam-100 px-3 py-2 text-sm text-brand-700">
          <span class="text-base leading-none">+</span><span>${this.#escape(text)}</span>
        </li>`
    }

    // Un candidat SANS email (organisation, type d'activité…) ne montre pas de
    // seconde ligne vide : la ligne email est un détail de personne, pas du composant.
    const emailLine = option.email
      ? `<span class="block truncate text-xs text-loam-400">${this.#escape(option.email)}</span>`
      : ""
    return `
      <li id="${this.#prefix}-option-${index}" role="option" aria-selected="false" data-index="${index}"
          data-action="mousedown->people-picker#pick"
          class="flex cursor-pointer items-center gap-2 px-3 py-2">
        <span class="relative inline-flex h-7 w-7 flex-none items-center justify-center overflow-hidden rounded-full text-xs font-semibold leading-none text-white"
              style="background-color: ${this.#escape(option.color)}" aria-hidden="true">${this.#escape(option.initial)}${this.#avatarImg(option)}</span>
        <span class="min-w-0">
          <span class="block truncate text-sm text-loam-800">${label}</span>
          ${emailLine}
        </span>
      </li>`
  }

  #tokenHTML(option) {
    const label = this.#escape(option.name)
    const remove = this.#escape(this.removeLabelValue.replace("%{name}", option.name))
    const field = option.kind === "email"
      ? `<input type="hidden" name="${this.#escape(this.emailFieldNameValue)}" data-kind="email" value="${this.#escape(option.email)}">`
      : `<input type="hidden" name="${this.#escape(this.fieldNameValue)}" data-kind="user" value="${this.#escape(option.id)}">`
    const avatar = option.kind === "email"
      ? ""
      : `<span class="relative inline-flex h-5 w-5 flex-none items-center justify-center overflow-hidden rounded-full text-glyph font-semibold leading-none text-white"
                style="background-color: ${this.#escape(option.color)}" aria-hidden="true">${this.#escape(option.initial)}${this.#avatarImg(option)}</span>`

    return `
      <span data-token data-testid="invite-token"
            class="inline-flex items-center gap-1 rounded-full bg-loam-50 py-0.5 pl-1 pr-1 text-sm text-loam-700">
        ${field}${avatar}<span class="px-1">${label}</span>
        <button type="button" class="inline-flex text-loam-400 transition hover:text-brand-700"
                data-action="people-picker#remove" aria-label="${remove}">
          <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M18 6 6 18"/><path d="m6 6 12 12"/></svg>
        </button>
      </span>`
  }

  // La photo de profil, posée PAR-DESSUS la pastille d'initiales : si elle ne
  // charge pas, on la retire et les initiales réapparaissent — même repli que
  // `shared/_avatar`, sans nouvelle requête.
  #avatarImg(option) {
    if (!option.avatar) return ""

    return `<img src="${this.#escape(option.avatar)}" alt="" loading="lazy"
                 class="absolute inset-0 h-full w-full rounded-full object-cover"
                 data-action="error->people-picker#avatarFailed">`
  }

  avatarFailed(event) {
    event.currentTarget.remove()
  }

  #escape(value) {
    return String(value ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
  }
}
