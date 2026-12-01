import { Controller } from "@hotwired/stimulus"

// ISC-1056 (#1167) — la DESCRIPTION d'une action, enregistrée à la volée dans
// la modale de détail. Même patron que `meeting_notes_controller` : `lexxy:change`
// débattu à 800 ms, flush à la sortie du champ (`focusout`) et à la fermeture
// de la modale (`disconnect`), jamais deux fois la même valeur (`lastSent`).
//
// Et la règle générale sortie du 2026-09-09, qui vaut ici aussi : **une
// sauvegarde de fond ne vide jamais rien**. Tant que l'éditeur n'a pas été
// hydraté (custom element non promu, clone de cache Turbo), sa `value` est une
// chaîne vide qui ne veut RIEN dire — on ne l'envoie pas. Vider une
// description est un geste humain explicite : il passe par une frappe, donc par
// un `lexxy:change`, donc par `touched`.
export default class extends Controller {
  static values = { url: String }

  connect() {
    this.lastSent = null
    this.touched = false
    this.timer = null
  }

  disconnect() {
    clearTimeout(this.timer)
    this.#save()
  }

  changed() {
    this.touched = true
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.#save(), 800)
  }

  flush() {
    clearTimeout(this.timer)
    this.#save()
  }

  async #save() {
    const editor = this.element.querySelector("lexxy-editor")
    if (!editor) return

    const value = editor.value
    if (typeof value !== "string") return
    // Rien n'a été tapé et le champ se lit vide : c'est l'éditeur qui n'est pas
    // prêt, pas une description effacée.
    if (!this.touched && value.trim() === "") return
    if (value === this.lastSent) return

    const body = new FormData()
    body.append("description", value)

    try {
      const response = await fetch(this.urlValue, {
        method: "PATCH",
        headers: {
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content,
          "Accept": "text/vnd.turbo-stream.html, text/html"
        },
        body
      })
      if (!response.ok) throw new Error(response.status)
      this.lastSent = value
    } catch {
      // La valeur reste ≠ lastSent : la prochaine frappe ou fermeture retente.
    }
  }
}
