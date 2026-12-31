import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "../app/App";
import type { NotifRow, ForYou } from "../api/myNotifications";
import { ForYouContent } from "./ForYou";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const it_y_to_two_days = new Date(Date.now() - 2 * 86_400_000).toISOString();

const row = (id: number, title: string, extra: Partial<NotifRow> = {}): NotifRow => ({
  ids: [id], kind: "mention", sentence: "t'a mentionné dans",  complement: null, actors: ["Julie"], actors_total: 1, title,
  recording_id: 100 + id, project: "Verger", hub_id: 1, created_at: it_y_to_two_days, count: 1, ...extra,
});

const DATA: ForYou = {
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  is_yours: [
    row(1, "Tailler les pommiers"),
    row(2, "Commander les plants", { kind: "comment", sentence: "ont commenté", actors: ["Julie", "Tom", "Zoé"], actors_total: 5, ids: [2, 3, 4], count: 3, hub_id: 2 }),
  ],
  has_news: [row(5, "Semer", { kind: "todo_completed", sentence: "a terminé la tâche" })],
};

function stub(initial: ForYou | null = DATA, failedReading = false) {
  let state = initial && structuredClone(initial);
  const calls: { url: string; body: unknown; keepalive: boolean }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      if (url.endsWith("/my/notifications/read")) {
        const body = JSON.parse(String(init.body ?? "{}")) as { ids?: number[] };
        calls.push({ url, body, keepalive: !!init.keepalive });
        if (failedReading) return Promise.resolve(new Response("{}", { status: 500 }));
        if (state) {
          const read = (l: NotifRow) => (body.ids ? l.ids.some((i) => body.ids!.includes(i)) : false);
          state = { ...state, is_yours: state.is_yours.filter((l) => !read(l)), has_news: body.ids ? state.has_news.filter((l) => !read(l)) : [] };
        }
        return Promise.resolve(new Response(JSON.stringify({ marked_read: 1 }), { status: 200 }));
      }
      if (!state) return Promise.resolve(new Response("{}", { status: 500 }));
      return Promise.resolve(new Response(JSON.stringify({ my_notifications: state }), { status: 200 }));
    }),
  );
  return calls;
}

function renderContent() {
  const router = createMemoryRouter([{ path: "/", element: <ForYouContent /> }], { initialEntries: ["/"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Pour toi (contenu du panneau)", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("deux blocs : à toi de jouer (avec Fait), du nouveau (sans)", async () => {
    stub();
    renderContent();
    const hasYou = await screen.findByRole("region", { name: "À toi de jouer" });
    const link = within(hasYou).getByRole("link", { name: /Julie t'a mentionné dans «\sTailler les pommiers\s»/ });
    expect(link).toHaveAttribute("href", "/open/recording/101");
    expect(within(hasYou).getByRole("link", { name: /Julie, Tom, Zoé et 2 autres ont commenté «\sCommander les plants\s»/ })).toBeInTheDocument();
    expect(within(hasYou).getByText("3 notifications")).toBeInTheDocument();
    expect(within(hasYou).getByText("Semisto Catalunya")).toBeInTheDocument();
    const fresh = screen.getByRole("region", { name: "Du nouveau" });
    expect(within(fresh).getByRole("link", { name: /a terminé la tâche «\sSemer\s»/ })).toBeInTheDocument();
    expect(within(fresh).queryByRole("button", { name: /^Fait/ })).not.toBeInTheDocument();
  });

  it("a line about an email opens its conversation, on the comment when it speaks of one", async () => {
    stub({ ...DATA, has_news: [], is_yours: [row(1, "La cour", { recording_id: null, mail_conversation_id: 7 }), row(2, "Le verger", { recording_id: null, mail_conversation_id: 8, kind: "mail_message" })] });
    renderContent();
    expect(await screen.findByRole("link", { name: /La cour/ })).toHaveAttribute("href", "/open/mail/7?to=comments");
    expect(screen.getByRole("link", { name: /Le verger/ })).toHaveAttribute("href", "/open/mail/8");
  });

  it("Fait marque toute la ligne et passe le focus au suivant", async () => {
    const calls = stub();
    renderContent();
    fireEvent.click(await screen.findByRole("button", { name: "Fait : Tailler les pommiers" }));
    await waitFor(() => expect(calls.some((a) => JSON.stringify(a.body) === JSON.stringify({ ids: [1] }))).toBe(true));
    await waitFor(() => expect(screen.queryByRole("link", { name: /Tailler les pommiers/ })).not.toBeInTheDocument());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Fait : Commander les plants" })));
    expect(screen.getByRole("status")).toHaveTextContent("Tailler les pommiers : fait.");
  });

  it("si Fait échoue, la ligne reste et le focus aussi", async () => {
    stub(DATA, true);
    renderContent();
    const button = await screen.findByRole("button", { name: "Fait : Tailler les pommiers" });
    button.focus();
    fireEvent.click(button);
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Impossible de marquer cette ligne comme faite."));
    expect(document.activeElement).toBe(screen.getByRole("button", { name: "Fait : Tailler les pommiers" }));
  });

  it("le complément suit le titre", async () => {
    stub({ ...DATA, has_news: [row(9, "Atelier taille", { kind: "cancelled", sentence: "a annulé", complement: "(pluie annoncée)" })] });
    renderContent();
    expect(await screen.findByRole("link", { name: /a annulé «\sAtelier taille\s» \(pluie annoncée\)/ })).toBeInTheDocument();
  });

  it("ouvrir une ligne de nouveau la marque lue, même en quittant la page", async () => {
    const calls = stub();
    renderContent();
    const link = await screen.findByRole("link", { name: /«\sSemer\s»/ });
    link.addEventListener("click", (e) => e.preventDefault());
    fireEvent.click(link);
    await waitFor(() => expect(calls).toContainEqual({ url: "/api/v1/my/notifications/read", body: { ids: [5] }, keepalive: true }));
  });

  it("Tout vu vide du nouveau, sans toucher à ce qui attend", async () => {
    const calls = stub();
    renderContent();
    fireEvent.click(await screen.findByRole("button", { name: "Tout vu" }));
    await waitFor(() => expect(screen.getByText("Rien de neuf cette semaine.")).toBeInTheDocument());
    expect(calls.at(-1)?.body).toEqual({});
    expect(screen.getByText(/Tailler les pommiers/)).toBeInTheDocument();
  });

  it("rien qui attend, rien de neuf", async () => {
    stub({ hubs: [{ id: 1, name: "Semisto Wallonie" }], is_yours: [], has_news: [] });
    renderContent();
    expect(await screen.findByText("Rien ne t'attend.")).toBeInTheDocument();
    expect(screen.getByText("Rien de neuf cette semaine.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Tout vu" })).not.toBeInTheDocument();
  });

  it("dit quand rien ne charge", async () => {
    stub(null);
    renderContent();
    expect(await screen.findByText("Impossible de charger tes notifications.", {}, { timeout: 5000 })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });
});
