import { Controller } from "@hotwired/stimulus"
import { applyPose, poseOf } from "background_pose"

// L'orientation du fond de plan : le curseur, le champ en degrés et l'aperçu
// sur la scène restent d'accord entre eux. On tourne l'image du canvas EN
// DIRECT — caler un cliché de drone se fait à l'œil, contre les haies et les
// bâtiments visibles sous les calques ; un aller-retour serveur par degré
// rendrait le geste impraticable. Le POST du formulaire persiste, lui.
export default class extends Controller {
  static targets = ["slider", "degrees"]
  static values = { current: Number }

  preview(event) {
    this.apply(Number(event.currentTarget.value))
  }

  nudge(event) {
    this.apply(this.current() + Number(event.currentTarget.dataset.step))
  }

  useSuggestion(event) {
    this.apply(Number(event.currentTarget.dataset.degrees))
  }

  current() {
    return Number(this.degreesTarget.value) || 0
  }

  // Un seul point d'entrée : normalise dans 0..360, réaccorde les deux champs
  // (celui que l'utilisateur vient de bouger inclus — il est déjà à la bonne
  // valeur, l'écrire à nouveau ne coûte rien et évite un cas particulier),
  // puis repeint la scène.
  apply(degrees) {
    const value = Math.round((((degrees % 360) + 360) % 360) * 10) / 10
    this.sliderTarget.value = value
    this.degreesTarget.value = value
    this.currentValue = value

    // #1325 — l'angle n'est plus SEUL dans le transform : le fond porte aussi
    // sa pose (échelle, décalage). On recompose donc la chaîne entière depuis la
    // pose lue sur l'élément, au lieu d'écraser le tout par une rotation nue —
    // sinon ajuster l'orientation replacerait le fond au cadrage d'origine.
    const image = document.querySelector('[data-concept-canvas-target="backgroundImage"]')
    applyPose(image, poseOf(image), value)

    // #709 — la couche de tuiles porte le MÊME transform que l'image de fond :
    // les deux montrent la même ortho, elles doivent tourner ensemble ou le
    // zoom fin décollerait de la vue d'ensemble. `data-rotation-degrees` est
    // la source que le canvas relit pour recalculer son champ visible.
    const tiles = document.querySelector('[data-concept-canvas-target="tileLayer"]')
    if (tiles) {
      applyPose(tiles, poseOf(tiles), value)
      window.dispatchEvent(new CustomEvent("conceptio:background-rotated"))
    }

    const needle = document.querySelector('[data-concept-canvas-target="northNeedle"]')
    if (needle) needle.style.transform = `rotate(${value}deg)`
  }
}
