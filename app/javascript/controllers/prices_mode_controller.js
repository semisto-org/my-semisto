import { Controller } from "@hotwired/stimulus"

// 2026-10-28 — facture en prix HTVA ou TVAC : l'en-tête de la colonne du prix
// unitaire suit le choix (le calcul, lui, est fait par le serveur).
export default class extends Controller {
  static targets = ["head"]

  switch(event) {
    if (this.hasHeadTarget) this.headTarget.textContent = event.target.dataset.head
  }
}
