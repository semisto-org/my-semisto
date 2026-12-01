import { Controller } from "@hotwired/stimulus"

// Formulaire « Ajouter un outil » — le champ URL n'a de sens que pour un outil
// dont l'URL est la destination (lien externe, carte du Semisto Designer) : il
// n'apparaît (et n'est requis) que pour eux, et son libellé suit l'outil.
// Progressive enhancement : le HTML sert la rangée URL visible ; ce contrôleur
// la masque à la connexion si l'outil sélectionné n'en a pas besoin — sans JS,
// le formulaire complet reste utilisable.
export default class extends Controller {
  static targets = ["kind", "urlRow", "urlInput"]
  static values = { urlLabels: Object }

  connect() {
    this.toggle()
  }

  toggle() {
    const label = this.urlLabelsValue[this.kindTarget.value]
    const avecUrl = label !== undefined
    this.urlRowTarget.hidden = !avecUrl
    this.urlInputTarget.required = avecUrl
    if (!avecUrl) this.urlInputTarget.value = ""
    const libelle = this.urlRowTarget.querySelector("label")
    if (libelle && label) libelle.textContent = label
  }
}
