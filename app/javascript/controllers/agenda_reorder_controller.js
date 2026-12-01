import { Controller } from "@hotwired/stimulus"

// ISC-811 (T2 Réunions) — réordonner l'ordre du jour au glisser. Même patron
// que `subtask_reorder_controller` (la famille du drag des to-dos, PR #735-737) :
// on réarrange le DOM au lâcher, puis on PATCH l'ordre COMPLET ({ id, position }),
// relu du DOM vivant, jamais deviné côté serveur. Le serveur rediffuse ensuite
// la section chez tous les abonnés (D6) — l'acteur y compris, replace idempotent.
//
// La liste diffusée est user-agnostique : ce contrôleur vit dans le HTML de
// tout le monde. Le GESTE, lui, n'est armé que sous le wrapper
// `[data-agenda-editable="true"]` posé par le rendu par utilisateur — un
// lecteur ne peut pas même soulever une ligne. La vraie garde est au modèle
// (AgendaItem::NotOrganizer) : ici on ne fait que ne pas mentir.
//
// ── ISC-1589→1592 — AU DOIGT (retour Julie sur iPad, 2026-09-29) ────────────
//
// Deux chemins d'entrée, un seul résultat. La SOURIS garde le glisser-déposer
// HTML5 (`dragstart`…`drop`), qui marchait. Le DOIGT et le stylet n'y passent
// plus : sur Safari iPadOS, le drag HTML5 ne démarre qu'après un appui long, en
// concurrence avec la sélection de texte, l'aperçu des liens et le défilement —
// Julie n'obtenait rien. Au doigt, on suit donc les PointerEvent depuis la
// poignée : la ligne suit le doigt EN DIRECT (elle change de place dans la
// liste pendant qu'on glisse, c'est son propre retour visuel), et on persiste
// au lever. La poignée porte `touch-action: none` : posé sur elle, le doigt
// déplace le point au lieu de faire défiler la page ; partout ailleurs, la page
// défile comme avant.
const MARGE_DEFILEMENT = 56  // px du bord de l'écran où la page se met à défiler
const PAS_DEFILEMENT = 12

export default class extends Controller {
  static targets = ["row"]
  static values = { url: String }

  // La section se rediffuse chez tous les abonnés (D6) : si un autre
  // organisateur la fait rejouer pendant qu'un doigt glisse, ce contrôleur
  // disparaît en plein geste — ses écouteurs de fenêtre ne doivent pas lui
  // survivre.
  disconnect() {
    this.detacherPointeur()
  }

  get editable() {
    return this.element.closest('[data-agenda-editable="true"]') !== null
  }

  // ── Souris : glisser-déposer HTML5 ────────────────────────────────────────

  dragStart(event) {
    // Un drag au doigt est en cours : le drag natif qu'un appui long pourrait
    // déclencher en parallèle ne doit pas s'en mêler.
    if (!this.editable || this.pointerId !== undefined) { event.preventDefault(); return }
    this.dragging = event.currentTarget
    event.dataTransfer.effectAllowed = "move"
    // Une donnée NON vide : WebKit abandonne un drag dont le presse-papiers
    // est vide (et Firefox exige une donnée, quelle qu'elle soit).
    event.dataTransfer.setData("text/plain", this.dragging.dataset.agendaId || "agenda")
    requestAnimationFrame(() => this.dragging?.classList.add("opacity-40"))
  }

  dragEnd() {
    this.dragging?.classList.remove("opacity-40")
    this.dragging = null
  }

  dragOver(event) {
    if (!this.dragging) return
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
  }

  drop(event) {
    event.preventDefault()
    if (!this.dragging || event.currentTarget === this.dragging) return
    const target = event.currentTarget
    const rect = target.getBoundingClientRect()
    const after = event.clientY > rect.top + rect.height / 2
    target.parentNode.insertBefore(this.dragging, after ? target.nextSibling : target)
    this.persist()
  }

  // ── Doigt et stylet : PointerEvent depuis la poignée ──────────────────────

  // Michael, 2026-11-10 : « les utilisateurs ne trouvent pas que ça fonctionne
  // bien ». À la souris, le drag HTML5 ne montrait RIEN avant le lâcher (la
  // ligne restait en place, aucun repère d'insertion) et ne faisait pas défiler
  // la page. Depuis la POIGNÉE, la souris prend donc elle aussi ce chemin :
  // la ligne suit le curseur en direct et la page défile près des bords. Le
  // `preventDefault` du pointerdown empêche le drag natif de démarrer en
  // parallèle (et `dragStart` le refuse de toute façon pendant ce geste) ; le
  // drag HTML5 reste pour qui saisit la ligne ailleurs que par la poignée.
  pointerStart(event) {
    if (!event.isPrimary || (event.pointerType === "mouse" && event.button !== 0)) return
    if (!this.editable || this.pointerId !== undefined) return
    const row = event.currentTarget.closest('[data-agenda-reorder-target="row"]')
    if (!row) return

    event.preventDefault()
    this.pointerId = event.pointerId
    this.dragging = row
    this.ordreInitial = this.ordre()
    row.classList.add("opacity-60", "shadow-card", "relative", "z-10", "bg-white")

    this.onPointerMove = this.pointerMove.bind(this)
    this.onPointerEnd = this.pointerEnd.bind(this)
    // Écoutés sur la FENÊTRE, pas sur la poignée : la ligne change de place
    // dans le DOM pendant qu'on glisse, et déplacer un nœud rend la capture
    // du pointeur (mesuré : plus un seul `pointermove` sur la poignée après le
    // premier échange de place).
    window.addEventListener("pointermove", this.onPointerMove)
    window.addEventListener("pointerup", this.onPointerEnd)
    window.addEventListener("pointercancel", this.onPointerEnd)
  }

  pointerMove(event) {
    if (event.pointerId !== this.pointerId || !this.dragging) return
    event.preventDefault()
    this.defilerSiBord(event.clientY)

    // La ligne SOUS le doigt, hors celle qu'on porte : on la cherche dans la
    // liste plutôt que par `elementFromPoint`, que la capture du pointeur et la
    // ligne soulevée brouillent.
    const cible = this.rowTargets.find((row) => {
      if (row === this.dragging) return false
      const r = row.getBoundingClientRect()
      return event.clientY >= r.top && event.clientY <= r.bottom
    })
    if (!cible) return
    const r = cible.getBoundingClientRect()
    const apres = event.clientY > r.top + r.height / 2
    const reference = apres ? cible.nextSibling : cible
    if (reference !== this.dragging) cible.parentNode.insertBefore(this.dragging, reference)
  }

  pointerEnd(event) {
    if (event.pointerId !== this.pointerId) return
    const annule = event.type === "pointercancel"
    const ligne = this.dragging
    this.detacherPointeur()

    const change = this.ordre().join() !== this.ordreInitial.join()
    if (annule && change) {
      // Le système a repris la main (appel, geste de l'OS) : on remet la liste
      // comme on l'a trouvée plutôt que d'enregistrer une position accidentelle.
      const parent = ligne.parentNode
      this.ordreInitial.forEach((id) => parent.appendChild(this.rowTargets.find((r) => r.dataset.agendaId === id)))
    } else if (change) {
      this.persist()
    }
  }

  detacherPointeur() {
    if (this.pointerId === undefined) return
    window.removeEventListener("pointermove", this.onPointerMove)
    window.removeEventListener("pointerup", this.onPointerEnd)
    window.removeEventListener("pointercancel", this.onPointerEnd)
    this.dragging?.classList.remove("opacity-60", "shadow-card", "relative", "z-10", "bg-white")
    this.dragging = null
    this.pointerId = undefined
  }

  // ── Flèches « Monter » / « Descendre » (Michael, 2026-11-10) ──────────────
  // Un clic, un cran : la ligne échange sa place avec sa voisine dans le DOM,
  // puis on persiste l'ordre COMPLET relu du DOM, comme au glisser.
  moveUp(event) { this.deplacer(event, -1) }
  moveDown(event) { this.deplacer(event, 1) }

  deplacer(event, sens) {
    event.preventDefault()
    if (!this.editable) return
    const ligne = event.currentTarget.closest('[data-agenda-reorder-target="row"]')
    if (!ligne) return
    const voisine = sens < 0 ? ligne.previousElementSibling : ligne.nextElementSibling
    if (!voisine || !voisine.matches('[data-agenda-reorder-target="row"]')) return
    ligne.parentNode.insertBefore(ligne, sens < 0 ? voisine : voisine.nextSibling)
    ligne.classList.add("agenda-deplace")
    setTimeout(() => ligne.classList.remove("agenda-deplace"), 600)
    event.currentTarget.focus({ preventScroll: true })
    this.persist()
  }

  ordre() {
    return this.rowTargets.map((row) => row.dataset.agendaId)
  }

  defilerSiBord(y) {
    if (y < MARGE_DEFILEMENT) window.scrollBy(0, -PAS_DEFILEMENT)
    else if (y > window.innerHeight - MARGE_DEFILEMENT) window.scrollBy(0, PAS_DEFILEMENT)
  }

  persist() {
    if (!this.urlValue) return
    const order = this.rowTargets.map((row, position) => ({ id: Number(row.dataset.agendaId), position }))

    fetch(this.urlValue, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content,
        Accept: "application/json"
      },
      body: JSON.stringify({ order }),
      credentials: "same-origin"
    })
  }
}
