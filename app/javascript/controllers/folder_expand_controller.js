import { Controller } from "@hotwired/stimulus"

// Un dossier du coffre s'ouvre EN PLACE (V4) — et l'état revient au serveur
// (#569, calque de column_collapses) : ouvert ici, ouvert au prochain
// chargement, depuis n'importe quel appareil.
//
// La frame se charge à la PREMIÈRE ouverture — connect() couvre les dossiers
// rendus déjà ouverts par le serveur. Pas via `loading="lazy"` : une
// turbo-frame est `display: inline`, donc une boîte de hauteur nulle, et
// l'observateur de visibilité ne se déclenche jamais — mesuré au navigateur, le
// dossier s'ouvrait sur du vide indéfiniment.
//
// Et on annonce la FERMETURE : c'est `vault-keep-open` qui écoute, pour se
// couper dès qu'on referme un dossier à la main — comme chez eux
// (`folder-expand:collapsed@document->vault--folders-keep-open#disable`).
// Le serveur fait sa part de son côté : il fige l'état des autres dossiers
// avant d'éteindre l'interrupteur, pour que seul celui-ci se ferme.
export default class extends Controller {
  static targets = ["frame"]
  static values = { url: String }

  connect() {
    if (this.element.open) this.loadFrame()
  }

  toggled() {
    if (this.element.open) {
      this.loadFrame()
      // Sous « garder les dossiers ouverts », rien à écrire : la préférence
      // ouvre tout sans matérialiser dossier par dossier (#569) — et c'est ce
      // qui rend l'ouverture en masse de la bascule silencieuse ici.
      if (!this.keepOpenChecked) this.persist(true)
    } else {
      document.dispatchEvent(new CustomEvent("folder-expand:collapsed", { bubbles: true }))
      this.persist(false)
    }
  }

  loadFrame() {
    if (!this.hasFrameTarget) return
    const frame = this.frameTarget
    if (frame.getAttribute("src")) return
    frame.setAttribute("src", frame.dataset.src)
  }

  persist(open) {
    fetch(this.urlValue, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
      },
      body: JSON.stringify({ open: open ? "1" : "0" })
    })
  }

  get keepOpenChecked() {
    return !!document.querySelector("[data-vault-keep-open-target=checkbox]")?.checked
  }
}
