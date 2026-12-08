import { cleanup, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderPage } from "../test/hubSettings";
import { repondreSommaireVide } from "../test/sommaireVide";

function stub(reponse: { status: number; body: unknown }) {
  const appels: { url: string; hub?: string }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      appels.push({ url, hub: headers["X-Hub-Id"] });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.startsWith("/api/v1/drafts/shared/")) return ok(reponse.body, reponse.status);
      return ok({});
    }),
  );
  return appels;
}

describe("Brouillon partagé pour relecture", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("se lit en lecture seule, dans le hub du lien, sans champ ni bouton d'écriture", async () => {
    const appels = stub({
      status: 200,
      body: {
        draft: {
          id: 5,
          kind: "message",
          title: "Rotation des cultures 2027",
          body_html: "<div>Trois parcelles, un cycle de quatre ans.</div><script>alert(1)</script>",
          author: "Léa Martin",
          destination: { id: 72, title: "Annonces", project_id: 7, project: "Cercle IT" },
          updated_at: "2026-12-01T10:00:00Z",
        },
      },
    });
    renderPage("/brouillons/partage/jeton5?hub=3");
    expect(await screen.findByTestId("partage-titre")).toHaveTextContent("Rotation des cultures 2027");
    expect(screen.getByTestId("partage-badge")).toHaveTextContent("Brouillon, pas encore publié");
    expect(screen.getByTestId("partage-signature")).toHaveTextContent("Brouillon de Léa Martin · pour Annonces · Cercle IT");
    expect(screen.getByTestId("partage-corps")).toHaveTextContent("Trois parcelles");
    expect(document.querySelector("article script")).toBeNull();
    expect(document.querySelector("article input, article textarea, article button")).toBeNull();
    expect(screen.getByTestId("partage-destination")).toHaveAttribute("href", "/projets/7/messages");
    expect(screen.getByTestId("partage-destination")).toHaveTextContent("Annonces");
    expect(appels.find((a) => a.url === "/api/v1/drafts/shared/jeton5")?.hub).toBe("3");
  });

  it("un refus 404 se dit sans distinguer jeton inconnu et projet fermé", async () => {
    stub({ status: 404, body: { error: { code: "not_found" } } });
    renderPage("/brouillons/partage/pasunjeton?hub=1");
    expect(await screen.findByTestId("partage-introuvable")).toHaveTextContent("tu n'as pas accès au projet");
    expect(screen.getByRole("heading", { level: 1, name: "Brouillon introuvable" })).toBeInTheDocument();
  });

  it("un 422 hub_required se dit comme un 404", async () => {
    stub({ status: 422, body: { error: { code: "hub_required" } } });
    renderPage("/brouillons/partage/jeton?hub=1");
    expect(await screen.findByTestId("partage-introuvable")).toBeInTheDocument();
  });
});
