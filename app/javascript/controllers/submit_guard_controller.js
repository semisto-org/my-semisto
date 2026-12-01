import { Controller } from "@hotwired/stimulus"

// #890 — un bouton qui ne peut RIEN faire ne doit pas être cliquable.
//
// Le menu ··· d'un ping portait deux formulaires dont le bouton restait actif
// même sans valeur : « Couverture » sans image choisie rechargeait la page sans
// rien changer (« je ne sais pas à quoi ça sert », Michael, 2026-08-24), et
// « Ajouter » sans personne choisie rendait un 404. Un bouton sans effet
// observable est pire qu'un bouton absent : il fait douter de tout le menu.
//
// Le garde est POSÉ AU CHARGEMENT et non seulement au `change` : sinon le
// bouton reste actif tant qu'on n'a rien touché, c'est-à-dire précisément dans
// l'état où le clic ne fait rien.
export default class extends Controller {
  static targets = ["field", "submit"]

  connect() { this.refresh() }

  // #867 — Michael, 2026-08-24 : « ne pas envoyer au clic sur <Enter>. Il faut
  // cliquer sur "Envoyer" pour envoyer le message. »
  //
  // Un champ texte UNIQUE dans un formulaire à bouton déclenche la SOUMISSION
  // IMPLICITE du HTML sur Entrée. C'est le cas de la réponse rapide de la
  // sidebar — et c'est la seule des trois surfaces de composer où Entrée
  // envoyait réellement (les deux autres sont des éditeurs Lexxy, mesurés).
  //
  // On coupe la soumission implicite, sans toucher au reste : ⌘/Ctrl+Entrée
  // reste libre, et le formulaire garde son bouton comme seul geste d'envoi.
  neverSubmitOnEnter(event) {
    if (event.key !== "Enter" || event.metaKey || event.ctrlKey || event.altKey) return

    event.preventDefault()
  }


  // Le geste d'un seul tenant : choisir le fichier APPLIQUE. C'est ce qui
  // supprime le clic dans le vide plutôt que de le rendre inoffensif.
  submitNow(event) {
    const champ = event.target
    if (champ.files && champ.files.length > 0) this.element.requestSubmit()
  }

  refresh() {
    const rempli = this.fieldTargets.some((f) =>
      f.type === "file" ? f.files && f.files.length > 0 : f.value.trim() !== ""
    )
    this.submitTargets.forEach((b) => {
      b.disabled = !rempli
      b.classList.toggle("cursor-not-allowed", !rempli)
      b.classList.toggle("opacity-50", !rempli)
    })
  }
}
