// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "sentry"
// #848 — AVANT turbo-rails : c'est lui qui construit le consumer ActionCable au
// premier `<turbo-cable-stream-source>`, et l'adaptateur doit déjà être en place.
import "cable_state_shim"
import "@hotwired/turbo-rails"
// #1367 — APRÈS turbo-rails : le garde s'attache à la session déjà construite.
// Il empêche la visite différée d'une frame « advance » d'annuler une navigation
// pleine page partie juste avant elle (le clic avalé sans une trace).
import "frame_visit_guard"
// Une action qui revient sur la même page (boost, Suivi, coche...) garde la position de défilement.
import "preserve_scroll"
import "controllers"
import "trix"
// Le dictionnaire FR de Trix, AVANT actiontext : c'est au premier
// `<trix-editor>` monté que la barre d'outils est construite.
import "trix_fr"
import "@rails/actiontext"

// #751 — QUI REGARDE CE POSTE ? Le mode offline de Conceptio garde une copie du
// plan dans le Cache API, et l'iPad du bureau change de mains. Chaque page dit
// donc au service worker QUI la regarde ; lui supprime les caches de tout autre
// utilisateur (cf. `dropForeignCaches` dans app/views/pwa/service-worker.js).
//
// Le coût est nul quand personne n'a jamais activé le mode : `controller` est
// une lecture locale synchrone, et il ne vaut quelque chose que si un service
// worker contrôle DÉJÀ cette page. On n'enregistre rien, on ne demande rien.
if ("serviceWorker" in navigator && navigator.serviceWorker.controller) {
  const userId = document.querySelector('meta[name="current-user-id"]')?.content
  if (userId) navigator.serviceWorker.controller.postMessage({ type: "offline:session", userId: Number(userId) })
}
