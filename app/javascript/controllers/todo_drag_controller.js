import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// ISC-613 — déplacer une tâche au glisser : réordonner dans son conteneur, ou
// la déposer dans une autre liste / un groupe (#649) de la même page. On
// réarrange le DOM au lâcher, puis on PATCH l'ordre complet du conteneur
// d'ARRIVÉE — relu du DOM vivant, jamais deviné côté serveur — et celui du
// conteneur de DÉPART s'il diffère (le serveur ADOPTE un id étranger via
// `move_to_list!` avant de le positionner). L'unité déplacée est le
// <turbo-frame> de la ligne : il transporte ses états (édition, insertion,
// gestes du ···) avec elle.
//
// ── 2026-08-28 — GLISSER POUR IMBRIQUER (demande Michael) ───────────────────
//
// Le même geste porte désormais DEUX intentions : réordonner, ou ranger la
// tâche SOUS une autre, où elle devient une sous-tâche.
//
// **C'est le déplacement horizontal qui décide, pas une zone.** Le réflexe
// serait de découper la ligne d'accueil en trois bandes — haut : avant, milieu :
// dedans, bas : après. Ça ne marche pas ici : nos lignes font 28 px (parité
// Basecamp mesurée), la bande du milieu en ferait 11, et on créerait des
// sous-tâches en voulant réordonner. Une cible de 11 px n'est pas une cible.
//
// Le geste juste est celui des outliners (Workflowy, Things, Notion) : on glisse
// verticalement pour choisir OÙ, on pousse vers la DROITE pour choisir DEDANS.
// L'indentation n'est pas une métaphore de l'imbrication — elle EST
// l'imbrication, et un trait indenté sous une ligne allumée n'a besoin d'aucune
// légende. Sans poussée, le comportement est exactement celui d'avant : rien à
// désapprendre.
//
// Ce qui accueille est **la ligne au-dessus du trait**, jamais celle qu'on
// survole : l'œil lit un trait indenté comme « rangé sous ce qui le précède ».
//
// Le contrat visuel (trait, cible allumée, atterrissage) vit dans
// `application.css` sous `.tn-drop-*` — voir `docs/design-motion.md` § III.
//
// Glisser au bureau ; au doigt, le déplacement ET l'imbrication passent par le
// menu ··· (T-g), comme chez eux — un geste réservé à la souris n'est pas un
// geste, c'est une option pour la moitié des gens.
const SEUIL_IMBRICATION = 32   // un cran d'indentation
const HYSTERESIS = 8           // le retour coûte 8 px de moins : sinon un tremblement fait clignoter l'intention

export default class extends Controller {
  dragStart(event) {
    this.dragging = event.currentTarget
    this.source = this.containerOf(this.dragging)
    this.startX = event.clientX
    this.nesting = false
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "") // Firefox exige une donnée
    requestAnimationFrame(() => this.dragging.classList.add("tn-drag-lifted"))
  }

  dragEnd() {
    this.dragging?.classList.remove("tn-drag-lifted")
    this.clearIndicators()
    this.dragging = null
    this.host = null
  }

  dragOver(event) {
    if (!this.dragging) return
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"

    const target = event.currentTarget
    if (target === this.dragging) return this.clearIndicators()

    // Où tomberait le trait : avant ou après la ligne survolée.
    const rect = target.getBoundingClientRect()
    const after = event.clientY > rect.top + rect.height / 2

    // L'intention, à l'hystérésis près.
    const dx = event.clientX - this.startX
    const seuil = this.nesting ? SEUIL_IMBRICATION - HYSTERESIS : SEUIL_IMBRICATION
    const pousse = dx >= seuil

    // Ce qui accueillerait : la ligne AU-DESSUS du trait.
    const hote = after ? target : this.previousRow(target)
    this.nesting = pousse && this.peutAccueillir(hote)
    this.host = this.nesting ? hote : null
    this.placeIndicator(target, after)
  }

  drop(event) {
    if (!this.dragging) return
    event.preventDefault()
    event.stopPropagation() // sans quoi le ul parent rejouerait le drop en append

    if (this.nesting && this.host) return this.imbriquer(this.host)

    const target = event.currentTarget
    if (target !== this.dragging) {
      const rect = target.getBoundingClientRect()
      const after = event.clientY > rect.top + rect.height / 2
      const unit = this.unitOf(this.dragging)
      const ref = this.unitOf(target)
      ref.parentNode.insertBefore(unit, after ? ref.nextSibling : ref)
    }
    this.clearIndicators()
    this.persist()
  }

  // Lâcher sur le CONTENEUR lui-même : en fin de liste — c'est aussi la seule
  // porte d'un conteneur VIDE (une liste ou un groupe sans tâche).
  //
  // ⚠ `dragover` REMONTE de la ligne au conteneur, qui porte lui aussi une
  // action. Tant que les deux chemins faisaient la même chose (un
  // `preventDefault`), le doublon était invisible. Depuis que le survol DÉCIDE
  // d'une intention, il ne l'est plus : le second passage recalculait l'hôte
  // depuis la boîte du <ul>, ne trouvait aucune ligne au-dessus, et effaçait la
  // décision que le premier venait de prendre — l'imbrication ne s'armait
  // jamais. Le conteneur ne tranche donc que pour ce qui le vise VRAIMENT.
  containerDragOver(event) {
    if (!this.dragging) return
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
    if (event.target.closest?.("li[data-todo-drag-id]")) return // une ligne a déjà décidé

    this.nesting = false
    this.host = null
    this.markHost()
  }

  containerDrop(event) {
    if (!this.dragging) return
    event.preventDefault()
    event.currentTarget.appendChild(this.unitOf(this.dragging))
    this.clearIndicators()
    this.persist()
  }

  // ── L'imbrication ─────────────────────────────────────────────────────────

  // Le serveur décide (`Recording#nest_under_todo!`) et RÉPOND par les cadres :
  // la ligne déplacée s'en va, la ligne d'accueil se rejoue avec son tiroir
  // ouvert sur la nouvelle sous-tâche. On ne touche donc pas au DOM ici — un
  // réarrangement optimiste devrait être défait au moindre refus.
  imbriquer(host) {
    const id = this.dragging.dataset.todoDragId
    const hostId = host.dataset.todoDragId
    this.clearIndicators()

    fetch(`/todos/${id}/nest`, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content,
        Accept: "text/vnd.turbo-stream.html"
      },
      body: JSON.stringify({ host_id: hostId }),
      credentials: "same-origin"
    })
      .then(r => (r.ok ? r.text() : Promise.reject(r)))
      .then(html => Turbo.renderStreamMessage(html))
      .catch(() => {}) // un refus laisse l'écran tel quel : la ligne n'a pas bougé
  }

  // Une ligne ne peut accueillir que si elle est une tâche de LISTE, et la
  // ligne saisie ne s'imbrique que si elle n'est ni série, ni occurrence, ni
  // porteuse de sous-tâches. Le serveur tient les mêmes règles — c'est lui qui
  // décide ; l'écran ne fait que ne pas MENTIR en allumant une cible qui
  // refuserait ensuite.
  peutAccueillir(hote) {
    if (!hote || hote === this.dragging) return false
    if (hote.dataset.todoHost !== "true") return false
    return this.dragging.dataset.todoNestable === "true"
  }

  // ── Le trait ──────────────────────────────────────────────────────────────

  placeIndicator(target, after) {
    const ref = this.unitOf(target)
    const line = this.indicator()
    line.style.setProperty("--tn-drop-indent", this.nesting ? "32px" : "0px")
    const point = after ? ref.nextSibling : ref
    if (line.nextSibling !== point && line !== point) ref.parentNode.insertBefore(line, point)
    this.markHost()
  }

  indicator() {
    if (!this.line) {
      this.line = document.createElement("li")
      this.line.className = "tn-drop-line"
      this.line.setAttribute("aria-hidden", "true")
      this.line.dataset.testid = "todo-drop-line"
    }
    return this.line
  }

  markHost() {
    this.element.querySelectorAll(".tn-drop-host").forEach(el => el.classList.remove("tn-drop-host"))
    this.host?.classList.add("tn-drop-host")
  }

  clearIndicators() {
    this.line?.remove()
    this.element.querySelectorAll(".tn-drop-host").forEach(el => el.classList.remove("tn-drop-host"))
  }

  previousRow(row) {
    let unit = this.unitOf(row).previousElementSibling
    while (unit && unit !== this.line) {
      const candidate = unit.matches?.("li[data-todo-drag-id]") ? unit : unit.querySelector?.("li[data-todo-drag-id]")
      if (candidate) return candidate
      unit = unit.previousElementSibling
    }
    return null
  }

  // ── L'ordre ───────────────────────────────────────────────────────────────

  persist() {
    const destination = this.containerOf(this.dragging)
    if (!destination) return
    this.push(destination)
    if (this.source && this.source !== destination) this.push(this.source)
  }

  push(container) {
    const order = [...container.querySelectorAll("li[data-todo-drag-id]")]
      .map((row, position) => ({ id: Number(row.dataset.todoDragId), position }))
    fetch(`/todolists/${container.dataset.todoDragContainerId}/todos/reorder`, {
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

  containerOf(el) { return el.closest("[data-todo-drag-container-id]") }
  unitOf(el) { return el.closest("turbo-frame") || el }
}
