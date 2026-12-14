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
    const projets = screen.getAllByRole("link", { name: "Projets" })[0];
    expect(projets?.getAttribute("href")).toBe("/projets");
    expect(screen.getAllByRole("link", { name: "Agenda" })[0]?.getAttribute("href")).toBe("/agenda");
    expect(screen.getAllByRole("link", { name: "Recherche" })[0]?.getAttribute("href")).toBe("/recherche");
  });

  it("the rail avatar ring is white, and bourgeon on the account pages", async () => {
    // Only /me answers: the account page then shows its own error, and the shell stays.
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) =>
      Promise.resolve(String(url).endsWith("/me") ? new Response(JSON.stringify(ME), { status: 200 }) : new Response("{}", { status: 404 })),
    ));
    const router = renderAt("/nulle-part");
    const ring = await screen.findByTestId("rail-avatar-ring");
    expect(ring.className).toContain("border-white");
    expect(ring.className).not.toContain("border-bourgeon");
    await act(() => router.navigate("/account"));
    await waitFor(() => expect(screen.getByTestId("rail-avatar-ring").className).toContain("border-bourgeon"));
    expect(screen.getByTestId("rail-avatar-ring").className).not.toContain("border-white");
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
    const barreMobile = () => screen.getAllByRole("navigation", { name: "Navigation principale" })[1]!;
    const avec = (grants: string[]) => ({ me: { ...ME.me, grants } });

    it("quatre entrées et « Plus », sans défilement ; la feuille porte le reste, les signets, mon activité et « Mon compte »", async () => {
      vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify(avec(["academio", "contacto"])), { status: 200 }))));
      renderAt("/nulle-part");
      const barre = barreMobile();
      expect(barre.className).not.toContain("overflow-x-auto");
      await waitFor(() => expect(screen.getAllByRole("link", { name: "Academy" })).toHaveLength(1));
      expect(within(barre).getAllByRole("link").map((l) => l.getAttribute("href"))).toEqual(["/", "/agenda", "/taches", "/messagerie"]);
      const plus = within(barre).getByRole("button", { name: "Plus" });
      expect(plus).toHaveAttribute("aria-expanded", "false");
      expect(within(barre).queryByRole("link", { name: "Outils d'équipe" })).toBeNull();

      fireEvent.click(plus);
      expect(plus).toHaveAttribute("aria-expanded", "true");
      const feuille = within(barre).getByRole("dialog", { name: "Plus de destinations" });
      expect(plus).toHaveAttribute("aria-controls", feuille.id);
      expect(within(feuille).getAllByRole("link").map((l) => l.textContent)).toEqual([
        "Recherche",
        "Mes notes",
        "Projets",
        "Bibliothèque",
        "Playbook",
        "Outils d'équipe",
        "Academy",
        "Contacts",
        "Changer de hub",
        "Pour toi",
        "Tout",
        "Signets",
        "Mes brouillons",
        "Mon activité",
        "Activité du hub",
        "Mes boosts",
        "Mon compte",
        // « Mes hubs » (#376): the initial badge, then the name.
        "CSemisto Catalunya",
        "WSemisto Wallonie",
      ]);
      expect(within(feuille).getByRole("link", { name: "Semisto Wallonie" })).toHaveAttribute("href", "/hubs/1");
      expect(within(feuille).getByRole("link", { name: "Signets" })).toHaveAttribute("href", "/bookmarks");
      expect(within(feuille).getByRole("link", { name: "Mon activité" })).toHaveAttribute("href", "/my/activity");
      expect(within(feuille).getByRole("link", { name: "Mon compte" })).toHaveAttribute("href", "/account");
      await waitFor(() => expect(within(feuille).getByRole("link", { name: "Recherche" })).toHaveFocus());

      fireEvent.keyDown(document, { key: "Escape" });
      expect(within(barre).queryByRole("dialog")).toBeNull();
      expect(plus).toHaveAttribute("aria-expanded", "false");
      expect(plus).toHaveFocus();
    });

    it("« Fermer » rend le focus à « Plus » ; suivre une entrée referme la feuille et marque la page en cours", async () => {
      vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }))));
      const router = renderAt("/nulle-part");
      const barre = barreMobile();
      const plus = within(barre).getByRole("button", { name: "Plus" });
      fireEvent.click(plus);
      fireEvent.click(within(barre).getByRole("button", { name: "Fermer" }));
      expect(plus).toHaveFocus();
      expect(within(barre).queryByRole("dialog")).toBeNull();

      // Sans lentille, ni Academy, ni Administratif, ni Contacts.
      fireEvent.click(plus);
      const feuille = within(barre).getByRole("dialog", { name: "Plus de destinations" });
      for (const nom of ["Academy", "Administratif", "Contacts"]) expect(within(feuille).queryByRole("link", { name: nom })).toBeNull();
      const outils = within(feuille).getByRole("link", { name: "Outils d'équipe" });
      outils.focus();
      fireEvent.click(outils);
      await waitFor(() => expect(router.state.location.pathname).toBe("/outils"));
      await waitFor(() => expect(within(barre).queryByRole("dialog")).toBeNull());
      // Le lien suivi a disparu avec la feuille : le focus va à la page, jamais à BODY.
      await waitFor(() => expect(document.getElementById("contenu")!.contains(document.activeElement)).toBe(true));
      expect(plus.className).toContain("text-encre");
      expect(plus).toHaveAccessibleName("Plus (page en cours : Outils d'équipe)");

      fireEvent.click(plus);
      expect(within(within(barre).getByRole("dialog")).getByRole("link", { name: "Outils d'équipe" })).toHaveAttribute("aria-current", "page");
    });

    it("« Mon compte », les signets et mon activité s'ouvrent dans l'app, sans recharger ; une section du compte marque « Plus »", async () => {
      vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }))));
      const router = renderAt("/nulle-part");
      const barre = barreMobile();
      const plus = within(barre).getByRole("button", { name: "Plus" });
      for (const [nom, chemin] of [
        ["Tout", "/everything"],
        ["Signets", "/bookmarks"],
        ["Mon activité", "/my/activity"],
        ["Mes boosts", "/boosts"],
        ["Mon compte", "/account"],
      ] as const) {
        fireEvent.click(plus);
        fireEvent.click(within(within(barre).getByRole("dialog")).getByRole("link", { name: nom }));
        await waitFor(() => expect(router.state.location.pathname).toBe(chemin));
        await waitFor(() => expect(plus).toHaveAccessibleName(`Plus (page en cours : ${nom})`));
      }
      await act(() => router.navigate("/account/password"));
      expect(plus).toHaveAccessibleName("Plus (page en cours : Mon compte)");
    });

    it("sortir de la feuille au clavier, ou toucher à côté, la referme", async () => {
      vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }))));
      renderAt("/nulle-part");
      const barre = barreMobile();
      const plus = within(barre).getByRole("button", { name: "Plus" });
      fireEvent.click(plus);
      const feuille = within(barre).getByRole("dialog");
      fireEvent.blur(within(feuille).getByRole("button", { name: "Fermer" }), { relatedTarget: document.getElementById("contenu") });
      expect(within(barre).queryByRole("dialog")).toBeNull();

      fireEvent.click(plus);
      fireEvent.pointerDown(document.getElementById("contenu")!);
      expect(within(barre).queryByRole("dialog")).toBeNull();

      // Tab après « Fermer » sans destination (hors de la page) : refermée aussi.
      fireEvent.click(plus);
      fireEvent.blur(within(within(barre).getByRole("dialog")).getByRole("button", { name: "Fermer" }), { relatedTarget: null });
      expect(within(barre).queryByRole("dialog")).toBeNull();

      // Maj+Tab depuis « Plus » : le focus arrive sur l'entrée d'avant, la feuille se referme.
      fireEvent.click(plus);
      within(barre).getByRole("link", { name: /Messagerie/ }).focus();
      await waitFor(() => expect(within(barre).queryByRole("dialog")).toBeNull());
    });
  });
});
