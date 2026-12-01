import { Controller } from "@hotwired/stimulus"

// #1110 (ISC-1023) — CRÉER LA PERSONNE EXTÉRIEURE SANS QUITTER L'ÉCRAN.
//
// Un seul geste : on tape un nom (l'e-mail est facultatif — on connaît rarement
// l'adresse d'un invité de visio), le serveur RETROUVE ou crée le contact,
// attribue la voix, et renvoie ce qu'il faut poser :
//
//   • l'option, ajoutée à TOUS les sélecteurs de la page — deux voix peuvent
//     être la même personne, et la deuxième ne doit pas redemander le nom ;
//   • le nom de la voix, peint sur ses répliques du transcript quand l'écran
//     d'attribution en affiche (#1109) ;
//   • le compteur, RÉDIGÉ par le serveur : le pluriel est une affaire d'i18n,
//     jamais de JavaScript.
//
// Ce contrôleur ne connaît pas la forme de l'écran : il ne cherche que des
// crochets (`data-testid`, `data-voice-label`) qui existent aussi bien dans la
// modale d'avant que dans la page d'attribution.
export default class extends Controller {
  static targets = ["nom", "email", "etat"]
  static values = { url: String, speaker: String, label: String }

  creer() {
    const nom = this.nomTarget.value.trim()
    if (!nom) return this.dire(this.element.dataset.erreurNom || "…")

    const body = new FormData()
    body.append("speaker_id", this.speakerValue)
    body.append("full_name", nom)
    if (this.hasEmailTarget) body.append("email", this.emailTarget.value.trim())

    this.dire("…")
    fetch(this.urlValue, {
      method: "POST",
      headers: {
        "Accept": "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
      },
      body
    })
      .then((r) => r.json().then((data) => (r.ok ? data : Promise.reject(data))))
      .then((data) => this.poser(data))
      .catch((data) => this.dire((data && data.error) || "⚠︎"))
  }

  poser(data) {
    this.ajouterOption(data.option)
    this.selectionner(data.option.value)
    this.renommer(data.voice)
    this.compter(data.counter)
    this.nomTarget.value = ""
    if (this.hasEmailTarget) this.emailTarget.value = ""
    this.dire(data.option.label)
  }

  // L'option va dans le groupe des personnes extérieures quand il existe, à la
  // fin du sélecteur sinon — un sélecteur qui n'avait encore aucun contact n'a
  // pas ce groupe.
  ajouterOption(option) {
    document.querySelectorAll('[data-testid="transcript-voice-select"]').forEach((select) => {
      if (select.querySelector(`option[value="${option.value}"]`)) return

      const opt = document.createElement("option")
      opt.value = option.value
      opt.textContent = option.label
      const groupes = select.querySelectorAll("optgroup")
      const dernier = groupes.length ? groupes[groupes.length - 1] : null
      ;(dernier || select).appendChild(opt)
    })
  }

  selectionner(valeur) {
    const select = this.mienSelect()
    if (select) select.value = valeur
  }

  renommer(voice) {
    if (!voice) return
    document
      .querySelectorAll(`[data-testid="transcript-speaker"][data-voice-label="${voice.label}"]`)
      .forEach((el) => { el.textContent = voice.name })
  }

  compter(texte) {
    const compteur = document.querySelector('[data-testid="transcript-voices-counter"]')
    if (compteur && texte) compteur.textContent = texte
  }

  // Le sélecteur de CETTE voix : celui qui porte la même étiquette, ou à défaut
  // celui de la même ligne — les deux existent selon l'écran.
  mienSelect() {
    const parLabel = document.querySelector(
      `[data-testid="transcript-voice-select"][data-voice-label="${this.labelValue}"]`
    )
    if (parLabel) return parLabel

    const ligne = this.element.closest('[data-testid="transcript-voice-row"]')
    return ligne ? ligne.querySelector('[data-testid="transcript-voice-select"]') : null
  }

  dire(texte) {
    if (this.hasEtatTarget) this.etatTarget.textContent = texte
  }
}
