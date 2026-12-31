import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "../app/App";
import type { PersonRecord } from "../api/personCard";
import { PersonName } from "./PersonName";

const CAMILLE: PersonRecord = {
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
const ME: PersonRecord = { ...CAMILLE, id: 1, name: "Léa Martin", display_name: "Léa", me: true, role: "Admin", groups: [], away: null, pingable: false };

type Call = { url: string; method: string; body?: unknown; hub?: string };

function stub(record: PersonRecord | null, { ping = 200 } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      calls.push({ url, method, body: init.body ? JSON.parse(init.body as string) : undefined, hub: headers["X-Hub-Id"] });
      const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.includes("/people/")) return record ? json({ person_card: record }) : json({ error: { code: "not_found" } }, 404);
      if (method === "POST" && url.endsWith("/my/messaging/pings")) return ping === 200 ? json({ conversation: { location: "direct", id: 42 } }) : json({ error: { code: "forbidden" } }, ping);
      return json({});
    }),
  );
  return calls;
}

function renderView(id = 5, name = "Camille") {
  const router = createMemoryRouter(
    [
      { path: "/", element: <div>Avant <PersonName id={id} name={name} hubId={3} /> après <button type="button">Ailleurs</button></div> },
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
    const router = renderView();
    fireEvent.click(screen.getByRole("button", { name: "Camille" }));
    const record = await screen.findByRole("dialog", { name: "Camille Fichier" });
    fireEvent.click(await within(record).findByRole("link", { name: "Les tâches de Camille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/people/5/tasks"));
    expect(router.state.location.search).toBe("?hub=3");
  });

  it("le nom ouvre la fiche, lue dans le hub où on la rencontre ; le nom prend le focus ; Échap la ferme et rend le focus", async () => {
    const calls = stub(CAMILLE);
    renderView();
    const name = screen.getByRole("button", { name: "Camille" });
    expect(name).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(name);
    expect(name).toHaveAttribute("aria-expanded", "true");
    const record = await screen.findByRole("dialog", { name: "Camille Fichier" });
    expect(name).toHaveAttribute("aria-controls", record.id);
    await waitFor(() => expect(within(record).getByText("Camille Fichier")).toHaveFocus());
    expect(calls.find((a) => a.url.includes("/people/5/card"))?.hub).toBe("3");
    expect(within(record).getByText("Membre")).toBeInTheDocument();
    expect(within(record).getByText("Pépinière · Design")).toBeInTheDocument();
    expect(within(record).getByText("14:05 le jeudi, heure locale")).toBeInTheDocument();
    expect(within(record).getByTestId("person-card-away-tag")).toHaveTextContent("Absent·e");
    expect(within(record).getByTestId("person-card-away")).toHaveTextContent("Absent·eDu 3 déc. au 10 déc.En formation");
    expect(within(record).getByRole("link", { name: "Ce que Camille a fait récemment" })).toHaveAttribute("href", "/people/5/activity?hub=3");
    expect(within(record).getByRole("link", { name: "Les tâches de Camille" })).toHaveAttribute("href", "/people/5/tasks?hub=3");
    expect(within(record).getByRole("link", { name: "Les fichiers partagés par Camille" })).toHaveAttribute("href", "/everything/files?person=5");
    expect(within(record).queryByRole("link", { name: "Modifier mon profil" })).toBeNull();

    fireEvent.keyDown(record, { key: "Escape" });
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(name).toHaveFocus();
    expect(name).toHaveAttribute("aria-expanded", "false");
  });

  it("l'avatar envoyé remplace les initiales ; le focus est posé une fois à l'ouverture, pas repris à l'arrivée de la fiche", async () => {
    stub({ ...CAMILLE, avatar_url: "/rails/active_storage/representations/avatar.png" });
    renderView();
    fireEvent.click(screen.getByRole("button", { name: "Camille" }));
    const record = screen.getByRole("dialog");
    // La fiche n'est pas encore là : on part vers « Fermer » avant qu'elle arrive.
    const close = within(record).getByRole("button", { name: "Fermer" });
    close.focus();
    expect(await within(record).findByTestId("person-card-avatar")).toHaveAttribute("src", "/rails/active_storage/representations/avatar.png");
    expect(close).toHaveFocus();
  });

  it("« Envoyer un message » ouvre la conversation directe dans le hub de la fiche", async () => {
    const calls = stub(CAMILLE);
    const router = renderView();
    fireEvent.click(screen.getByRole("button", { name: "Camille" }));
    fireEvent.click(await screen.findByRole("button", { name: "Envoyer un message" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messaging/direct/42"));
    expect(router.state.location.search).toBe("?hub=3");
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.body).toEqual({ user_ids: [5] });
    expect(post.hub).toBe("3");
  });

  it("un refus du message se dit dans la fiche", async () => {
    stub(CAMILLE, { ping: 403 });
    renderView();
    fireEvent.click(screen.getByRole("button", { name: "Camille" }));
    fireEvent.click(await screen.findByRole("button", { name: "Envoyer un message" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu ne peux pas écrire à cette personne.");
  });

  it("ma fiche : pas de message, mes chemins, modifier mon profil et signaler une absence", async () => {
    stub(ME);
    renderView(1, "Léa");
    fireEvent.click(screen.getByRole("button", { name: "Léa" }));
    const record = await screen.findByRole("dialog", { name: "Léa Martin" });
    await within(record).findByText("Admin");
    expect(within(record).queryByRole("button", { name: "Envoyer un message" })).toBeNull();
    expect(within(record).getByRole("link", { name: "Ce que j'ai fait récemment" })).toHaveAttribute("href", "/my/activity");
    expect(within(record).getByRole("link", { name: "Mes tâches" })).toHaveAttribute("href", "/my/tasks");
    expect(within(record).getByRole("link", { name: "Mes fichiers partagés" })).toHaveAttribute("href", "/everything/files?person=1");
    expect(within(record).getByRole("link", { name: "Modifier mon profil" })).toHaveAttribute("href", "/account");
    expect(within(record).getByRole("link", { name: "Signaler une absence" })).toHaveAttribute("href", "/account/preferences#absence");
  });

  it("hors du hub : la fiche le dit ; « Fermer » et un clic ailleurs la ferment", async () => {
    stub(null);
    renderView();
    const name = screen.getByRole("button", { name: "Camille" });
    fireEvent.click(name);
    expect(await screen.findByRole("alert")).toHaveTextContent("Cette personne n'a pas de fiche dans ce hub.");
    fireEvent.click(screen.getByRole("button", { name: "Fermer" }));
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(name).toHaveFocus();
    fireEvent.click(name);
    expect(await screen.findByRole("dialog")).toBeInTheDocument();
    fireEvent.pointerDown(screen.getByRole("button", { name: "Ailleurs" }));
    expect(screen.queryByRole("dialog")).toBeNull();
  });
});
