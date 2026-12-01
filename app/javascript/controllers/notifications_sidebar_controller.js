import { Controller } from "@hotwired/stimulus"

// "Pings + Notifications" overlay sidebar (ISC-191→200, Basecamp article 1150).
// Open/close is client-side. The global keyboard controller dispatches Shift+S
// to toggle this panel; the bottom-right opener and the header ✕ also toggle it.
// The Filter… field does a live client-side filter over the rendered items.
export default class extends Controller {
  static targets = ["panel", "item"]

  connect() {
    this.onShortcut = this.onShortcut.bind(this)
    this.onOpen = this.onOpen.bind(this)
    this.onKeydown = this.onKeydown.bind(this)
    this.onStream = this.onStream.bind(this)
    document.addEventListener("notifications-sidebar:toggle", this.onShortcut)
    // #1263 — la file « À lire » de l'accueil demande une OUVERTURE, pas une
    // bascule : la deuxième ligne cliquée doit trouver la barre ouverte, pas la
    // refermer sur la conversation que Turbo vient d'y charger.
    document.addEventListener("notifications-sidebar:open", this.onOpen)
    document.addEventListener("keydown", this.onKeydown)
    document.addEventListener("turbo:before-stream-render", this.onStream)
    this.openIfRequested()
  }

  // #771 — l'ancienne URL `/pings` redirige vers l'accueil avec `?sidebar=pings`.
  // Sans ceci, la redirection déposerait la personne sur une page d'accueil
  // muette : elle a cliqué « Pings », elle doit voir les pings. On ouvre donc le
  // panneau à l'arrivée, puis on NETTOIE l'URL — le paramètre a fait son office,
  // et le laisser rouvrirait la barre à chaque retour arrière.
  openIfRequested() {
    const url = new URL(window.location.href)
    if (url.searchParams.get("sidebar") !== "pings") return

    this.#openPanel()
    url.searchParams.delete("sidebar")
    window.history.replaceState({}, "", url.pathname + url.search + url.hash)
  }

  disconnect() {
    document.removeEventListener("notifications-sidebar:toggle", this.onShortcut)
    document.removeEventListener("notifications-sidebar:open", this.onOpen)
    document.removeEventListener("keydown", this.onKeydown)
    document.removeEventListener("turbo:before-stream-render", this.onStream)
  }

  // ── #1274 (ISC-1354) — LE MOUVEMENT DES LIGNES ────────────────────────────
  //
  // Marquer une notification lue la fait CHANGER DE SECTION : un `remove` ici,
  // un `prepend` là. Joués bruts, les deux tombent dans la même frame et on voit
  // deux sauts sans relier les deux. On INTERCEPTE donc le rendu du flux —
  // `event.detail.render` est le point d'accroche documenté de Turbo — pour
  // jouer la sortie AVANT le retrait, et marquer la ligne qui arrive.
  //
  // Le document entier est écouté (et non le panneau) parce que la page
  // « Hey ! » rend les mêmes lignes hors de l'aside.
  onStream(event) {
    const flux = event.target
    const action = flux.getAttribute("action")
    const selecteur = this.#selecteurDe(flux)
    if (!selecteur) return

    const rendu = event.detail.render
    if (action === "remove") {
      const lignes = this.#lignes(selecteur)
      if (!lignes.length || this.#reduced) return
      event.detail.render = async (element) => {
        lignes.forEach((ligne) => ligne.classList.add("tn-notif-out"))
        await new Promise((suite) => setTimeout(suite, this.#duree("--tn-notif-out-dur")))
        rendu(element)
      }
      return
    }

    if (action !== "prepend" && action !== "append") return
    if (this.#reduced) return
    // Ce qui était là AVANT : ce qui reste après est ce qui vient d'arriver.
    // Turbo dédoublonne par `id` en insérant, donc comparer les ids suffit et
    // évite de parier sur la position du nouvel élément (l'état vide de la
    // liste est son premier enfant).
    const avant = new Set(this.#lignes(selecteur).map((ligne) => ligne.id))
    event.detail.render = (element) => {
      rendu(element)
      this.#lignes(selecteur)
        .filter((ligne) => ligne.id && !avant.has(ligne.id))
        .forEach((ligne) => {
          ligne.classList.add("tn-notif-in")
          ligne.addEventListener("animationend", () => ligne.classList.remove("tn-notif-in"), { once: true })
        })
    }
  }

  // `targets` (sélecteur CSS) ou `target` (un id) : Turbo accepte les deux, et
  // ce projet se sert des deux — l'id pour la diffusion, la classe pour la
  // réponse (la même liste vit en double sur « Hey ! »).
  #selecteurDe(flux) {
    const cibles = flux.getAttribute("targets")
    if (cibles) return cibles
    const cible = flux.getAttribute("target")
    return cible ? `#${CSS.escape(cible)}` : null
  }

  // Les lignes concernées : celles qui portent la fiche de mouvement, qu'elles
  // soient la cible elle-même (un `remove` vise la ligne) ou ses enfants (un
  // `prepend` vise la liste).
  #lignes(selecteur) {
    const anime = ".tn-notif-line, .tn-notif-fade"
    const trouvees = []
    document.querySelectorAll(selecteur).forEach((noeud) => {
      if (noeud.matches(anime)) trouvees.push(noeud)
      noeud.querySelectorAll(anime).forEach((enfant) => trouvees.push(enfant))
    })
    return trouvees
  }

  get #reduced() {
    return window.matchMedia("(prefers-reduced-motion: reduce)").matches
  }

  // La durée vit dans la fiche CSS (motion/lignes_notif.css) et se LIT ici : un
  // chiffre recopié dans le JS est un chiffre qui diverge.
  #duree(token) {
    return parseFloat(getComputedStyle(document.documentElement).getPropertyValue(token)) || 0
  }

  toggle() {
    const panel = this.hasPanelTarget ? this.panelTarget : this.element
    panel.hidden ? this.#openPanel() : this.#closePanel()
  }

  // Glisse depuis le bord droit (motion/panneaux.css, .tn-panel-slide — fiche
  // 07-panel-reveal). `hidden` reste la porte d'entrée : `data-open="false"`
  // est posé AVANT de la retirer, puis un reflow sépare les deux changements —
  // sans lui le navigateur les fusionne en une frame et le panneau apparaît
  // déjà en place, sans glisser (piège classique décrit par le skill pour
  // modale/dropdown). État par défaut de `.tn-panel-slide` = ouvert : un code
  // qui poserait `hidden = false` sans passer par ici (tests, JS externe)
  // voit le panneau à sa place plutôt que hors-champ.
  #openPanel() {
    const panel = this.hasPanelTarget ? this.panelTarget : this.element
    panel.dataset.open = "false"
    panel.hidden = false
    void panel.offsetWidth
    panel.dataset.open = "true"
  }

  // Symétrique : on retire `hidden` seulement après la fermeture (durée lue
  // sur le token --tn-panel-close-dur), pas avant — sinon `display: none`
  // coupe le glissement net au lieu de le laisser jouer.
  #closePanel() {
    const panel = this.hasPanelTarget ? this.panelTarget : this.element
    panel.dataset.open = "false"
    // Garde reduced-motion : le CSS coupe déjà la transition (état final
    // immédiat), mais sans ce test le retrait du DOM traînerait quand même
    // 350ms derrière un panneau déjà invisible à l'écran.
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    const ms = reduced ? 0 : parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--tn-panel-close-dur")) || 0
    clearTimeout(this.closeTimeout)
    this.closeTimeout = setTimeout(() => { panel.hidden = true }, ms)
  }

  // #870 — ARBITRAGE : on PRÉVIENT, on ne neutralise pas.
  //
  // Trois issues étaient possibles quand la sidebar se ferme pendant un
  // enregistrement : neutraliser la fermeture, prévenir, ou faire survivre
  // l'enregistrement. Neutraliser piège l'utilisateur dans un panneau qu'il ne
  // peut plus quitter ; faire survivre demanderait de sortir le flux audio du
  // cycle de vie du contrôleur, pour un gain douteux. On prévient : c'est le
  // seul des trois qui n'enlève rien à personne.
  //
  // Ce qui n'était PAS acceptable, c'est le comportement d'avant — un
  // enregistrement en cours qui disparaît sans un mot, ce qui est exactement ce
  // qui est arrivé à Michael le 2026-08-24.
  close() {
    if (document.body.dataset.voiceRecording === "true") {
      const message = this.element.dataset.voiceRecordingWarning
      if (message && !window.confirm(message)) return
    }

    this.#closePanel()
    // La conversation ne survit pas à la fermeture : rouvrir la sidebar doit
    // rendre les SECTIONS, pas le salon d'il y a une heure.
    this.closeChat()
  }

  // ← du salon : on vide le frame ET son `src` (posé par la navigation de
  // frame) — sans ça, Turbo re-servirait la conversation au prochain passage.
  closeChat() {
    const frame = document.getElementById("ping_quick_reply")
    if (!frame) return
    frame.removeAttribute("src")
    frame.innerHTML = ""
  }

  onShortcut() { this.toggle() }

  onOpen() { this.#openPanel() }

  onKeydown(e) {
    if (e.key !== "Escape") return
    // Échap pèle par couches : d'abord la conversation, ensuite la sidebar.
    const frame = document.getElementById("ping_quick_reply")
    if (frame && frame.firstElementChild) return this.closeChat()
    this.close()
  }

  // #771 — la RECHERCHE dans les conversations de ping. Elle vivait sur l'écran
  // plein qu'on retire ; elle emménage ici plutôt que de disparaître avec lui.
  // Filtre client sur les jetons rendus : la rangée en porte vingt au plus, il
  // n'y a rien à aller chercher au serveur. Le jeton « + » ne se filtre jamais —
  // il est l'action, pas une conversation.
  filterPings(e) {
    const q = (e.target.value || "").trim().toLowerCase()
    this.element.querySelectorAll("[data-testid='notif-ping-avatar']").forEach((jeton) => {
      const nom = `${jeton.getAttribute("title") || ""} ${jeton.textContent}`.toLowerCase()
      jeton.hidden = q !== "" && !nom.includes(q)
    })
  }

  // Live filter over rendered notification rows.
  filter(e) {
    const q = (e.target.value || "").trim().toLowerCase()
    this.itemTargets.forEach((item) => {
      const match = q === "" || item.textContent.toLowerCase().includes(q)
      item.hidden = !match
    })
  }
}
