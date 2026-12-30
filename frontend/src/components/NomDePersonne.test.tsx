import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "../app/App";
import type { FichePersonne } from "../api/personCard";
import { NomDePersonne } from "./NomDePersonne";

const CAMILLE: FichePersonne = {
  id: 5,
  name: "Camille Fichier",
  display_name: "Camille",
  avatar_url: null,
  me: false,
  role: "Membre",
  groups: ["Pépinière", "Design"],
  local_time: "14:05 le jeudi, heure locale",
  away: { current: true, title: "Absent·e", dates: "Du 3 déc. au 10 déc.", message: "En formation" },
  pingable: true,
};
const MOI: FichePersonne = { ...CAMILLE, id: 1, name: "Léa Martin", display_name: "Léa", me: true, role: "Admin", groups: [], away: null, pingable: false };

type Appel = { url: string; method: string; body?: unknown; hub?: string };

function stub(fiche: FichePersonne | null, { ping = 200 } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      appels.push({ url, method, body: init.body ? JSON.parse(init.body as string) : undefined, hub: headers["X-Hub-Id"] });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.includes("/people/")) return fiche ? json({ person_card: fiche }) : json({ error: { code: "not_found" } }, 404);
      if (method === "POST" && url.endsWith("/my/messaging/pings")) return ping === 200 ? json({ conversation: { lieu: "direct", id: 42 } }) : json({ error: { code: "forbidden" } }, ping);
      return json({});
    }),
  );
  return appels;
}

function rendre(id = 5, name = "Camille") {
  const router = createMemoryRouter(
    [
      { path: "/", element: <div>Avant <NomDePersonne id={id} name={name} hubId={3} /> après <button type="button">Ailleurs</button></div> },
      { path: "*", element: <h1>Ailleurs</h1> },
    ],
    { initialEntries: ["/"] },
  );
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("La fiche d'une personne", () => {
  it("« activité » et « tâches » d'autrui mènent aux écrans React, dans le hub où on l'a croisée", async () => {
    stub(CAMILLE);
    const router = rendre();
    fireEvent.click(screen.getByRole("button", { name: "Camille" }));
    const fiche = await screen.findByRole("dialog", { name: "Camille Fichier" });
    fireEvent.click(await within(fiche).findByRole("link", { name: "Les tâches de Camille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/people/5/tasks"));
    expect(router.state.location.search).toBe("?hub=3");
  });

  it("le nom ouvre la fiche, lue dans le hub où on la rencontre ; le nom prend le focus ; Échap la ferme et rend le focus", async () => {
    const appels = stub(CAMILLE);
    rendre();
    const nom = screen.getByRole("button", { name: "Camille" });
    expect(nom).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(nom);
    expect(nom).toHaveAttribute("aria-expanded", "true");
    const fiche = await screen.findByRole("dialog", { name: "Camille Fichier" });
    expect(nom).toHaveAttribute("aria-controls", fiche.id);
    await waitFor(() => expect(within(fiche).getByText("Camille Fichier")).toHaveFocus());
    expect(appels.find((a) => a.url.includes("/people/5/card"))?.hub).toBe("3");
    expect(within(fiche).getByText("Membre")).toBeInTheDocument();
    expect(within(fiche).getByText("Pépinière · Design")).toBeInTheDocument();
    expect(within(fiche).getByText("14:05 le jeudi, heure locale")).toBeInTheDocument();
    expect(within(fiche).getByTestId("person-card-away-tag")).toHaveTextContent("Absent·e");
    expect(within(fiche).getByTestId("person-card-away")).toHaveTextContent("Absent·eDu 3 déc. au 10 déc.En formation");
    expect(within(fiche).getByRole("link", { name: "Ce que Camille a fait récemment" })).toHaveAttribute("href", "/people/5/activity?hub=3");
    expect(within(fiche).getByRole("link", { name: "Les tâches de Camille" })).toHaveAttribute("href", "/people/5/tasks?hub=3");
    expect(within(fiche).getByRole("link", { name: "Les fichiers partagés par Camille" })).toHaveAttribute("href", "/everything/files?person=5");
    expect(within(fiche).queryByRole("link", { name: "Modifier mon profil" })).toBeNull();

    fireEvent.keyDown(fiche, { key: "Escape" });
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(nom).toHaveFocus();
    expect(nom).toHaveAttribute("aria-expanded", "false");
  });

  it("l'avatar envoyé remplace les initiales ; le focus est posé une fois à l'ouverture, pas repris à l'arrivée de la fiche", async () => {
    stub({ ...CAMILLE, avatar_url: "/rails/active_storage/representations/avatar.png" });
    rendre();
    fireEvent.click(screen.getByRole("button", { name: "Camille" }));
    const fiche = screen.getByRole("dialog");
    // La fiche n'est pas encore là : on part vers « Fermer » avant qu'elle arrive.
    const fermer = within(fiche).getByRole("button", { name: "Fermer" });
    fermer.focus();
    expect(await within(fiche).findByTestId("person-card-avatar")).toHaveAttribute("src", "/rails/active_storage/representations/avatar.png");
    expect(fermer).toHaveFocus();
  });

  it("« Envoyer un message » ouvre la conversation directe dans le hub de la fiche", async () => {
    const appels = stub(CAMILLE);
    const router = rendre();
    fireEvent.click(screen.getByRole("button", { name: "Camille" }));
    fireEvent.click(await screen.findByRole("button", { name: "Envoyer un message" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messaging/direct/42"));
    expect(router.state.location.search).toBe("?hub=3");
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.body).toEqual({ user_ids: [5] });
    expect(post.hub).toBe("3");
  });

  it("un refus du message se dit dans la fiche", async () => {
    stub(CAMILLE, { ping: 403 });
    rendre();
    fireEvent.click(screen.getByRole("button", { name: "Camille" }));
    fireEvent.click(await screen.findByRole("button", { name: "Envoyer un message" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu ne peux pas écrire à cette personne.");
  });

  it("ma fiche : pas de message, mes chemins, modifier mon profil et signaler une absence", async () => {
    stub(MOI);
    rendre(1, "Léa");
    fireEvent.click(screen.getByRole("button", { name: "Léa" }));
    const fiche = await screen.findByRole("dialog", { name: "Léa Martin" });
    await within(fiche).findByText("Admin");
    expect(within(fiche).queryByRole("button", { name: "Envoyer un message" })).toBeNull();
    expect(within(fiche).getByRole("link", { name: "Ce que j'ai fait récemment" })).toHaveAttribute("href", "/my/activity");
    expect(within(fiche).getByRole("link", { name: "Mes tâches" })).toHaveAttribute("href", "/my/tasks");
    expect(within(fiche).getByRole("link", { name: "Mes fichiers partagés" })).toHaveAttribute("href", "/everything/files?person=1");
    expect(within(fiche).getByRole("link", { name: "Modifier mon profil" })).toHaveAttribute("href", "/account");
    expect(within(fiche).getByRole("link", { name: "Signaler une absence" })).toHaveAttribute("href", "/account/preferences#absence");
  });

  it("hors du hub : la fiche le dit ; « Fermer » et un clic ailleurs la ferment", async () => {
    stub(null);
    rendre();
    const nom = screen.getByRole("button", { name: "Camille" });
    fireEvent.click(nom);
    expect(await screen.findByRole("alert")).toHaveTextContent("Cette personne n'a pas de fiche dans ce hub.");
    fireEvent.click(screen.getByRole("button", { name: "Fermer" }));
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(nom).toHaveFocus();
    fireEvent.click(nom);
    expect(await screen.findByRole("dialog")).toBeInTheDocument();
    fireEvent.pointerDown(screen.getByRole("button", { name: "Ailleurs" }));
    expect(screen.queryByRole("dialog")).toBeNull();
  });
});
