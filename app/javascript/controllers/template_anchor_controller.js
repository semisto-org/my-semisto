import { Controller } from "@hotwired/stimulus"

// #811 — la date d'ancrage des modèles de listes, recopiée dans chaque carte.
//
// Chaque carte de modèle EST déjà son propre formulaire (elle poste son
// `template_id`), donc un `<form>` englobant qui porterait la date serait du HTML
// invalide. La date vit donc dans un champ visible unique, et ce contrôleur la
// recopie dans le champ caché de chaque carte à chaque frappe.
//
// Sans JS, les champs cachés gardent la valeur rendue par le serveur —
// aujourd'hui — et le contrôleur retombe de toute façon sur `Date.current` si la
// valeur est illisible. Le modèle se dépose donc toujours, daté d'aujourd'hui :
// une dégradation, pas une panne.
export default class extends Controller {
  static targets = ["source", "field"]

  sync() {
    const value = this.sourceTarget.value
    if (!value) return
    this.fieldTargets.forEach((field) => { field.value = value })
  }
}
