// Le côté navigateur du Web Push (service worker, permission, abonnement), d'après
// `app/javascript/controllers/push_controller.js` de la v1. Isolé ici pour que
// l'écran se teste sans navigateur réel.

export type ProblemePush = "unsupported" | "not_configured";

export function probleme(clePublique: string | null): ProblemePush | null {
  if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) return "unsupported";
  if (!clePublique) return "not_configured";
  return null;
}

export const permission = (): NotificationPermission => Notification.permission;
export const demanderPermission = () => Notification.requestPermission();

export const installee = () => window.matchMedia?.("(display-mode: standalone)").matches || (window.navigator as Navigator & { standalone?: boolean }).standalone === true;

function cleEnOctets(base64: string) {
  const bourrage = "=".repeat((4 - (base64.length % 4)) % 4);
  const brut = atob((base64 + bourrage).replace(/-/g, "+").replace(/_/g, "/"));
  return Uint8Array.from([...brut].map((c) => c.charCodeAt(0)));
}

// L'abonnement courant de CE navigateur, créé si `cle` est donnée.
export async function abonnement(cle?: string): Promise<PushSubscription | null> {
  const registration = cle ? await navigator.serviceWorker.register("/service-worker") : await navigator.serviceWorker.getRegistration("/");
  if (!registration) return null;
  const existant = await registration.pushManager.getSubscription();
  if (existant || !cle) return existant;
  return registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: cleEnOctets(cle) });
}

export async function seDesabonner(): Promise<string | null> {
  const sub = await abonnement();
  if (!sub) return null;
  const endpoint = sub.endpoint;
  await sub.unsubscribe();
  return endpoint;
}
