import { Controller } from "@hotwired/stimulus"

// Docs & Files — LE GLISSER DU COFFRE. Deux intentions, un seul contrôleur.
//
// #1177 — ranger un fichier ou un dossier DANS un dossier ne se faisait que par
// un détour : cocher la case, viser la barre de sélection, choisir la
// destination dans un `select`, cliquer « Déplacer ». Trois gestes et une visée
// pour ce qui devrait en être un seul. Le glisser-déposer existait déjà dans le
// coffre, mais pour deux AUTRES gestes — accueillir les fichiers venus du bureau
// (`vault_drop`, #815) et réordonner les lignes en tri manuel (l'ancien
// `vault_sort`, dont ce fichier reprend le rôle).
//
// ── POURQUOI UN SEUL CONTRÔLEUR ─────────────────────────────────────────────
//
// Ranger et réordonner écoutent la MÊME ligne. Deux contrôleurs sur le même
// `dragover` prennent chacun une décision que l'autre efface — c'est exactement
// le défaut que `todo_drag` a payé entre sa ligne et son conteneur (§
// containerDragOver). Une ligne, un contrôleur, une décision.
//
// ── L'INTENTION, C'EST L'INDENTATION — PAS UNE MIRE ─────────────────────────
//
// En tri manuel, les deux intentions coexistent, et c'est le déplacement
// HORIZONTAL qui tranche, jamais une bande à viser : nos lignes se suivent sans
// écart, découper leur hauteur en trois bandes ferait une cible de quelques
// pixels, et on rangerait dans un dossier en voulant réordonner. Le geste juste
// est celui des outliners (Workflowy, Things, Notion), déjà écrit ici pour les
// tâches : on glisse verticalement pour choisir OÙ, on pousse vers la DROITE
// pour choisir DEDANS. Sans poussée, le comportement est exactement celui
// d'avant — rien à désapprendre.
//
// Dans les trois autres tris, aucun réordonnancement n'existe : survoler une
// ligne de dossier n'a pas d'autre sens que « range-le là », et exiger une
// poussée serait un péage sans contrepartie.
//
// ── CE QU'ON N'INVENTE PAS ──────────────────────────────────────────────────
//
// Le vocabulaire visuel (`tn-drag-lifted`, `tn-drop-host`, `tn-landed`,
// `.tn-drop.is-drag-over`, `.tn-unfiled` révélé par `.is-filing`) est celui de
// `application.css`, contrat dans `docs/design-motion.md` § III. Le chemin
// d'écriture est celui de la barre de sélection et du ··· : `vault_items#bulk`
// avec `bulk_action=move`. Aucun endpoint neuf, aucune classe neuve.
//
// Au doigt, comme partout dans Terranova, le rangement passe par la case + la
// barre de sélection : un geste réservé à la souris n'est pas un geste.
const SEUIL_RANGEMENT = 32 // un cran d'indentation
const HYSTERESIS = 8 // le retour coûte 8 px de moins : sinon un tremblement fait clignoter l'intention
const CLE_ARRIVEE = "tn-vault-landed"

export default class extends Controller {
  static targets = ["item", "form", "ids", "destination", "up"]
  static values = { url: String, manual: Boolean }

  // Le dépôt recharge la page (Turbo suit la redirection du POST), donc
  // l'atterrissage ne peut pas se jouer dans la foulée du lâcher : il se
  // signale au rendu SUIVANT. C'est la ligne du DOSSIER qui pulse — c'est elle
  // qui a reçu quelque chose ; l'élément rangé, lui, n'est plus là pour le dire.
  //
  // L'APERÇU EN CACHE DE TURBO NE CONSOMME PAS L'ARRIVÉE. Turbo Drive peint
  // d'abord l'instantané mis en cache de l'URL — c'est justement celle d'où l'on
  // vient — avant le vrai rendu. Sans cette garde, l'aperçu prendrait la marque,
  // la vieille liste pulserait une fraction de seconde, et le rendu réel
  // arriverait sans rien.
  connect() {
    if (document.documentElement.hasAttribute("data-turbo-preview")) return

    const id = sessionStorage.getItem(CLE_ARRIVEE)
    if (!id) return
    sessionStorage.removeItem(CLE_ARRIVEE)
    this.itemTargets.find((el) => el.dataset.id === id)?.classList.add("tn-landed")
  }

  // — Le glissement ————————————————————————————————————————————————————

  start(event) {
    this.dragging = event.currentTarget
    this.startX = event.clientX
    this.filing = false
    this.host = null
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "") // Firefox exige une donnée
    requestAnimationFrame(() => this.dragging?.classList.add("tn-drag-lifted"))
    // « Remonter dans … » n'apparaît QUE pendant le glissement : au repos, le
    // coffre ne gagne pas un rectangle de plus.
    this.element.classList.add("is-filing")
  }

  over(event) {
    if (!this.dragging) return
    const cible = event.currentTarget
    if (cible === this.dragging) return
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"

    this.filing = this.veutRanger(event, cible)
    this.host = this.filing ? cible : null
    this.marquerHote()

    // Le réordonnancement du tri manuel, INCHANGÉ — il ne joue que là où il
    // existe, et seulement tant qu'on ne range pas dedans.
    if (this.manualValue && !this.filing) {
      const rect = cible.getBoundingClientRect()
      const avant = event.clientX < rect.left + rect.width / 2
      cible.parentNode.insertBefore(this.dragging, avant ? cible : cible.nextSibling)
    }
  }

  drop(event) {
    if (!this.dragging) return
    event.preventDefault()
    event.stopPropagation()

    if (this.filing && this.host) return this.ranger(this.host.dataset.id)

    this.effacerReperes()
    if (this.manualValue) this.persist()
  }

  end() {
    this.dragging?.classList.remove("tn-drag-lifted")
    this.dragging = null
    this.filing = false
    this.host = null
    this.element.classList.remove("is-filing")
    this.effacerReperes()
  }

  // — « Remonter dans <dossier parent> » ————————————————————————————————

  overUp(event) {
    if (!this.dragging) return
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
    this.filing = false
    this.host = null
    this.marquerHote()
    event.currentTarget.classList.add("is-drag-over")
  }

  // `dragleave` part aussi quand le pointeur entre dans un enfant — on ne
  // nettoie que sur une vraie sortie.
  leaveUp(event) {
    if (!event.currentTarget.contains(event.relatedTarget)) {
      event.currentTarget.classList.remove("is-drag-over")
    }
  }

  dropUp(event) {
    if (!this.dragging) return
    event.preventDefault()
    event.stopPropagation()
    event.currentTarget.classList.remove("is-drag-over")
    this.ranger(event.currentTarget.dataset.parentId)
  }

  // — La décision ———————————————————————————————————————————————————————

  // Une ligne ne peut accueillir que si c'est un DOSSIER. L'écran ne s'allume
  // donc jamais là où le serveur refuserait ensuite — un contenant qui refuse
  // après coup est pire qu'un contenant qui n'a jamais brillé.
  veutRanger(event, cible) {
    if (cible.dataset.kind !== "folder") return false
    if (!this.manualValue) return true

    const seuil = this.filing ? SEUIL_RANGEMENT - HYSTERESIS : SEUIL_RANGEMENT
    return event.clientX - this.startX >= seuil
  }

  // — La persistance ————————————————————————————————————————————————————

  // UN seul formulaire pour toute la liste, et c'est celui de la barre de
  // sélection : `vault_items#bulk`, `bulk_action=move`, un lot d'un élément. Le
  // serveur relit toujours la sélection depuis `vault.children`, donc
  // l'isolation vaut ici sans un mot de plus. Turbo suit la redirection : la
  // liste se re-rend, l'élément a quitté le niveau courant.
  ranger(folderId) {
    if (!this.hasFormTarget || !folderId || !this.dragging) return

    this.idsTarget.value = this.dragging.dataset.id
    this.destinationTarget.value = folderId
    sessionStorage.setItem(CLE_ARRIVEE, folderId)
    this.effacerReperes()
    this.formTarget.requestSubmit()
  }

  // L'ordre manuel part ENTIER plutôt qu'en « celui-ci passe en 3e » : le
  // serveur n'a rien à recalculer, et deux rangements concurrents ne peuvent pas
  // s'entrelacer en un ordre que personne n'a voulu.
  persist() {
    if (!this.urlValue) return

    const ids = this.itemTargets.map((el) => el.dataset.id)
    fetch(this.urlValue, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
      },
      body: JSON.stringify({ ids })
    })
  }

  // — Les repères ———————————————————————————————————————————————————————

  marquerHote() {
    this.itemTargets.forEach((el) => el.classList.remove("tn-drop-host"))
    this.host?.classList.add("tn-drop-host")
  }

  effacerReperes() {
    this.itemTargets.forEach((el) => el.classList.remove("tn-drop-host"))
    if (this.hasUpTarget) this.upTarget.classList.remove("is-drag-over")
  }
}
