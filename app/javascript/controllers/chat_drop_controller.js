import { Controller } from "@hotwired/stimulus"

// Glisser-déposer des fichiers dans un salon ou un ping (comme sur Slack).
//
// Lâchés n'importe où sur la conversation — le fil comme le composer — les
// fichiers REJOIGNENT le champ fichier du composer, à côté de ceux qu'on a déjà
// choisis au trombone. Rien ne part au lâcher : `change` est rejoué sur le
// champ, si bien que l'aperçu avant envoi (`attachment-preview`, ISC-595) montre
// les tuiles et que le bouton Envoyer s'arme (`chat-composer#refreshSend`).
// C'est le même geste que le trombone, par un autre chemin.
//
// Les écouteurs sont posés en CAPTURE : l'éditeur riche (Lexxy) a ses propres
// réactions au dépôt, et un fichier lâché sur le champ doit finir dans les
// pièces jointes, pas dans le texte ni ouvert par le navigateur.
//
// Sans composer (un lecteur non membre du projet, #1204), le contrôleur ne
// touche à rien : le navigateur garde son comportement.
export default class extends Controller {
  static targets = ["overlay"]

  connect() {
    this.depth = 0
  }

  // `dragenter`/`dragleave` se déclenchent aussi en traversant les ENFANTS : un
  // booléen ferait clignoter le voile à chaque ligne survolée. On compte.
  enter(event) {
    if (!this.#accepte(event)) return
    event.preventDefault()
    this.depth += 1
    this.#voile(true)
  }

  over(event) {
    if (!this.#accepte(event)) return
    event.preventDefault() // sans ça, le navigateur OUVRE le fichier
    event.dataTransfer.dropEffect = "copy"
  }

  leave(event) {
    if (!this.#accepte(event)) return
    this.depth = Math.max(0, this.depth - 1)
    if (this.depth === 0) this.#voile(false)
  }

  drop(event) {
    if (!this.#accepte(event)) return
    event.preventDefault()
    event.stopPropagation()
    this.depth = 0
    this.#voile(false)

    const deposes = Array.from(event.dataTransfer.files)
    if (deposes.length === 0) return

    // Une FileList ne s'édite pas : on en reconstruit une qui garde les fichiers
    // déjà choisis et y ajoute ceux qu'on vient de lâcher.
    const champ = this.#champ()
    const transfert = new DataTransfer()
    Array.from(champ.files).forEach((f) => transfert.items.add(f))
    deposes.forEach((f) => transfert.items.add(f))
    champ.files = transfert.files
    champ.dispatchEvent(new Event("change", { bubbles: true }))

    // On reprend la main au clavier : ⌘/Ctrl+Entrée envoie, ou on ajoute un mot.
    this.element.querySelector("lexxy-editor, [data-chat-composer-target=field]")?.focus()
  }

  #champ() {
    return this.element.querySelector("[data-attachment-preview-target=input]")
  }

  // Seulement des FICHIERS (un texte sélectionné qu'on glisse déclenche aussi
  // `dragover`) et seulement s'il y a un composer pour les recevoir.
  #accepte(event) {
    const types = event.dataTransfer?.types
    return !!types && Array.from(types).includes("Files") && !!this.#champ()
  }

  #voile(visible) {
    if (this.hasOverlayTarget) this.overlayTarget.hidden = !visible
  }
}
