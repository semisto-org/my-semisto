import { Controller } from "@hotwired/stimulus"

// #815 — glisser-déposer dans le coffre, plusieurs fichiers à la fois.
//
// Verser douze photos de chantier demandait douze allers-retours dans un menu
// qu'il fallait redéplier à chaque fois. On les glisse maintenant sur la page.
//
// UPLOAD DIRECT : chaque fichier part vers ActiveStorage sans passer par une
// requête Rails, et seuls les `signed_id` sont postés au coffre. Sans ça, douze
// photos de 8 Mo transiteraient par un seul POST de 96 Mo — au-delà de ce que la
// plupart des reverse-proxies acceptent, et sans le moindre retour pendant la
// minute où ça monte.
//
// `@rails/activestorage` est importé DYNAMIQUEMENT, au premier fichier déposé :
// personne ne paie son poids en ouvrant simplement un coffre (même raison que
// pour Lexxy, cf. `config/importmap.rb`).
export default class extends Controller {
  static targets = ["overlay", "progress", "label", "signedIds", "form"]
  static values = { directUploadUrl: String }

  connect() {
    this.depth = 0
  }

  // `dragenter`/`dragleave` se déclenchent aussi en traversant les ENFANTS de la
  // zone : un simple booléen ferait clignoter le voile à chaque carte survolée.
  // On compte les entrées et les sorties.
  enter(event) {
    if (!this.#hasFiles(event)) return
    event.preventDefault()
    this.depth += 1
    this.overlayTarget.hidden = false
  }

  over(event) {
    if (!this.#hasFiles(event)) return
    event.preventDefault() // sans ça, le navigateur OUVRE le fichier au lieu de le laisser tomber
  }

  leave(event) {
    if (!this.#hasFiles(event)) return
    this.depth = Math.max(0, this.depth - 1)
    if (this.depth === 0) this.overlayTarget.hidden = true
  }

  async drop(event) {
    if (!this.#hasFiles(event)) return
    event.preventDefault()
    this.depth = 0
    this.overlayTarget.hidden = true

    const files = Array.from(event.dataTransfer.files)
    if (files.length === 0) return

    const { DirectUpload } = await import("@rails/activestorage")
    this.#showProgress(files.length)

    const ids = []
    for (const [index, file] of files.entries()) {
      this.#label(index + 1, files.length, file.name)
      try {
        ids.push(await this.#upload(DirectUpload, file))
      } catch {
        // Un fichier qui échoue au transfert ne bloque pas les autres : on pose
        // ce qui est passé, et le serveur dira ce qui manque.
      }
    }

    if (ids.length === 0) {
      this.#hideProgress()
      return
    }

    ids.forEach((id) => {
      const champ = document.createElement("input")
      champ.type = "hidden"
      champ.name = "upload[signed_ids][]"
      champ.value = id
      this.signedIdsTarget.appendChild(champ)
    })
    this.formTarget.requestSubmit()
  }

  #upload(DirectUpload, file) {
    return new Promise((resolve, reject) => {
      const upload = new DirectUpload(file, this.directUploadUrlValue, this)
      upload.create((error, blob) => (error ? reject(error) : resolve(blob.signed_id)))
    })
  }

  // Rappel d'ActiveStorage : c'est ici qu'on branche la progression réelle.
  directUploadWillStoreFileWithXHR(request) {
    request.upload.addEventListener("progress", (event) => {
      if (!event.lengthComputable) return
      this.progressTarget.value = Math.round((event.loaded / event.total) * 100)
    })
  }

  #showProgress(total) {
    this.progressTarget.hidden = false
    this.progressTarget.value = 0
    this.labelTarget.hidden = false
    this.#label(1, total, "")
  }

  #hideProgress() {
    this.progressTarget.hidden = true
    this.labelTarget.hidden = true
  }

  #label(index, total, name) {
    this.labelTarget.textContent = this.labelTarget.dataset.template
      .replace("%{index}", index)
      .replace("%{total}", total)
      .replace("%{name}", name)
  }

  #hasFiles(event) {
    return Array.from(event.dataTransfer?.types || []).includes("Files")
  }
}
