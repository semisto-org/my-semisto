import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { MemoryRouter, Route, Routes } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { RecordingActions } from "../../api/recordingActions";
import { ItemActions } from "./ItemActions";

const BASE: RecordingActions = {
  recording_id: 55,
  writable: true,
  movable: true,
  copyable: true,
  spotlightable: true,
  spotlighted: false,
  unspotlightable: false,
  shareable: true,
  minutes_only: false,
  public_link: null,
  destinations: [
    { id: 1, name: "Agenda du hub", hq: true },
    { id: 8, name: "Verger d'Erpent", hq: false },
    { id: 9, name: "Potager de Namur", hq: false },
  ],
  notified: ["Camille Exemple", "Noé Exemple"],
  events: [{ id: 1, action: "created", actor: "Julie Exemple", created_at: "2026-11-20T10:00:00Z" }],
};

type Call = { url: string; method: string; body?: string; hub?: string };

function stub(departure: RecordingActions | number, after?: (state: RecordingActions, call: Call) => void) {
  const calls: Call[] = [];
  const state = typeof departure === "number" ? null : structuredClone(departure);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const call = { url, method: init.method ?? "GET", body: init.body as string | undefined, hub: headers["X-Hub-Id"] };
      calls.push(call);
      if (!state) return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: departure as number }));
      if (call.method !== "GET") after?.(state, call);
      return Promise.resolve(new Response(JSON.stringify(call.method === "GET" ? state : { id: 55 }), { status: 200 }));
    }),
  );
  return calls;
}

function renderView(announce = vi.fn()) {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <MemoryRouter initialEntries={["/projects/7/messages/55"]}>
        <Routes>
          <Route path="/projects/7/messages/55" element={<ItemActions recordingId={55} hubId={3} announce={announce} name="ce message" />} />
          <Route path="/projects/:id" element={<p>Accueil du projet cible</p>} />
        </Routes>
      </MemoryRouter>
    </QueryClientProvider>,
  );
  return announce;
}

describe("Gestes communs d'un élément", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("charge les gestes dans le hub du projet et n'offre que ce que le serveur permet", async () => {
    const calls = stub({ ...BASE, movable: false, copyable: false, spotlightable: false, shareable: false });
    renderView();
    expect(await screen.findByRole("button", { name: "Historique des modifications" })).toBeInTheDocument();
    expect(calls[0]).toMatchObject({ url: expect.stringContaining("/recordings/55/gestures"), hub: "3" });
    expect(screen.queryByRole("button", { name: /Déplacer/ })).toBeNull();
    expect(screen.queryByRole("button", { name: /Copier vers/ })).toBeNull();
    expect(screen.queryByRole("button", { name: /Mettre en avant/ })).toBeNull();
    expect(screen.queryByRole("button", { name: "Lien public" })).toBeNull();
  });

  it("ne s'imprime pas : la page d'un élément s'imprime sans ses gestes", async () => {
    stub(BASE);
    renderView();
    await screen.findByRole("button", { name: "Historique des modifications" });
    expect(document.getElementById("gestes-de-l-element")).toHaveClass("print:hidden");
  });

  it("ne rend rien quand la réponse échoue", async () => {
    stub(404);
    renderView();
    await waitFor(() => expect(screen.queryByRole("button")).toBeNull());
  });

  it("met en avant puis retire, et annonce", async () => {
    const calls = stub(BASE, (state, a) => {
      state.spotlighted = a.method === "POST";
    });
    const announce = renderView();
    fireEvent.click(await screen.findByRole("button", { name: "Mettre en avant" }));
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Mis en avant sur la page du projet."));
    expect(calls.find((a) => a.method === "POST")?.url).toMatch(/\/recordings\/55\/spotlight$/);
    fireEvent.click(await screen.findByRole("button", { name: "Ne plus mettre en avant" }));
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Retiré de la page du projet."));
    expect(calls.some((a) => a.method === "DELETE")).toBe(true);
  });

  it("pose puis retire mon signet sur l'élément, et l'annonce, même sans droit d'écriture", async () => {
    const calls = stub({ ...BASE, writable: false, movable: false, copyable: false, spotlightable: false, shareable: false, notified: null }, (state, a) => {
      state.bookmarked = a.method === "POST";
    });
    const announce = renderView();
    const set = await screen.findByRole("button", { name: "Mettre un signet" });
    expect(set).toHaveAttribute("aria-pressed", "false");
    fireEvent.click(set);
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Signet posé."));
    expect(calls.find((a) => a.method === "POST")?.url).toMatch(/\/recordings\/55\/bookmark$/);
    const removed = await screen.findByRole("button", { name: "Retirer le signet" });
    expect(removed).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(removed);
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Signet retiré."));
    expect(calls.some((a) => a.method === "DELETE" && /\/recordings\/55\/bookmark$/.test(a.url))).toBe(true);
  });

  it("déplace vers un projet choisi dans une liste avec recherche, puis ouvre ce projet", async () => {
    const calls = stub(BASE);
    renderView();
    fireEvent.click(await screen.findByRole("button", { name: "Déplacer vers un autre projet" }));
    expect(screen.getByRole("heading", { name: "Déplacer ce message vers un autre projet" })).toHaveFocus();
    // Sans choix, le champ est refusé et prend le focus.
    fireEvent.click(screen.getByRole("button", { name: "Déplacer" }));
    const field = screen.getByRole("combobox", { name: "Projet de destination" });
    expect(await screen.findByText("Choisis le projet de destination.")).toBeInTheDocument();
    expect(field).toHaveAttribute("aria-invalid", "true");
    fireEvent.change(field, { target: { value: "verger" } });
    expect(screen.queryByText("Potager de Namur")).toBeNull();
    fireEvent.click(screen.getByText("Verger d'Erpent"));
    fireEvent.click(screen.getByRole("button", { name: "Déplacer" }));
    expect(await screen.findByText("Accueil du projet cible")).toBeInTheDocument();
    const call = calls.find((a) => a.method === "PATCH")!;
    expect(call.url).toMatch(/\/recordings\/55\/move$/);
    expect(JSON.parse(call.body!)).toEqual({ target_project_id: 8 });
  });

  it("copie vers un autre projet et reste sur la page", async () => {
    const calls = stub(BASE);
    const announce = renderView();
    fireEvent.click(await screen.findByRole("button", { name: "Copier vers un autre projet" }));
    fireEvent.change(screen.getByRole("combobox", { name: "Projet de destination" }), { target: { value: "namur" } });
    fireEvent.click(screen.getByText("Potager de Namur"));
    fireEvent.click(screen.getByRole("button", { name: "Copier" }));
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Copie faite dans le projet Potager de Namur."));
    const copy = calls.find((a) => a.url.endsWith("/copy"))!;
    expect(copy.method).toBe("POST");
    expect(JSON.parse(copy.body!)).toEqual({ target_project_id: 9 });
    expect(screen.queryByText("Accueil du projet cible")).toBeNull();
  });

  it("n'offre pas la copie quand l'élément n'est que déplaçable", async () => {
    stub({ ...BASE, copyable: false });
    renderView();
    expect(await screen.findByRole("button", { name: "Déplacer vers un autre projet" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Copier vers un autre projet" })).toBeNull();
  });

  it("crée le lien public avec ses commentaires, le copie et le désactive après confirmation", async () => {
    const link = { recording_id: 55, active: true, include_comments: true, token: "tok", url: "https://exemple.org/public/tok" };
    const calls = stub(BASE, (state, a) => {
      if (a.method === "POST") state.public_link = link;
      else state.public_link = { ...link, active: JSON.parse(a.body!).active };
    });
    const announce = renderView();
    fireEvent.click(await screen.findByRole("button", { name: "Lien public" }));
    fireEvent.click(screen.getByRole("checkbox", { name: "Inclure les commentaires" }));
    fireEvent.click(screen.getByRole("button", { name: "Obtenir un lien public" }));
    expect(await screen.findByDisplayValue("https://exemple.org/public/tok")).toBeInTheDocument();
    expect(JSON.parse(calls.find((a) => a.method === "POST")!.body!)).toEqual({ include_comments: true });
    fireEvent.click(screen.getByRole("button", { name: "Désactiver le lien" }));
    fireEvent.click(screen.getAllByRole("button", { name: "Désactiver le lien" }).at(-1)!);
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Lien public désactivé."));
    expect(JSON.parse(calls.find((a) => a.method === "PATCH")!.body!)).toEqual({ active: false });
    const reactivate = await screen.findByRole("button", { name: "Réactiver le lien" });
    // Le bouton cliqué a disparu : le focus ne tombe pas sur BODY.
    await waitFor(() => expect(reactivate).toHaveFocus());
    fireEvent.click(reactivate);
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Lien public réactivé."));
    await waitFor(() => expect(screen.getByRole("button", { name: "Désactiver le lien" })).toHaveFocus());
  });

  it("met le focus sur l'adresse du lien après sa création, et offre « Ouvrir » dans un nouvel onglet", async () => {
    const link = { recording_id: 55, active: true, include_comments: false, token: "tok", url: "https://exemple.org/public/tok" };
    stub(BASE, (state) => {
      state.public_link = link;
    });
    renderView();
    fireEvent.click(await screen.findByRole("button", { name: "Lien public" }));
    fireEvent.click(screen.getByRole("button", { name: "Obtenir un lien public" }));
    const field = await screen.findByDisplayValue("https://exemple.org/public/tok");
    await waitFor(() => expect(field).toHaveFocus());
    const open = screen.getByRole("link", { name: /Ouvrir/ });
    expect(open).toHaveAttribute("href", "https://exemple.org/public/tok");
    expect(open).toHaveAttribute("target", "_blank");
    expect(open.getAttribute("rel")).toContain("noopener");
  });

  it("copie l'adresse de l'élément et l'annonce", async () => {
    stub(BASE);
    const write = vi.fn().mockResolvedValue(undefined);
    vi.stubGlobal("navigator", { ...navigator, clipboard: { writeText: write } });
    const announce = renderView();
    fireEvent.click(await screen.findByRole("button", { name: "Copier le lien" }));
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Lien copié."));
    expect(write).toHaveBeenCalledWith(window.location.href);
  });

  it("dit qui a été prévenu, ou que personne ne l'a été", async () => {
    stub(BASE);
    renderView();
    expect(await screen.findByTestId("notified")).toHaveTextContent("Prévenus : Camille Exemple, Noé Exemple");
    cleanup();
    stub({ ...BASE, notified: [] });
    renderView();
    await waitFor(() => expect(screen.getByTestId("notified")).toHaveTextContent("Personne n'a été prévenu"));
  });

  it("laisse retirer la mise en avant d'un élément archivé, sans offrir de la poser", async () => {
    stub({ ...BASE, spotlightable: false, spotlighted: true, unspotlightable: true });
    renderView();
    expect(await screen.findByRole("button", { name: "Ne plus mettre en avant" })).toBeInTheDocument();
    cleanup();
    stub({ ...BASE, spotlightable: false, spotlighted: false, unspotlightable: false });
    renderView();
    await screen.findByRole("button", { name: "Historique des modifications" });
    expect(screen.queryByRole("button", { name: /mettre en avant/i })).toBeNull();
  });

  it("lit l'historique de l'élément, même sans droit d'écriture", async () => {
    stub({ ...BASE, writable: false, movable: false, copyable: false, spotlightable: false, shareable: false });
    renderView();
    fireEvent.click(await screen.findByRole("button", { name: "Historique des modifications" }));
    expect(screen.getByRole("heading", { name: "Historique des modifications" })).toHaveFocus();
    expect(screen.queryByTestId("notified")).toBeNull();
    expect(screen.getByText(/Julie Exemple a créé l'élément/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Fermer l'historique" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Historique des modifications" })).toHaveFocus());
  });
});
