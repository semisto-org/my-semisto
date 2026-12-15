import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import { EXPANDED_KEY } from "../app/MyBar";
import { etiquettePourToi } from "./PanneauPourToi";
import { compterPourToi } from "./PourToi";
import type { PourToi } from "../api/myNotifications";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [], espace_membre: false,
  },
};

const NOTIFS: PourToi = {
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  a_toi: [{
    ids: [1], kind: "mention", phrase: "t'a mentionné dans", complement: null, acteurs: ["Julie"], acteurs_total: 1,
    title: "Tailler les pommiers", recording_id: 101, project: "Verger", hub_id: 1, created_at: "2026-12-01T10:00:00Z", count: 1,
  }],
  du_nouveau: [{
    ids: [5], kind: "todo_completed", phrase: "a terminé la tâche", complement: null, acteurs: ["Julie"], acteurs_total: 1,
    title: "Semer", recording_id: 105, project: "Verger", hub_id: 1, created_at: "2026-12-01T11:00:00Z", count: 1,
  }],
};

const BAR = {
  my_bar: {
    date: "2026-12-01",
    tasks: { today: 0, overdue: 0, week: 0 },
    next_event: null,
    poles: [],
    events: [],
    hours_today: 0,
  },
};

function stub() {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (corps: unknown) => Promise.resolve(new Response(JSON.stringify(corps), { status: 200 }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/notifications")) return ok({ my_notifications: structuredClone(NOTIFS) });
      if (url.endsWith("/my/bar")) return ok(BAR);
      if (url.endsWith("/my/messaging")) return ok({ messagerie: { hub: { id: 1, name: "Semisto Wallonie" }, non_lus: [], favoris: [], qg: { titre: "HQ", canaux: [] }, sections: [], directs: [], aucun_canal: true, aucun_direct: true, gardes_a_traiter: 0, fils_non_lus: null } });
      return ok({});
    }),
  );
}

function auTelephone() {
  vi.stubGlobal("matchMedia", (q: string) => ({
    matches: q.includes("max-width") || q.includes("coarse") || (q.includes("min-width") && !q.includes("768") && !q.includes("1024") ? false : q.includes("768") || q.includes("1024") ? false : false),
    media: q,
    addEventListener() {},
    removeEventListener() {},
  }));
}

function auBureau() {
  vi.stubGlobal("matchMedia", (q: string) => ({
    matches: q.includes("min-width"),
    media: q,
    addEventListener() {},
    removeEventListener() {},
  }));
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Panneau Pour toi", () => {
  beforeEach(() => {
    window.localStorage.clear();
    window.localStorage.setItem(EXPANDED_KEY, "1");
  });
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le compte et l'étiquette", () => {
    expect(compterPourToi(NOTIFS)).toBe(2);
    expect(compterPourToi(undefined)).toBe(0);
    expect(etiquettePourToi(0)).toBe("Pour toi");
    expect(etiquettePourToi(1)).toBe("Pour toi, 1 notification");
    expect(etiquettePourToi(2)).toBe("Pour toi, 2 notifications");
  });

  it("My Bar ouvre le panneau sur le côté ; Échap le referme et rend le focus", async () => {
    auBureau();
    stub();
    renderPage("/agenda");
    const barre = await screen.findByRole("navigation", { name: "My Bar" });
    const entree = await within(barre).findByRole("button", { name: /Pour toi/ });
    await waitFor(() => expect(entree).toHaveAccessibleName("Pour toi, 2 notifications"));
    fireEvent.click(entree);
    const panneau = await screen.findByRole("dialog", { name: "Pour toi" });
    expect(panneau).toHaveAttribute("data-mode", "cote");
    expect(entree).toHaveAttribute("aria-expanded", "true");
    await waitFor(() => expect(within(panneau).getByRole("heading", { name: "Pour toi" })).toHaveFocus());
    expect(within(panneau).getByRole("region", { name: "À toi de jouer" })).toBeInTheDocument();
    expect(within(panneau).getByRole("link", { name: "Tout l'historique" })).toHaveAttribute("href", "/notifications/historique");

    fireEvent.keyDown(panneau, { key: "Escape" });
    await waitFor(() => expect(screen.queryByRole("dialog", { name: "Pour toi" })).toBeNull());
    await waitFor(() => expect(entree).toHaveFocus());
  });

  it("/notifications redirige vers l'accueil et ouvre le panneau", async () => {
    auBureau();
    stub();
    const router = renderPage("/notifications");
    await waitFor(() => expect(router.state.location.pathname).toBe("/"));
    const panneau = await screen.findByRole("dialog", { name: "Pour toi" });
    expect(panneau).toBeInTheDocument();
    expect(router.state.location.state).toBeNull();
  });

  it("le rail desktop n'a plus « Pour toi »", async () => {
    auBureau();
    stub();
    renderPage("/");
    const rail = screen.getAllByRole("navigation", { name: "Navigation principale" })[0]!;
    expect(within(rail).queryByRole("link", { name: "Pour toi" })).toBeNull();
    expect(within(rail).queryByRole("button", { name: /Pour toi/ })).toBeNull();
  });

  it("« Plus » sur téléphone ouvre le panneau en plein écran", async () => {
    auTelephone();
    stub();
    renderPage("/");
    const mobile = screen.getAllByRole("navigation", { name: "Navigation principale" })[1]!;
    fireEvent.click(within(mobile).getByRole("button", { name: "Plus" }));
    const feuille = within(mobile).getByRole("dialog", { name: "Plus de destinations" });
    fireEvent.click(within(feuille).getByRole("button", { name: "Pour toi" }));
    const panneau = await screen.findByRole("dialog", { name: "Pour toi" });
    expect(panneau).toHaveAttribute("data-mode", "plein-ecran");
  });
});
