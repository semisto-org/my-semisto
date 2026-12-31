import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Pane, Message, TableOfContents } from "../../api/messaging";
import { replaceConsumer, type Reminders } from "../../lib/cable";
import { countUnread, entryLabel } from "./MessagingPanel";
import { forgetWritings } from "./RealTime";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const ORCHARD = { location: "canal" as const, id: 40, name: "Verger d'Erpent", project_id: 4, unread: 3, mute: false };
const JULIE = { location: "direct" as const, id: 9, name: "Julie", group: false, participants: [{ id: 2, name: "Julie Exemple" }], unread: 2, mute: false };

const TABLE_OF_CONTENTS: TableOfContents = {
  hub: { id: 1, name: "Semisto Wallonie" },
  unread: [ORCHARD, JULIE],
  favorites: [{ ...ORCHARD }],
  qg: { title: "Semisto HQ", channels: [{ location: "canal", id: 42, name: "général", project_id: 6, unread: 0, mute: false }] },
  sections: [{ key: "sans_dossier", title: null, color: null, channels: [{ location: "canal", id: 43, name: "Compta", project_id: 7, unread: 5, mute: true }] }],
  directs: [{ ...JULIE }],
  no_channel: false,
  no_direct_message: false,
  guards_to_process: 0,
  unread_threads: null,
};

const msg = (id: number, body: string): Message => ({
  id, body: body, body_html: `<p>${body}</p>`, edit_body: null, author: { id: 2, name: "Julie Exemple" }, mine: false, created_at: `2026-12-01T10:${String(id).padStart(2, "0")}:00Z`,
  replies: 0, thread_of: null, root_thread_id: null, last_responders: [], last_answer_at: null, guard_id: null, files: [], voice_note: null,
  boosts: [], reply_to: null, editable: false, destroyable: false, previews: [], preview_hideable: false,
});

const THREAD: Pane = {
  conversation: { location: "canal", id: 40, name: "Verger d'Erpent", project: { id: 4, name: "Verger d'Erpent" }, archive: false, read_only: false, mute: false },
  messages: [msg(11, "On plante samedi ?")],
  older: false,
  boundary_id: null,
};

function stub(tableOfContents: TableOfContents = TABLE_OF_CONTENTS) {
  const calls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      calls.push(url);
      const ok = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messaging: structuredClone(tableOfContents) });
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.includes("/my/messaging/channels/40")) return ok(structuredClone(THREAD));
      return ok({});
    }),
  );
  return calls;
}

// Le téléphone : `(min-width: 1024px)` faux. Le bureau : jsdom n'a pas de matchMedia.
function toPhone() {
  vi.stubGlobal("matchMedia", (q: string) => ({ matches: q.includes("max-width") || q.includes("coarse"), media: q, addEventListener: () => {}, removeEventListener: () => {} }));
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

// La première entrée : celle de la barre mobile du bas (jsdom ignore `md:hidden`) ; la seconde est le bouton rond flottant.
const entry = async (name: string | RegExp = /^Messagerie/) => (await screen.findAllByRole("link", { name: name }))[0]!;
import { findDialog } from "../../test/waitFor";

describe("Panneau Messagerie de la barre de navigation", () => {
  beforeEach(() => window.localStorage.clear());
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    forgetWritings();
    replaceConsumer({ subscribe: () => ({ close: () => {} }) });
  });

  it("le compte : chaque conversation une fois, sans celles en sourdine", () => {
    expect(countUnread(TABLE_OF_CONTENTS).total).toBe(5);
    expect(countUnread(undefined).total).toBe(0);
    expect(entryLabel(0)).toBe("Messagerie");
    expect(entryLabel(1)).toBe("Messagerie, 1 non lu");
    expect(entryLabel(5)).toBe("Messagerie, 5 non lus");
  });

  it("l'entrée dit le nombre de non-lus ; elle ouvre le panneau sur place, Échap le referme et rend le focus", async () => {
    stub();
    const router = renderPage("/nulle-part");
    const link = await entry("Messagerie, 5 non lus");
    expect(link.getAttribute("href")).toBe("/messaging");
    expect(link).toHaveAttribute("aria-expanded", "false");
    expect(screen.getAllByTestId("entree-non-lus")[0]).toHaveTextContent("5");

    fireEvent.click(link);
    const panel = await findDialog("Messagerie");
    expect(router.state.location.pathname).toBe("/nulle-part");
    expect(link).toHaveAttribute("aria-expanded", "true");
    expect(link).toHaveAttribute("aria-controls", "panneau-messagerie");
    // Au bureau, sur le côté : pas modal, la page reste vivante.
    expect(panel).not.toHaveAttribute("aria-modal");
    expect(document.getElementById("contenu")).not.toHaveAttribute("inert");
    expect(within(panel).getByRole("heading", { level: 2, name: "Messagerie" })).toHaveFocus();
    expect(within(panel).getByRole("link", { name: "Ouvrir en grand" }).getAttribute("href")).toBe("/messaging");
    await within(panel).findByRole("navigation", { name: "Conversations" });

    fireEvent.keyDown(within(panel).getByRole("searchbox"), { key: "Escape" });
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    await waitFor(() => expect(link).toHaveFocus());
    expect(link).toHaveAttribute("aria-expanded", "false");
  });

  it("le bouton rond flottant : hors de la barre latérale ; panneau ouvert, il est inerte et invisible", async () => {
    stub();
    renderPage("/nulle-part");
    const links = await screen.findAllByRole("link", { name: "Messagerie, 5 non lus" });
    const button = links.find((l) => l.closest("[data-shell-background]:not(nav)"))!;
    expect(button).toBeDefined();
    const rail = screen.getAllByRole("navigation", { name: "Navigation principale" })[0]!;
    expect(within(rail).queryByRole("link", { name: /^Messagerie/ })).toBeNull();
    fireEvent.click(button);
    await findDialog("Messagerie");
    const container = button.closest("div")!;
    expect(container).toHaveAttribute("inert");
    expect(container).toHaveClass("invisible");
  });

  it("une conversation s'ouvre dans le panneau, avec son champ ; « Conversations » rend la colonne et le focus à sa ligne", async () => {
    stub();
    renderPage("/nulle-part");
    fireEvent.click(await entry());
    const panel = await findDialog("Messagerie");
    const row = (await within(panel).findAllByRole("link", { name: /Verger d'Erpent/ }))[0]!;
    expect(row.getAttribute("href")).toBe("/messaging/channel/40");
    fireEvent.click(row);

    const title = await within(panel).findByRole("heading", { level: 2, name: /Verger d'Erpent/ });
    await within(panel).findByText("On plante samedi ?");
    await waitFor(() => expect(title).toHaveFocus());
    expect(within(panel).getByRole("textbox", { name: "Message à Verger d'Erpent" })).toBeInTheDocument();
    expect(within(panel).getByRole("link", { name: "Ouvrir en grand" }).getAttribute("href")).toBe("/messaging/channel/40");

    fireEvent.click(within(panel).getByRole("button", { name: /Conversations/ }));
    await waitFor(() => expect(within(panel).getAllByRole("link", { name: /Verger d'Erpent/ })[0]).toHaveFocus());
  });

  it("du nouveau à un seul endroit : le panneau s'y ouvre tout droit", async () => {
    stub({ ...TABLE_OF_CONTENTS, unread: [ORCHARD], directs: [{ ...JULIE, unread: 0 }] });
    renderPage("/nulle-part");
    fireEvent.click(await entry("Messagerie, 3 non lus"));
    const panel = await findDialog("Messagerie");
    expect(await within(panel).findByText("On plante samedi ?")).toBeInTheDocument();
  });

  it("au téléphone : plein écran modal, le reste inerte, le focus piégé, Échap rend le focus", async () => {
    toPhone();
    stub();
    renderPage("/nulle-part");
    const link = await entry();
    fireEvent.click(link);
    const panel = await findDialog("Messagerie");
    expect(panel).toHaveAttribute("aria-modal", "true");
    expect(panel.dataset.mode).toBe("plein-ecran");
    expect(document.getElementById("contenu")).toHaveAttribute("inert");
    await within(panel).findByRole("navigation", { name: "Conversations" });

    const close = within(panel).getByRole("button", { name: "Fermer la Messagerie" });
    const taken = [...panel.querySelectorAll<HTMLElement>("a[href], button, input")];
    const last = taken[taken.length - 1]!;
    // Les éléments du test n'ont pas de boîte dans jsdom : on la leur prête.
    for (const e of taken) e.getClientRects = () => [{}] as unknown as DOMRectList;
    last.focus();
    fireEvent.keyDown(last, { key: "Tab" });
    expect(taken[0]).toHaveFocus();
    fireEvent.keyDown(taken[0]!, { key: "Tab", shiftKey: true });
    expect(last).toHaveFocus();

    fireEvent.click(close);
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    expect(document.getElementById("contenu")).not.toHaveAttribute("inert");
  });

  it("sur /messaging, l'entrée reste un lien : pas de panneau en doublon", async () => {
    stub();
    renderPage("/messaging");
    const link = await entry("Messagerie, 5 non lus");
    expect(link).not.toHaveAttribute("aria-expanded");
    fireEvent.click(link);
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("aller sur /messaging referme le panneau", async () => {
    stub();
    const router = renderPage("/nulle-part");
    fireEvent.click(await entry());
    await findDialog("Messagerie");
    await act(() => router.navigate("/messaging"));
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
  });

  it("quelqu'un écrit : un point sur l'entrée, et la phrase dite une fois", async () => {
    let reminders: Reminders | null = null;
    replaceConsumer({
      subscribe: (_id, r) => {
        reminders = r;
        return { close: () => {} };
      },
    });
    stub();
    renderPage("/nulle-part");
    await entry("Messagerie, 5 non lus");
    await waitFor(() => expect(reminders).not.toBeNull());
    expect(screen.queryByTestId("entree-ecrit")).toBeNull();
    act(() => reminders!.received({ type: "ecrit", location: "direct", id: 9, who: { id: 2, name: "Julie Exemple" } }));
    expect(screen.getAllByTestId("entree-ecrit")).toHaveLength(2);
    expect((await entry("Messagerie, 5 non lus")).getAttribute("data-tip")).toBe("Messagerie, 5 non lus (Julie Exemple écrit…)");
    await waitFor(() => expect(screen.getByTestId("annonce-ecrit-entree")).toHaveTextContent("Julie Exemple écrit un message."));
  });
});
