import { Controller } from "@hotwired/stimulus"

// Aperçu des pièces jointes AVANT l'envoi (parité basecamp.com/5, ISC-595).
// Choisir un fichier ne poste plus rien : une miniature (image, vidéo) ou une
// pastille au nom du fichier apparaît dans le composer, chaque tuile porte son
// ✕, et rien ne part avant la soumission du formulaire — on voit ce qu'on va
// poster, on peut se raviser.
//
// Les miniatures passent par `URL.createObjectURL` : local, immédiat, pas un
// octet sur le réseau. Chaque URL créée est consignée puis RÉVOQUÉE — au
// re-rendu, à l'envoi, à la déconnexion — parce qu'une object URL vit aussi
// longtemps que le document, pas aussi longtemps que son <img> : dans une app
// Turbo où le document ne meurt jamais, l'oubli est une fuite mémoire.
export default class extends Controller {
  static targets = ["input", "list"]
  static values = { removeLabel: String }

  disconnect() {
    this.#revoke()
  }

  update() {
    this.#render()
  }

  // Le ✕ d'une tuile. Une FileList ne s'édite pas : on en reconstruit une via
  // DataTransfer sans le fichier retiré — la seule voie standard pour ôter UN
  // fichier d'une sélection sans jeter les autres.
  remove(event) {
    const index = Number(event.currentTarget.dataset.index)
    const transfer = new DataTransfer()
    Array.from(this.inputTarget.files)
      .filter((_, i) => i !== index)
      .forEach((file) => transfer.items.add(file))
    this.inputTarget.files = transfer.files
    this.#render()
  }

  // Après un envoi RÉUSSI, la sélection et ses tuiles n'ont plus d'objet. Sur
  // un échec, on ne touche à rien : l'utilisateur corrige et renvoie.
  reset(event) {
    if (event?.detail?.success === false) return

    this.inputTarget.value = ""
    this.#render()
  }

  #render() {
    this.#revoke()
    this.listTarget.textContent = ""
    Array.from(this.inputTarget.files).forEach((file, index) => {
      this.listTarget.appendChild(this.#tuile(file, index))
    })
  }

  #tuile(file, index) {
    const tuile = document.createElement("div")
    tuile.className = "relative"
    tuile.setAttribute("data-testid", "attachment-preview")
    tuile.appendChild(this.#apercu(file))
    tuile.appendChild(this.#croix(index, file.name))
    return tuile
  }

  // Image et vidéo se MONTRENT ; tout le reste se nomme. `preload="metadata"`
  // suffit à peindre la première image d'une vidéo sans la charger entière.
  #apercu(file) {
    if (file.type.startsWith("image/")) {
      const img = document.createElement("img")
      img.src = this.#url(file)
      img.alt = file.name
      img.className = "h-16 w-16 rounded-lg border border-loam-200 object-cover"
      return img
    }
    if (file.type.startsWith("video/")) {
      const video = document.createElement("video")
      video.src = this.#url(file)
      video.muted = true
      video.preload = "metadata"
      video.setAttribute("playsinline", "")
      video.className = "h-16 w-16 rounded-lg border border-loam-200 bg-loam-800 object-cover"
      return video
    }
    const pastille = document.createElement("span")
    pastille.className = "flex h-16 max-w-44 items-center rounded-lg border border-loam-200 bg-loam-50 px-2.5"
    const nom = document.createElement("span")
    // `textContent`, jamais du balisage : un nom de fichier est une donnée.
    nom.textContent = file.name
    nom.className = "truncate text-xs text-loam-600"
    pastille.appendChild(nom)
    return pastille
  }

  #croix(index, name) {
    const bouton = document.createElement("button")
    bouton.type = "button"
    bouton.textContent = "✕"
    bouton.className = "absolute -right-1.5 -top-1.5 flex h-5 w-5 items-center justify-center rounded-full bg-loam-700 text-xs text-white shadow transition hover:bg-loam-900"
    bouton.setAttribute("aria-label", `${this.removeLabelValue} : ${name}`)
    bouton.dataset.index = index
    bouton.setAttribute("data-action", "attachment-preview#remove")
    bouton.setAttribute("data-testid", "attachment-preview-remove")
    return bouton
  }

  #url(file) {
    const url = URL.createObjectURL(file)
    this.urls = this.urls ?? []
    this.urls.push(url)
    return url
  }

  #revoke() {
    if (this.urls) this.urls.forEach((url) => URL.revokeObjectURL(url))
    this.urls = []
  }
}
