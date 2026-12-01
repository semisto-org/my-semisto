import { Controller } from "@hotwired/stimulus"
import { placeDot } from "hill_curve"

// Inline snapshot pager (ISC-141): browse the timestamped Hill Chart snapshots
// "n/n ‹ ›" without leaving the page. Index 0 = latest (the live chart).
//
// #1035 — même géométrie que le composer : les points sont des éléments HTML
// posés en pourcentage, et la courbe vit dans `hill_curve.js`, partagée avec le
// serveur par sa formule (smoothstep) plutôt que recopiée de mémoire.
export default class extends Controller {
  static targets = ["dot", "dotLabel", "label", "counter"]
  static values = { snapshots: Array }

  connect() { this.index = 0 }

  prev() { this.go(this.index + 1) } // older
  next() { this.go(this.index - 1) } // newer

  go(i) {
    const snaps = this.snapshotsValue
    if (!snaps.length) return
    this.index = Math.max(0, Math.min(snaps.length - 1, i))
    const snap = snaps[this.index]
    Object.entries(snap.positions || {}).forEach(([id, pos]) => {
      placeDot(this.dotFor(id), this.labelDotFor(id), parseInt(pos, 10))
    })
    if (this.hasCounterTarget) this.counterTarget.textContent = `${this.index + 1}/${snaps.length}`
    if (this.hasLabelTarget && snap.label) this.labelTarget.textContent = snap.label
  }

  dotFor(id) { return this.dotTargets.find((d) => d.dataset.listId === id) }
  labelDotFor(id) { return this.dotLabelTargets.find((d) => d.dataset.listId === id) }
}
