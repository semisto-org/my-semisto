import { Controller } from "@hotwired/stimulus"

// #752 — L'ARPENTAGE GPS : le designer marche le terrain avec le client, et le
// chemin parcouru devient un calque du plan.
//
// Un contrôleur À PART, et pas une section de plus dans `concept_canvas` : ce
// geste ne partage rien avec le dessin (pas de pointeur, pas de caméra, pas de
// gomme), il vit sur une échelle de temps de plusieurs dizaines de minutes, et
// `concept_canvas` fait déjà 1500 lignes. Il ne touche au canvas que par un
// seul `<g>` de tracé live.
//
// CE QU'IL NE FAIT PAS : la math Lambert. Le serveur livre les coefficients
// affines de la projection AU POINT D'ANCRAGE (`GeoAffine`) ; ici on n'applique
// qu'une affine à deux termes, pour l'affichage. La conversion qui fait foi est
// refaite au serveur, exacte, à l'enregistrement.
export default class extends Controller {
  static targets = ["live", "start", "panel", "status", "count", "pause", "stop", "notice"]
  static values = {
    affine: Object, url: String, conceptId: String,
    maxAccuracy: { type: Number, default: 20 },
    labelActive: String, labelPaused: String, labelPause: String, labelResume: String,
    labelSaving: String, labelDenied: String, labelUnavailable: String,
    labelLost: String, labelNoWakeLock: String, labelFailed: String, labelStatus: String,
    labelStop: String, labelRetry: String
  }

  connect() {
    this.fixes = []
    this.watchId = null
    this.wakeLock = null
    this.paused = false
    this.startedAt = null
    this.ticker = null
    this.onVisibility = () => this.handleVisibility()
    document.addEventListener("visibilitychange", this.onVisibility)
  }

  disconnect() {
    document.removeEventListener("visibilitychange", this.onVisibility)
    this.stopWatching()
    clearInterval(this.ticker)
  }

  // ── Le cycle ────────────────────────────────────────────────────────────
  async start() {
    if (!navigator.geolocation) return this.notify(this.labelUnavailableValue)
    this.fixes = []
    this.paused = false
    this.startedAt = Date.now()
    this.notify("")
    this.startWatching()
    this.ticker = setInterval(() => this.paint(), 1000)
    this.panelTarget.classList.remove("hidden")
    this.panelTarget.classList.add("flex")
    this.startTarget.classList.add("hidden")
    await this.requestWakeLock()
    this.paint()
  }

  togglePause() {
    this.paused = !this.paused
    // On COUPE la montre en pause plutôt que d'ignorer ses points : un GPS qui
    // tourne pour rien vide la batterie d'une matinée de terrain.
    if (this.paused) this.stopWatching()
    else this.startWatching()
    this.paint()
  }

  cancel() {
    this.finishTracking()
    this.fixes = []
    this.liveTarget.innerHTML = ""
    this.reset()
  }

  async stop() {
    this.finishTracking()
    const points = this.fixes
    if (!points.length) return this.reset()
    this.notify(this.labelSavingValue)
    try {
      const response = await fetch(this.urlValue, {
        method: "POST",
        headers: {
          "Content-Type": "application/json", Accept: "application/json",
          "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
        },
        body: JSON.stringify({ concept_id: this.conceptIdValue, points })
      })
      const body = await response.json().catch(() => ({}))
      if (!response.ok) return this.failed(body.error)
      this.fixes = []
      this.liveTarget.innerHTML = ""
      this.reset()
      // Le calque n'existe pas encore dans le DOM : on recharge la vue, qui le
      // rend avec tous les gestes des autres calques (œil, renommage, gomme).
      window.Turbo ? window.Turbo.visit(window.location.href, { action: "replace" })
                   : window.location.reload()
    } catch {
      this.failed()
    }
  }

  // L'échec ne jette RIEN : les points restent en mémoire, le bouton devient
  // « Réessayer ». C'est la promesse de l'issue quand le réseau manque au
  // moment de sauver — le GPS, lui, n'en a jamais eu besoin.
  failed(message) {
    this.notify(message || this.labelFailedValue)
    this.startTarget.classList.add("hidden")
    this.panelTarget.classList.remove("hidden")
    this.panelTarget.classList.add("flex")
    // Le bouton dit ce qu'il fait maintenant : les points sont toujours là.
    if (this.hasStopTarget) this.stopTarget.textContent = this.labelRetryValue
    this.paint()
  }

  reset() {
    if (this.hasStopTarget) this.stopTarget.textContent = this.labelStopValue
    this.startedAt = null
    clearInterval(this.ticker)
    this.ticker = null
    this.panelTarget.classList.add("hidden")
    this.panelTarget.classList.remove("flex")
    this.startTarget.classList.remove("hidden")
    this.notify("")
  }

  finishTracking() {
    this.stopWatching()
    this.releaseWakeLock()
    this.paused = false
  }

  // ── La montre GPS ───────────────────────────────────────────────────────
  startWatching() {
    if (this.watchId !== null) return
    this.watchId = navigator.geolocation.watchPosition(
      (position) => this.record(position),
      (error) => this.onError(error),
      { enableHighAccuracy: true, maximumAge: 0, timeout: 30000 }
    )
  }

  stopWatching() {
    if (this.watchId === null) return
    navigator.geolocation.clearWatch(this.watchId)
    this.watchId = null
  }

  record(position) {
    if (this.paused) return
    const { latitude, longitude, accuracy } = position.coords
    // Un point que le GPS annonce à plus de 20 m est du bruit sous couvert
    // d'arbres : on le compte comme écarté plutôt que de dessiner une étoile.
    if (Number.isFinite(accuracy) && accuracy > this.maxAccuracyValue) return
    this.fixes.push({ lat: latitude, lon: longitude, accuracy, at: position.timestamp || Date.now() })
    this.notify("")
    this.paint()
  }

  onError(error) {
    if (error && error.code === 1) {
      this.finishTracking()
      this.reset()
      return this.notify(this.labelDeniedValue)
    }
    // Signal perdu : on NE COUPE PAS. Safari rend `POSITION_UNAVAILABLE` sous
    // un hangar comme au fond d'un vallon, et l'arpentage doit reprendre tout
    // seul au retour du ciel. Le trou se verra sur le tracé, c'est honnête.
    this.notify(this.labelLostValue)
  }

  // Safari coupe la géolocalisation quand la PWA passe en arrière-plan et ne la
  // rend pas au retour : on redemande une montre neuve. Les points manquants
  // font un trou, que le serveur rendra comme une coupure du trait — jamais
  // comme une ligne droite à travers le jardin.
  handleVisibility() {
    if (document.visibilityState !== "visible" || !this.startedAt || this.paused) return
    this.stopWatching()
    this.startWatching()
    this.requestWakeLock()
  }

  // ── L'écran allumé ──────────────────────────────────────────────────────
  async requestWakeLock() {
    if (!("wakeLock" in navigator)) return this.notify(this.labelNoWakeLockValue)
    try {
      this.wakeLock = await navigator.wakeLock.request("screen")
    } catch {
      this.notify(this.labelNoWakeLockValue)
    }
  }

  releaseWakeLock() {
    this.wakeLock?.release?.().catch(() => {})
    this.wakeLock = null
  }

  // ── Le tracé live ───────────────────────────────────────────────────────
  //
  // Affine pure : le serveur a fait la math une fois pour toutes au point
  // d'ancrage. Sur l'emprise d'un concept, l'écart au calcul exact reste
  // millimétrique — et de toute façon ce chemin-ci ne sert QU'À VOIR.
  scenePoint(fix) {
    const a = this.affineValue
    const dlat = fix.lat - a.lat
    const dlon = fix.lon - a.lon
    return [
      (0.5 + a.x_per_lon * dlon + a.x_per_lat * dlat) * 1600,
      (0.5 + a.y_per_lon * dlon + a.y_per_lat * dlat) * 900
    ]
  }

  paint() {
    this.paintTrack()
    this.paintStatus()
  }

  paintTrack() {
    if (!this.hasLiveTarget) return
    const pts = this.fixes.map((fix) => this.scenePoint(fix))
      .filter(([x, y]) => x >= 0 && x <= 1600 && y >= 0 && y <= 900)
    if (pts.length < 2) return (this.liveTarget.innerHTML = "")
    const d = `M ${pts.map(([x, y]) => `${x.toFixed(1)},${y.toFixed(1)}`).join(" L ")}`
    const head = pts[pts.length - 1]
    this.liveTarget.innerHTML =
      `<path d="${d}" fill="none" stroke="#2a6fdb" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"></path>` +
      `<circle cx="${head[0].toFixed(1)}" cy="${head[1].toFixed(1)}" r="7" fill="#2a6fdb" fill-opacity="0.9"></circle>`
  }

  paintStatus() {
    if (this.hasStatusTarget) {
      this.statusTarget.textContent = this.paused ? this.labelPausedValue : this.labelActiveValue
    }
    if (this.hasCountTarget) {
      this.countTarget.textContent = this.labelStatusValue
        .replace("%{points}", String(this.fixes.length))
        .replace("%{duration}", this.duration())
    }
    if (this.hasPauseTarget) {
      this.pauseTarget.textContent = this.paused ? this.labelResumeValue : this.labelPauseValue
    }
  }

  duration() {
    if (!this.startedAt) return "0:00"
    const seconds = Math.floor((Date.now() - this.startedAt) / 1000)
    return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`
  }

  notify(message) {
    if (!this.hasNoticeTarget) return
    this.noticeTarget.textContent = message
    this.noticeTarget.classList.toggle("hidden", !message)
  }
}
