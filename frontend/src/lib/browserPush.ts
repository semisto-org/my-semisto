// Le côté navigateur du Web Push (service worker, permission, abonnement), d'après
// `app/javascript/controllers/push_controller.js` de la v1. Isolé ici pour que
// l'écran se teste sans navigateur réel.

export type PushProblem = "unsupported" | "not_configured";

export function problem(publicKey: string | null): PushProblem | null {
  if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) return "unsupported";
  if (!publicKey) return "not_configured";
  return null;
}

export const permission = (): NotificationPermission => Notification.permission;
export const requestPermission = () => Notification.requestPermission();

export const isInstalled = () => window.matchMedia?.("(display-mode: standalone)").matches || (window.navigator as Navigator & { standalone?: boolean }).standalone === true;

function keyInBytes(base64: string) {
  const padding = "=".repeat((4 - (base64.length % 4)) % 4);
  const raw = atob((base64 + padding).replace(/-/g, "+").replace(/_/g, "/"));
  return Uint8Array.from([...raw].map((c) => c.charCodeAt(0)));
}

// L'abonnement courant de CE navigateur, créé si `cle` est donnée.
export async function subscription(key?: string): Promise<PushSubscription | null> {
  const registration = key ? await navigator.serviceWorker.register("/service-worker") : await navigator.serviceWorker.getRegistration("/");
  if (!registration) return null;
  const existing = await registration.pushManager.getSubscription();
  if (existing || !key) return existing;
  return registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: keyInBytes(key) });
}

export async function unsubscribeSelf(): Promise<string | null> {
  const sub = await subscription();
  if (!sub) return null;
  const endpoint = sub.endpoint;
  await sub.unsubscribe();
  return endpoint;
}
