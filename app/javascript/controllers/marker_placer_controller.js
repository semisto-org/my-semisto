import { Controller } from "@hotwired/stimulus"

// Click on the plan image to fill the x/y (0–1) fields of the marker form.
export default class extends Controller {
  static targets = ["image", "x", "y"]

  place(event) {
    const rect = this.imageTarget.getBoundingClientRect()
    const x = ((event.clientX - rect.left) / rect.width).toFixed(4)
    const y = ((event.clientY - rect.top) / rect.height).toFixed(4)
    if (this.hasXTarget) this.xTarget.value = x
    if (this.hasYTarget) this.yTarget.value = y
  }
}
