import { Controller } from "@hotwired/stimulus"

// 2026-11-04 — imprimer la page (affiches A3 des missions).
export default class extends Controller {
  print() { window.print() }
}
