// Le client de l'API /api/v1 pour l'app web.
//
// L'authentification passe par le cookie de session de l'écran (même origine) :
// aucun jeton n'est stocké dans le navigateur. Le serveur exige la même
// origine pour toute écriture, ce que fetch garantit en envoyant `Origin`.

import { noterHeureServeur } from "../lib/horloge";

export class ApiError extends Error {
  constructor(
    public readonly status: number,
    public readonly code: string,
    public readonly details: Record<string, unknown> = {},
  ) {
    super(`${status} ${code}`);
    this.name = "ApiError";
  }
}

export type ApiOptions = {
  method?: "GET" | "POST" | "PATCH" | "PUT" | "DELETE";
  body?: unknown;
  hubId?: number | null;
  signal?: AbortSignal;
  // La requête survit à la page qu'on quitte (marquer lu en ouvrant un lien).
  keepalive?: boolean;
  // A gesture that must not happen twice (money leaving): the same key, sent
  // again, makes the server answer with the first result.
  idempotencyKey?: string;
};

// Sans session valide, on recharge la page : Rails (qui sert /app derrière la
// connexion) renvoie vers l'écran de connexion et ramène ensuite ici.
// Une seule fois par minute : si le rechargement ne règle rien (serveur de dev
// sans connexion, 401 que l'écran ne voit pas), on ne boucle pas, l'erreur
// s'affiche. `reload()` et non `assign(pathname)` : un chemin « //x » serait lu
// comme une autre adresse.
const RELOAD_KEY = "api:401-reload";
// Une personne entrée par le portail (page marquée `session-kind` = member_only)
// dont la session a expiré repart de l'écran de connexion (/session/new, la
// porte unique depuis le 2026-12-16), pas d'un simple rechargement.
export function redirectToLogin(
  location: Location = window.location,
  storage: Storage = window.sessionStorage,
  doc: Document = document,
) {
  const last = Number(storage.getItem(RELOAD_KEY) ?? 0);
  if (Date.now() - last < 60_000) return;
  storage.setItem(RELOAD_KEY, String(Date.now()));
  const membreSeul = doc.querySelector('meta[name="session-kind"]')?.getAttribute("content") === "member_only";
  if (membreSeul) location.assign("/session/new");
  else location.reload();
}

export async function api<T>(path: string, options: ApiOptions = {}): Promise<T> {
  const headers: Record<string, string> = { Accept: "application/json" };
  // A file travels as multipart: the browser sets the boundary itself.
  const fichier = typeof FormData !== "undefined" && options.body instanceof FormData;
  if (options.body !== undefined && !fichier) headers["Content-Type"] = "application/json";
  if (options.hubId) headers["X-Hub-Id"] = String(options.hubId);
  if (options.idempotencyKey) headers["Idempotency-Key"] = options.idempotencyKey;

  const envoi = Date.now();
  const response = await fetch(`/api/v1${path}`, {
    method: options.method ?? "GET",
    headers,
    body: options.body === undefined ? undefined : fichier ? (options.body as FormData) : JSON.stringify(options.body),
    credentials: "same-origin",
    signal: options.signal,
    keepalive: options.keepalive,
  });

  noterHeureServeur(response.headers?.get?.("Date"), envoi, Date.now());

  if (response.status === 204) return undefined as T;
  const text = await response.text();
  let payload: unknown;
  try {
    payload = text ? JSON.parse(text) : {};
  } catch {
    // Une page HTML (proxy, erreur du serveur) n'est jamais une réponse valide.
    if (response.status === 401) redirectToLogin();
    throw new ApiError(response.status, response.ok ? "invalid_json" : "unknown", { body: text.slice(0, 500) });
  }

  if (!response.ok) {
    const error = (payload as { error?: { code?: string } | string }).error;
    const code = typeof error === "string" ? error : error?.code ?? "unknown";
    if (response.status === 401) redirectToLogin();
    throw new ApiError(response.status, code, payload as Record<string, unknown>);
  }
  return payload as T;
}
