import { Controller } from "@hotwired/stimulus"

// 2026-10-28 — le formulaire d'une annonce de la marketplace : l'unité se
// cache pour une location (toujours « par journée »), le stock quand la
// quantité est illimitée, la commune quand c'est en visio.
export default class extends Controller {
  static targets = ["kind", "unit", "unlimited", "stock", "locationKind", "location"]

  connect() { this.sync() }

  sync() {
    const kind = this.kindTargets.find((r) => r.checked)?.value
    const where = this.locationKindTargets.find((r) => r.checked)?.value
    if (this.hasUnitTarget) this.unitTarget.hidden = kind === "rental"
    if (this.hasStockTarget && this.hasUnlimitedTarget) this.stockTarget.hidden = this.unlimitedTarget.checked
    if (this.hasLocationTarget) this.locationTarget.hidden = where === "online"
  }
}
