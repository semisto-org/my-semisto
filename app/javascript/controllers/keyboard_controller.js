import { Controller } from "@hotwired/stimulus"
import { focusComposerField } from "focus_composer"

// Global keyboard shortcuts (ISC-78) — keymap alignée sur le RELEVÉ de
// l'article 1131 (Reference/Basecamp/00-shell §11), pas sur l'intuition :
//   1 → Activité (PAS l'accueil — leur `1` est l'activité) · 2 → Calendrier
//   3 → Rapports · 4 → La totale · ⇧H → Accueil · ⇧J / ⌘J / ⌘K → jump menu
//   ⇧A → Mes tâches (My Assignments — un seul écran d'assignations chez nous)
//   ⇧Y → mon activité · ⇧U → Compte · ⇧W → Brouillons · ⇧T/E/B → My Bar
//   ⇧S → sidebar · ⇧P → ping · ⇧Z → Shhh · ⇧D → aujourd'hui (calendrier)
//   ⇧G → retour au projet · ⇧F → filtre · ⇧C → champ de commentaire/chat
//   M/F → geste de l'écran · ←/→ → période · ? → aide · `:wq` → déconnexion
// Écarts consignés (table ISA 1131) : ⇧V (Do Today — pas d'écran), ⇧X et le
// ⇧D « mark as done » (exigent un focus de ligne que l'app n'a pas).
export default class extends Controller {
  static targets = ["help"]
  // `me` n'a plus d'usage depuis #742 (⇧Y mène à /my/activity, qui se borne
  // à l'utilisateur courant côté serveur), mais la valeur reste déclarée : le
  // layout la pose toujours, et un contrôleur Stimulus qui reçoit un
  // `data-*-value` non déclaré l'ignore en silence — autant que ce soit écrit.
  static values = { me: String }

  connect() {
    this.onKey = this.handle.bind(this)
    this.sequence = "" // buffer des dernières frappes hors-saisie, pour `:wq`
    document.addEventListener("keydown", this.onKey)
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKey)
  }

  handle(e) {
    // ⌘J / ⌘K — jump menu depuis n'importe où, même en train d'écrire :
    // c'est un vrai raccourci global (ISC-173 ; leur tableau donne les deux).
    if ((e.metaKey || e.ctrlKey) && !e.altKey && ["j", "k"].includes(e.key.toLowerCase())) {
      e.preventDefault()
      // Dans la Messagerie (2026-10-05), ⌘K est l'« Aller à… » de Slack : il
      // place le curseur dans la recherche des canaux et des personnes. ⌘J
      // garde le menu de saut global.
      const allerA = e.key.toLowerCase() === "k" && document.querySelector("[data-messagerie-target='recherche']")
      if (allerA) {
        allerA.focus()
        allerA.select()
        return
      }
      document.dispatchEvent(new CustomEvent("jump-menu:open"))
      return
    }

    if (e.metaKey || e.ctrlKey || e.altKey) return
    const tag = (e.target.tagName || "").toLowerCase()
    const typing = tag === "input" || tag === "textarea" || tag === "select" || e.target.isContentEditable

    if (e.key === "Escape" && this.hasHelpTarget && !this.helpTarget.hidden) { this.helpTarget.hidden = true; return }
    if (typing) return

    // `:wq` — leur easter egg vim : trois frappes consécutives déconnectent.
    // Le buffer ne retient que les deux dernières, hors champs de saisie.
    if (e.key.length === 1) {
      this.sequence = (this.sequence + e.key).slice(-3)
      if (this.sequence === ":wq") { this.logout(e); return }
    }

    if (e.key === "?") { e.preventDefault(); this.toggleHelp(); return }

    if (e.shiftKey) {
      switch (e.key.toLowerCase()) {
        case "h": e.preventDefault(); this.go("/"); break
        case "j": e.preventDefault(); document.dispatchEvent(new CustomEvent("jump-menu:open")); break
        case "s": e.preventDefault(); this.toggleSidebar(); break
        case "d": e.preventDefault(); this.clickOrGo('[data-shortcut="today"]', "/calendar"); break
        // ⇧A = My Assignments chez eux (leur `1` couvre l'activité). Même
        // écran que ⇧T chez nous : un seul écran d'assignations — écart consigné.
        case "a": e.preventDefault(); this.openTrayOrGo("tasks", "/my/tasks"); break
        // ⇧Y — « My Activity » : le fil d'activité filtré sur soi.
        // #742 — ⇧Y mène à « Mon activité », la page dédiée, et non plus au fil
        // du hub pré-filtré sur moi. Même destination que le « Voir tout » du
        // panneau et que l'entrée du menu avatar : une seule page « mon
        // activité », qu'on y arrive par le clavier, la barre ou le menu.
        case "y": e.preventDefault(); this.go("/my/activity"); break
        case "u": e.preventDefault(); this.go("/account"); break
        case "w": e.preventDefault(); this.go("/drafts"); break
        // ⇧G — remonter au projet : le 1er crumb de la barre permanente.
        case "g": this.clickIfPresent('[data-shortcut="project-home"]', e); break
        // ⇧M — « nouveau » de l'écran courant (message/carte/liste/doc…).
        case "m": this.clickIfPresent('[data-shortcut="new"], [data-shortcut="new-card"]', e); break
        // ⇧F — le filtre de l'écran (leur tableau le donne AVEC ⇧ ; le F nu
        // relevé sur les écrans de liste reste aussi câblé plus bas).
        case "f": this.focusIfPresent('[data-shortcut="filter"]', e); break
        // ⇧C — le champ de conversation de la page : chat ou commentaire.
        // #800 — `lexxy-editor` D'ABORD : depuis « Lexxy partout » (2026-08-17)
        // aucun composeur ne porte plus de `trix-editor`, et ce raccourci ne
        // matchait donc RIEN sur aucun écran. Trix reste listé pour les écrans
        // qui n'auraient pas encore migré — le jour où il n'en reste aucun, on
        // retire la moitié droite du sélecteur.
        case "c": this.focusIfPresent("form lexxy-editor, form trix-editor", e); break
        case "t": e.preventDefault(); this.openTrayOrGo("tasks", "/my/tasks"); break
        case "e": e.preventDefault(); this.openTrayOrGo("events", "/calendar?view=agenda"); break
        case "b": e.preventDefault(); this.openTrayOrGo("bookmarks", "/my/bookmarks"); break
        // ⇧N — « My Notes » (art. 1131) : le pad de la barre, pas les notifications.
        case "n": e.preventDefault(); this.openTrayOrGo("notes", "/my/notes"); break
        // ⇧O → « Vous avez des Boosts ! » (ISC-189 / art. 1131).
        case "o": e.preventDefault(); this.go("/boosts"); break
        // ⇧P → nouveau ping (ISC-60 / art. 1074 §5).
        // #771 — sa cible n'est plus l'écran plein (retiré) mais le composer de
        // la BARRE LATÉRALE. `focusOrGo` ne suffisait pas : le `<summary>` du
        // composer vit dans un `<aside hidden>`, et donner le focus à un élément
        // caché n'ouvre rien. Il faut donc ouvrir la barre D'ABORD.
        case "p": e.preventDefault(); this.openPingComposer(); break
        // ⇧Z → « Shhh… » : bascule le silence global (ISC-197 / art. 1131).
        case "z": e.preventDefault(); this.toggleSilence(); break
      }
      return
    }

    switch (e.key.toLowerCase()) {
      // M et F, sur CHACUN de leurs écrans de liste (relevé le 2026-08-01 :
      // « New list M », « Add a card M », « Start a new doc M », « Filter… F »).
      // L'écran déclare ses cibles ; le raccourci ne sait rien de l'outil.
      case "m": this.clickIfPresent('[data-shortcut="new"]', e); break
      case "f": this.focusIfPresent('[data-shortcut="filter"]', e); break
      // Leur rangée de chiffres (relevé §11.1) : 1 = Activité, pas l'accueil.
      case "1": e.preventDefault(); this.go("/activity"); break
      case "2": e.preventDefault(); this.go("/calendar"); break
      case "3": e.preventDefault(); this.go("/reports"); break
      case "4": e.preventDefault(); this.go("/everything"); break
      case "ArrowLeft":  this.clickIfPresent('[data-shortcut="prev"]', e); break
      case "ArrowRight": this.clickIfPresent('[data-shortcut="next"]', e); break
    }
  }

  toggleHelp() { if (this.hasHelpTarget) this.helpTarget.hidden = !this.helpTarget.hidden }
  // ⇧S opens the "Pings + Notifications" overlay (ISC-191) without navigating.
  toggleSidebar() { document.dispatchEvent(new CustomEvent("notifications-sidebar:toggle")) }
  go(path) { window.Turbo ? window.Turbo.visit(path) : (window.location = path) }
  clickOrGo(sel, path) { const el = document.querySelector(sel); el ? el.click() : this.go(path) }

  // `:wq` — le bouton de déconnexion vit dans le menu du compte (un button_to,
  // présent dans le DOM même menu fermé) : on soumet son formulaire.
  logout(e) {
    const button = document.querySelector('[data-testid="logout"]')
    if (!button) return
    e.preventDefault()
    button.closest("form")?.requestSubmit()
  }

  // Bascule « Shhh… » (⇧Z). Le bouton porte déjà l'état courant (silencer /
  // réactiver) : on clique celui qui est présent plutôt que de dupliquer la
  // logique côté JS.
  toggleSilence() {
    const button = document.querySelector('[data-testid="notif-silence"], [data-testid="notif-unsilence"]')
    if (button) return button.click()
    this.toggleSidebar() // sidebar fermée : on l'ouvre, le bouton devient cliquable
  }

  // Comme clickOrGo, mais pour une cible de SAISIE : cliquer un champ ne lui donne
  // pas le focus de façon fiable. Utilisé par ⇧P (nouveau ping, ISC-60).
  focusOrGo(sel, path) {
    const el = document.querySelector(sel)
    if (!el) return this.go(path)
    el.scrollIntoView({ block: "center", behavior: "smooth" })
    el.focus()
  }
  clickIfPresent(sel, e) { const el = document.querySelector(sel); if (el) { e.preventDefault(); el.click() } }

  // Comme clickIfPresent, mais pour un champ : on veut le curseur dedans, pas un clic.
  focusIfPresent(sel, e) {
    const el = document.querySelector(sel)
    if (!el) return
    e.preventDefault()
    el.scrollIntoView({ block: "center", behavior: "smooth" })
    // #800 — passe par le helper : `<lexxy-editor>.focus()` ne focalise rien, il
    // faut viser le contenteditable qu'il enveloppe. Le pourquoi est écrit là-bas.
    focusComposerField(el)
  }

  // Ouvre le panneau de la barre du bas, comme le ferait un clic sur son onglet.
  // #771 — ouvre la barre latérale si elle est fermée, puis déplie le composer
  // de ping. Deux temps, parce que le second dépend du premier : le `<details>`
  // du composer est dans le panneau, invisible et non focusable tant qu'il est
  // `hidden`. On laisse un tour de boucle d'événements au panneau pour paraître.
  openPingComposer() {
    const panneau = document.querySelector('[data-testid="notifications-sidebar"]')
    if (panneau?.hidden) document.dispatchEvent(new CustomEvent("notifications-sidebar:toggle"))

    requestAnimationFrame(() => {
      const composer = document.querySelector('[data-testid="ping-composer-toggle"]')
      if (!composer) return
      if (!composer.open) composer.querySelector("summary")?.click()
      composer.querySelector("summary")?.focus()
    })
  }

  openTrayOrGo(key, path) {
    const summary = document.querySelector(`[data-testid="tray-toggle-${key}"]`)
    if (!summary) return this.go(path)
    summary.click()
  }
}
