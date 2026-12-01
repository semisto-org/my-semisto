import { Controller } from "@hotwired/stimulus"

// 7b.4-V1.x T1 (ISC-515) — remplit latitude/longitude depuis le GPS du
// téléphone. Le refus ou l'échec ne bloque rien : la note se saisit sans
// coordonnées (elle sera simplement absente du plan).
export default class extends Controller {
  static targets = ["latitude", "longitude"]

  locate() {
    if (!navigator.geolocation) return
    navigator.geolocation.getCurrentPosition((pos) => {
      if (this.hasLatitudeTarget) this.latitudeTarget.value = pos.coords.latitude.toFixed(6)
      if (this.hasLongitudeTarget) this.longitudeTarget.value = pos.coords.longitude.toFixed(6)
    }, () => {}, { enableHighAccuracy: true, timeout: 10000 })
  }
}
