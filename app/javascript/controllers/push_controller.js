import { Controller } from "@hotwired/stimulus"

// Registers the service worker and subscribes the browser to Web Push,
// posting the subscription to the server. No-ops gracefully if the
// browser lacks support or no VAPID public key is configured.
//
// Deux usages, un seul contrôleur :
//   • le bouton nu de la page Hey! (aucune cible) — il parle par `alert`,
//     comme avant ;
//   • la section « App & notifications » des Réglages — elle a ses cibles
//     (`state`, `button`, `install`) et l'état s'y lit en permanence, sans
//     fenêtre modale.
//
// À CHAQUE MONTAGE, si la permission est déjà accordée, l'abonnement courant est
// renvoyé au serveur (création idempotente côté contrôleur). Un navigateur
// renouvelle parfois son abonnement, et le serveur supprime ceux que le service
// de push déclare morts (410/404) : sans ce renvoi, un Mac pouvait cesser de
// recevoir quoi que ce soit sans que personne ne le sache.
export default class extends Controller {
  static values = { vapidPublicKey: String, messages: Object }
  static targets = ["state", "button", "install"]

  connect() {
    this.refresh()
    this.resync()
  }

  async subscribe() {
    const problem = this.problem()
    if (problem) {
      this.say(problem, { alert: true })
      return
    }

    const permission = await Notification.requestPermission()
    if (permission !== "granted") {
      this.refresh()
      return
    }

    try {
      const subscription = await this.currentSubscription({ create: true })
      await this.send(subscription)
      this.say("active", { alert: true })
    } catch (error) {
      this.say("failed", { alert: true })
    }
  }

  // ── État affiché ─────────────────────────────────────────────────────────

  async refresh() {
    if (this.hasInstallTarget) {
      this.installTarget.hidden = this.standalone()
    }
    if (!this.hasStateTarget) return

    const problem = this.problem()
    if (problem) return this.show(problem, { button: false })
    if (Notification.permission === "denied") return this.show("denied", { button: false })

    const subscription = Notification.permission === "granted" ? await this.currentSubscription() : null
    if (subscription) this.show("active", { button: false })
    else this.show("inactive", { button: true })
  }

  async resync() {
    if (this.problem() || Notification.permission !== "granted") return
    try {
      const subscription = await this.currentSubscription()
      if (subscription) await this.send(subscription)
    } catch (error) {
      // silencieux : un renvoi raté se retente au prochain montage
    }
  }

  problem() {
    if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) return "unsupported"
    if (!this.vapidPublicKeyValue) return "not_configured"
    return null
  }

  standalone() {
    return window.matchMedia("(display-mode: standalone)").matches || window.navigator.standalone === true
  }

  show(key, { button }) {
    this.stateTarget.textContent = this.message(key)
    this.stateTarget.dataset.state = key
    if (this.hasButtonTarget) this.buttonTarget.hidden = !button
  }

  say(key, { alert: useAlert }) {
    if (this.hasStateTarget) {
      this.refresh()
    } else if (useAlert) {
      alert(this.message(key))
    }
  }

  message(key) {
    return this.messagesValue[key] || FALLBACK[key] || key
  }

  // ── Service worker & abonnement ──────────────────────────────────────────

  async currentSubscription({ create = false } = {}) {
    const registration = create
      ? await navigator.serviceWorker.register("/service-worker")
      : await navigator.serviceWorker.getRegistration("/")
    if (!registration) return null

    const existing = await registration.pushManager.getSubscription()
    if (existing || !create) return existing

    return registration.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey: this.urlBase64ToUint8Array(this.vapidPublicKeyValue)
    })
  }

  async send(subscription) {
    await fetch("/push_subscriptions", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content
      },
      body: JSON.stringify({ subscription: subscription.toJSON() })
    })
  }

  urlBase64ToUint8Array(base64String) {
    const padding = "=".repeat((4 - (base64String.length % 4)) % 4)
    const base64 = (base64String + padding).replace(/-/g, "+").replace(/_/g, "/")
    const raw = atob(base64)
    return Uint8Array.from([...raw].map((c) => c.charCodeAt(0)))
  }
}

// Le bouton de la page Hey! n'a pas de `messages` : ses textes d'avant restent.
const FALLBACK = {
  unsupported: "Ton navigateur ne supporte pas les notifications push.",
  not_configured: "Les notifications push ne sont pas encore configurées (clé VAPID manquante).",
  active: "Notifications activées !",
  failed: "L'activation des notifications a échoué. Réessaie dans un instant."
}
