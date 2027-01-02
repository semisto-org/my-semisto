import { QueryClientProvider } from "@tanstack/react-query";
import { act, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "./App";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 2, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
    active_member: true,
  },
};

function renderAt(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => vi.unstubAllGlobals());

describe("App", () => {
  it("garde l'accès aux écrans v1 depuis la navigation", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(new Response(JSON.stringify(ME), { status: 200 })));
    renderAt("/");
    const tasks = (await screen.findAllByRole("link", { name: "Tâches" }))[0];
    expect(tasks?.getAttribute("href")).toBe("/tasks");
    // « Projets » left the menu: its work lives in « Tâches ».
    expect(screen.queryByRole("link", { name: "Projets" })).toBeNull();
    expect(screen.getAllByRole("link", { name: "Agenda" })[0]?.getAttribute("href")).toBe("/agenda");
    expect(screen.queryByRole("link", { name: "Recherche" })).toBeNull();
    const search = screen.getByRole("button", { name: "Recherche" });
    expect(search).toHaveAttribute("aria-haspopup", "dialog");
    expect(search).toHaveAttribute("aria-keyshortcuts", "Meta+J Control+J");
  });

  it("⌘J et Ctrl+J ouvrent la recherche sur place, Échap la ferme", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(new Response(JSON.stringify(ME), { status: 200 })));
    const router = renderAt("/nulle-part");
    expect(fireEvent.keyDown(document, { key: "j", metaKey: true })).toBe(false);
    const dialog = screen.getByRole("dialog", { name: "Recherche" });
    expect(dialog).toBeInTheDocument();
    expect(router.state.location.pathname).toBe("/nulle-part");
    await waitFor(() => expect(within(dialog).getByRole("combobox", { name: "Chercher dans tous tes hubs" })).toHaveFocus());

    fireEvent.keyDown(document, { key: "j", ctrlKey: true });
    expect(screen.queryByRole("dialog", { name: "Recherche" })).toBeNull();
    expect(router.state.location.pathname).toBe("/nulle-part");

    fireEvent.keyDown(document, { key: "j", ctrlKey: true, shiftKey: true });
    fireEvent.keyDown(document, { key: "j" });
    expect(screen.queryByRole("dialog", { name: "Recherche" })).toBeNull();

    const magnifier = screen.getByRole("button", { name: "Recherche" });
    magnifier.focus();
    fireEvent.click(magnifier);
    expect(screen.getByRole("dialog", { name: "Recherche" })).toBeInTheDocument();
    expect(router.state.location.pathname).toBe("/nulle-part");
    fireEvent.keyDown(document, { key: "Escape" });
    expect(screen.queryByRole("dialog", { name: "Recherche" })).toBeNull();
    await waitFor(() => expect(magnifier).toHaveFocus());
  });

  it("le rail desktop n'a plus Mes tâches, Mes notes ni Pour toi : My Bar suffit", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(new Response(JSON.stringify(ME), { status: 200 })));
    renderAt("/");
    const rail = screen.getAllByRole("navigation", { name: "Navigation principale" })[0]!;
    expect(rail).toHaveAttribute("data-rail", "");
    expect(within(rail).queryByRole("link", { name: "Mes tâches" })).toBeNull();
    expect(within(rail).queryByRole("link", { name: "Mes notes" })).toBeNull();
    expect(within(rail).queryByRole("link", { name: "Pour toi" })).toBeNull();
    // Un trait sépare les entrées des membres actifs de ce qui les suit.
    expect((await within(rail).findByRole("link", { name: "Outils d'équipe" })).nextElementSibling?.tagName).toBe("SPAN");
    const mobile = screen.getAllByRole("navigation", { name: "Navigation principale" })[1]!;
    expect(within(mobile).getByRole("link", { name: "Mes tâches" })).toHaveAttribute("href", "/my/tasks");
  });

  it("Adminland : dernier élément de la rail et de « Plus », réservé aux admins du hub", async () => {
    const meAdmin = {
      me: {
        ...ME.me,
        hubs: [
          { id: 1, name: "Semisto Wallonie", role: "admin", default: true },
          { id: 2, name: "Semisto Catalunya", role: "member", default: false },
        ],
      },
    };
    vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify(meAdmin), { status: 200 }))));
    const router = renderAt("/");
    const rail = screen.getAllByRole("navigation", { name: "Navigation principale" })[0]!;
    await waitFor(() => expect(within(rail).getByRole("link", { name: "Adminland" })).toBeInTheDocument());
    const railLinks = within(rail).getAllByRole("link");
    expect(railLinks.at(-1)).toHaveAccessibleName("Adminland");
    expect(railLinks.at(-1)).toHaveAttribute("href", "/hub/settings/adminland");

    await act(() => router.navigate("/hub/settings/adminland"));
    expect(within(rail).getByRole("link", { name: "Adminland" })).toHaveAttribute("aria-current", "page");

    const mobile = screen.getAllByRole("navigation", { name: "Navigation principale" })[1]!;
    fireEvent.click(within(mobile).getByRole("button", { name: /Plus/ }));
    const sheet = within(mobile).getByRole("dialog", { name: "Plus de destinations" });
    const moreLinks = within(sheet).getAllByRole("link");
    expect(moreLinks.at(-1)).toHaveAccessibleName("Adminland");
    expect(moreLinks.at(-1)).toHaveAttribute("href", "/hub/settings/adminland");
    expect(moreLinks.at(-1)).toHaveAttribute("aria-current", "page");
  });

  it("Adminland n'apparaît pas dans la rail ni dans « Plus » pour un membre", async () => {
    vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }))));
    renderAt("/");
    await waitFor(() => expect(screen.getAllByRole("link", { name: "Tâches" }).length).toBeGreaterThan(0));
    for (const nav of screen.getAllByRole("navigation", { name: "Navigation principale" })) {
      expect(within(nav).queryByRole("link", { name: "Adminland" })).toBeNull();
    }
    const mobile = screen.getAllByRole("navigation", { name: "Navigation principale" })[1]!;
    fireEvent.click(within(mobile).getByRole("button", { name: "Plus" }));
    expect(within(within(mobile).getByRole("dialog")).queryByRole("link", { name: "Adminland" })).toBeNull();
  });

  it("dit quand une page n'existe pas", () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(new Response(JSON.stringify(ME), { status: 200 })));
    renderAt("/nulle-part");
    expect(screen.getByRole("heading", { name: "Page introuvable" })).toBeInTheDocument();
  });

  it("le message laissé par un geste se dit à l'arrivée, puis s'efface en quittant la page, même en y revenant", async () => {
    vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }))));
    const router = renderAt("/nulle-part");
    const message = "« Session test » est à la corbeille du hub. Un admin peut l'en ressortir depuis l'Adminland.";
    await act(() => router.navigate("/ailleurs", { state: { message } }));
    const region = screen.getByTestId("message-navigation");
    await waitFor(() => expect(region).toHaveTextContent(message));
    expect(region).toHaveAttribute("aria-live", "polite");
    await waitFor(() => expect(router.state.location.state).toBeNull());
    await act(() => router.navigate("/autre-part"));
    expect(screen.getByTestId("message-navigation")).toHaveTextContent("");
    await act(() => router.navigate(-1));
    expect(router.state.location.pathname).toBe("/ailleurs");
    expect(screen.getByTestId("message-navigation")).toHaveTextContent("");
  });

  describe("la barre mobile et « Plus »", () => {
    const mobileBar = () => screen.getAllByRole("navigation", { name: "Navigation principale" })[1]!;
    const withIt = (grants: string[]) => ({ me: { ...ME.me, grants } });

    it("quatre entrées et « Plus », sans défilement ; la feuille porte le reste, les signets, mon activité et « Mon compte »", async () => {
      vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify(withIt(["academio", "contacto"])), { status: 200 }))));
      renderAt("/nulle-part");
      const bar = mobileBar();
      expect(bar.className).not.toContain("overflow-x-auto");
      await waitFor(() => expect(screen.getAllByRole("link", { name: "Academy" })).toHaveLength(1));
      expect(within(bar).getAllByRole("link").map((l) => l.getAttribute("href"))).toEqual(["/", "/agenda", "/my/tasks", "/messaging"]);
      const more = within(bar).getByRole("button", { name: "Plus" });
      expect(more).toHaveAttribute("aria-expanded", "false");
      expect(within(bar).queryByRole("link", { name: "Outils d'équipe" })).toBeNull();

      fireEvent.click(more);
      expect(more).toHaveAttribute("aria-expanded", "true");
      const sheet = within(bar).getByRole("dialog", { name: "Plus de destinations" });
      expect(more).toHaveAttribute("aria-controls", sheet.id);
      expect(within(sheet).getByRole("button", { name: "Recherche" })).toHaveAttribute("aria-haspopup", "dialog");
      expect(within(sheet).getByRole("button", { name: "Pour toi" })).toHaveAttribute("aria-haspopup", "dialog");
      expect(within(sheet).getAllByRole("link").map((l) => l.textContent)).toEqual([
        "Bibliothèque",
        "Tâches",
        "Discussions",
        "Playbook",
        "Outils d'équipe",
        "Academy",
        "Contacts",
        "Changer de hub",
        "Tout",
        "Signets",
        "Mes brouillons",
        "Mon activité",
        "Activité du hub",
        "Mon compte",
      ]);
      expect(within(sheet).getByRole("link", { name: "Signets" })).toHaveAttribute("href", "/bookmarks");
      expect(within(sheet).getByRole("link", { name: "Mon activité" })).toHaveAttribute("href", "/my/activity");
      expect(within(sheet).getByRole("link", { name: "Mon compte" })).toHaveAttribute("href", "/account");
      await waitFor(() => expect(within(sheet).getByRole("button", { name: "Recherche" })).toHaveFocus());

      fireEvent.keyDown(document, { key: "Escape" });
      expect(within(bar).queryByRole("dialog")).toBeNull();
      expect(more).toHaveAttribute("aria-expanded", "false");
      expect(more).toHaveFocus();

      fireEvent.click(more);
      fireEvent.click(within(within(bar).getByRole("dialog")).getByRole("button", { name: "Recherche" }));
      expect(screen.getByRole("dialog", { name: "Recherche" })).toBeInTheDocument();
      expect(within(bar).queryByRole("dialog", { name: "Plus de destinations" })).toBeNull();
      fireEvent.keyDown(document, { key: "Escape" });
      expect(screen.queryByRole("dialog", { name: "Recherche" })).toBeNull();
    });

    it("« Fermer » rend le focus à « Plus » ; suivre une entrée referme la feuille et marque la page en cours", async () => {
      vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }))));
      const router = renderAt("/nulle-part");
      const bar = mobileBar();
      await within(bar).findByRole("link", { name: "Agenda" });
      const more = within(bar).getByRole("button", { name: "Plus" });
      fireEvent.click(more);
      fireEvent.click(within(bar).getByRole("button", { name: "Fermer" }));
      expect(more).toHaveFocus();
      expect(within(bar).queryByRole("dialog")).toBeNull();

      // Sans lentille, ni Academy, ni Administratif, ni Contacts.
      fireEvent.click(more);
      const sheet = within(bar).getByRole("dialog", { name: "Plus de destinations" });
      for (const name of ["Academy", "Administratif", "Contacts"]) expect(within(sheet).queryByRole("link", { name: name })).toBeNull();
      const tools = within(sheet).getByRole("link", { name: "Outils d'équipe" });
      tools.focus();
      fireEvent.click(tools);
      await waitFor(() => expect(router.state.location.pathname).toBe("/tools"));
      await waitFor(() => expect(within(bar).queryByRole("dialog")).toBeNull());
      // Le lien suivi a disparu avec la feuille : le focus va à la page, jamais à BODY.
      await waitFor(() => expect(document.getElementById("contenu")!.contains(document.activeElement)).toBe(true));
      expect(more.className).toContain("text-encre");
      expect(more).toHaveAccessibleName("Plus (page en cours : Outils d'équipe)");

      fireEvent.click(more);
      expect(within(within(bar).getByRole("dialog")).getByRole("link", { name: "Outils d'équipe" })).toHaveAttribute("aria-current", "page");
    });

    it("« Mon compte », les signets et mon activité s'ouvrent dans l'app, sans recharger ; une section du compte marque « Plus »", async () => {
      vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }))));
      const router = renderAt("/nulle-part");
      const bar = mobileBar();
      const more = within(bar).getByRole("button", { name: "Plus" });
      for (const [name, path] of [
        ["Tout", "/everything"],
        ["Signets", "/bookmarks"],
        ["Mon activité", "/my/activity"],
        ["Mon compte", "/account"],
      ] as const) {
        fireEvent.click(more);
        fireEvent.click(within(within(bar).getByRole("dialog")).getByRole("link", { name: name }));
        await waitFor(() => expect(router.state.location.pathname).toBe(path));
        await waitFor(() => expect(more).toHaveAccessibleName(`Plus (page en cours : ${name})`));
      }
      await act(() => router.navigate("/account/password"));
      expect(more).toHaveAccessibleName("Plus (page en cours : Mon compte)");
    });

    it("sortir de la feuille au clavier, ou toucher à côté, la referme", async () => {
      vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }))));
      renderAt("/nulle-part");
      const bar = mobileBar();
      const more = within(bar).getByRole("button", { name: "Plus" });
      fireEvent.click(more);
      const sheet = within(bar).getByRole("dialog");
      fireEvent.blur(within(sheet).getByRole("button", { name: "Fermer" }), { relatedTarget: document.getElementById("contenu") });
      expect(within(bar).queryByRole("dialog")).toBeNull();

      fireEvent.click(more);
      fireEvent.pointerDown(document.getElementById("contenu")!);
      expect(within(bar).queryByRole("dialog")).toBeNull();

      // Tab après « Fermer » sans destination (hors de la page) : refermée aussi.
      fireEvent.click(more);
      fireEvent.blur(within(within(bar).getByRole("dialog")).getByRole("button", { name: "Fermer" }), { relatedTarget: null });
      expect(within(bar).queryByRole("dialog")).toBeNull();

      // Maj+Tab depuis « Plus » : le focus arrive sur l'entrée d'avant, la feuille se referme.
      fireEvent.click(more);
      within(bar).getByRole("link", { name: /Messagerie/ }).focus();
      await waitFor(() => expect(within(bar).queryByRole("dialog")).toBeNull());
    });
  });
});
