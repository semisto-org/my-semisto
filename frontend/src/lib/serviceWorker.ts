// Registers the app's service worker (/service-worker, served by Rails, scope "/")
// so Chrome offers « Installer My Semisto » from the React screens too, as it did
// on the v1 pages. The worker does nothing to normal browsing: its fetch handler
// returns early while no offline cache exists. Push subscription stays opt-in
// (pushNavigateur.ts); this only makes the app installable.
export function enregistrerServiceWorker(): void {
  if (typeof navigator === "undefined" || !("serviceWorker" in navigator)) return;
  window.addEventListener("load", () => {
    navigator.serviceWorker.register("/service-worker").catch(() => {
      // Not fatal: the app works without it, it just isn't installable.
    });
  });
}
