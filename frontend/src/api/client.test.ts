import { afterEach, describe, expect, it, vi } from "vitest";
import { api, ApiError } from "./client";

function reply(status: number, body: unknown) {
  return vi.fn().mockResolvedValue(new Response(status === 204 ? null : JSON.stringify(body), { status }));
}

afterEach(() => vi.unstubAllGlobals());

describe("api", () => {
  it("passe par le cookie de session, sans jeton", async () => {
    const fetchMock = reply(200, { me: { id: 1 } });
    vi.stubGlobal("fetch", fetchMock);
    await api("/me");
    const [url, init] = fetchMock.mock.calls[0]!;
    expect(url).toBe("/api/v1/me");
    expect(init.credentials).toBe("same-origin");
    expect(init.headers.Authorization).toBeUndefined();
  });

  it("envoie le hub choisi et le corps en JSON", async () => {
    const fetchMock = reply(201, { id: 2 });
    vi.stubGlobal("fetch", fetchMock);
    await api("/recordings", { method: "POST", body: { title: "Tailler" }, hubId: 7 });
    const [, init] = fetchMock.mock.calls[0]!;
    expect(init.headers["X-Hub-Id"]).toBe("7");
    expect(init.headers["Content-Type"]).toBe("application/json");
    expect(init.body).toBe(JSON.stringify({ title: "Tailler" }));
  });

  it("lit le code d'erreur de l'enveloppe de l'API", async () => {
    vi.stubGlobal("fetch", reply(403, { error: { code: "insufficient_scope", required: "administratio" } }));
    await expect(api("/administratio/journal")).rejects.toMatchObject({ status: 403, code: "insufficient_scope" });
  });

  it("recharge la page une seule fois quand la session a expiré (pas de boucle)", async () => {
    sessionStorage.clear();
    const reload = vi.fn();
    vi.stubGlobal("location", { ...window.location, reload });
    vi.stubGlobal("fetch", reply(401, { error: { code: "unauthorized" } }));
    await expect(api("/me")).rejects.toBeInstanceOf(ApiError);
    vi.stubGlobal("fetch", reply(401, { error: { code: "unauthorized" } }));
    await expect(api("/me")).rejects.toBeInstanceOf(ApiError);
    expect(reload).toHaveBeenCalledTimes(1);
  });

  it("renvoie une session du portail expirée vers /my/login, pas vers la connexion d'équipe", async () => {
    sessionStorage.clear();
    const reload = vi.fn();
    const assign = vi.fn();
    vi.stubGlobal("location", { ...window.location, reload, assign });
    const meta = document.createElement("meta");
    meta.name = "session-kind";
    meta.content = "member_only";
    document.head.appendChild(meta);
    try {
      vi.stubGlobal("fetch", reply(401, { error: { code: "unauthorized" } }));
      await expect(api("/me")).rejects.toBeInstanceOf(ApiError);
      expect(assign).toHaveBeenCalledWith("/my/login");
      expect(reload).not.toHaveBeenCalled();
    } finally {
      meta.remove();
    }
  });

  it("refuse une réponse 200 qui n'est pas du JSON (page d'un proxy)", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(new Response("<html>proxy</html>", { status: 200 })));
    await expect(api("/me")).rejects.toMatchObject({ status: 200, code: "invalid_json" });
  });

  it("accepte une réponse vide (204)", async () => {
    vi.stubGlobal("fetch", reply(204, null));
    await expect(api("/recordings/1", { method: "DELETE" })).resolves.toBeUndefined();
  });
});
