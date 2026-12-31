import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import { EXPANDED_KEY } from "../app/MyBar";
import { forYouLabel } from "./ForYouPanel";
import { countForYou } from "./ForYou";
import type { ForYou } from "../api/myNotifications";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [], member_space: false,
  },
};

const NOTIFS: ForYou = {
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  is_yours: [{
    ids: [1], kind: "mention", sentence: "t'a mentionné dans", complement: null, actors: ["Julie"], actors_total: 1,
    title: "Tailler les pommiers", recording_id: 101, project: "Verger", hub_id: 1, created_at: "2026-12-01T10:00:00Z", count: 1,
  }],
  has_news: [{
    ids: [5], kind: "todo_completed", sentence: "a terminé la tâche", complement: null, actors: ["Julie"], actors_total: 1,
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
      const ok = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/notifications")) return ok({ my_notifications: structuredClone(NOTIFS) });
      if (url.endsWith("/my/bar")) return ok(BAR);
      if (url.endsWith("/my/messaging")) return ok({ messaging: { hub: { id: 1, name: "Semisto Wallonie" }, unread: [], favorites: [], qg: { title: "HQ", channels: [] }, sections: [], directs: [], no_channel: true, no_direct_message: true, guards_to_process: 0, unread_threads: null } });
      return ok({});
    }),
  );
}

function toPhone() {
  vi.stubGlobal("matchMedia", (q: string) => ({
    matches: q.includes("max-width") || q.includes("coarse") || (q.includes("min-width") && !q.includes("768") && !q.includes("1024") ? false : q.includes("768") || q.includes("1024") ? false : false),
    media: q,
    addEventListener() {},
    removeEventListener() {},
  }));
}

function toDesktop() {
  vi.stubGlobal("matchMedia", (q: string) => ({
    matches: q.includes("min-width"),
    media: q,
    addEventListener() {},
    removeEventListener() {},
  }));
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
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
    expect(countForYou(NOTIFS)).toBe(2);
    expect(countForYou(undefined)).toBe(0);
    expect(forYouLabel(0)).toBe("Pour toi");
    expect(forYouLabel(1)).toBe("Pour toi, 1 notification");
    expect(forYouLabel(2)).toBe("Pour toi, 2 notifications");
  });

  it("My Bar ouvre le panneau sur le côté ; Échap le referme et rend le focus", async () => {
    toDesktop();
    stub();
    renderPage("/agenda");
    const bar = await screen.findByRole("navigation", { name: "My Bar" });
    const entry = await within(bar).findByRole("button", { name: /Pour toi/ });
    await waitFor(() => expect(entry).toHaveAccessibleName("Pour toi, 2 notifications"));
    fireEvent.click(entry);
    const panel = await screen.findByRole("dialog", { name: "Pour toi" });
    expect(panel).toHaveAttribute("data-mode", "cote");
    expect(entry).toHaveAttribute("aria-expanded", "true");
    await waitFor(() => expect(within(panel).getByRole("heading", { name: "Pour toi" })).toHaveFocus());
    expect(within(panel).getByRole("region", { name: "À toi de jouer" })).toBeInTheDocument();
    expect(within(panel).getByRole("link", { name: "Tout l'historique" })).toHaveAttribute("href", "/notifications/history");

    fireEvent.keyDown(panel, { key: "Escape" });
    await waitFor(() => expect(screen.queryByRole("dialog", { name: "Pour toi" })).toBeNull());
    await waitFor(() => expect(entry).toHaveFocus());
  });

  it("/notifications redirige vers l'accueil et ouvre le panneau", async () => {
    toDesktop();
    stub();
    const router = renderPage("/notifications");
    await waitFor(() => expect(router.state.location.pathname).toBe("/"));
    const panel = await screen.findByRole("dialog", { name: "Pour toi" });
    expect(panel).toBeInTheDocument();
    expect(router.state.location.state).toBeNull();
  });

  it("le rail desktop n'a plus « Pour toi »", async () => {
    toDesktop();
    stub();
    renderPage("/");
    const rail = screen.getAllByRole("navigation", { name: "Navigation principale" })[0]!;
    expect(within(rail).queryByRole("link", { name: "Pour toi" })).toBeNull();
    expect(within(rail).queryByRole("button", { name: /Pour toi/ })).toBeNull();
  });

  it("« Plus » sur téléphone ouvre le panneau en plein écran", async () => {
    toPhone();
    stub();
    renderPage("/");
    const mobile = screen.getAllByRole("navigation", { name: "Navigation principale" })[1]!;
    fireEvent.click(within(mobile).getByRole("button", { name: "Plus" }));
    const sheet = within(mobile).getByRole("dialog", { name: "Plus de destinations" });
    fireEvent.click(within(sheet).getByRole("button", { name: "Pour toi" }));
    const panel = await screen.findByRole("dialog", { name: "Pour toi" });
    expect(panel).toHaveAttribute("data-mode", "plein-ecran");
  });
});
