import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { MemoryRouter, Route, Routes } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { GestesDuRecording } from "../../api/gestesDuRecording";
import { GestesDeLElement } from "./GestesDeLElement";

const BASE: GestesDuRecording = {
  recording_id: 55,
  writable: true,
  movable: true,
  copyable: true,
  spotlightable: true,
  spotlighted: false,
  shareable: true,
  minutes_only: false,
  public_link: null,
  destinations: [
    { id: 1, name: "Agenda du hub", hq: true },
    { id: 8, name: "Verger d'Erpent", hq: false },
    { id: 9, name: "Potager de Namur", hq: false },
  ],
  events: [{ id: 1, action: "created", actor: "Julie Exemple", created_at: "2026-11-20T10:00:00Z" }],
};

type Appel = { url: string; method: string; body?: string; hub?: string };

function stub(depart: GestesDuRecording | number, apres?: (etat: GestesDuRecording, appel: Appel) => void) {
  const appels: Appel[] = [];
  const etat = typeof depart === "number" ? null : structuredClone(depart);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const appel = { url, method: init.method ?? "GET", body: init.body as string | undefined, hub: headers["X-Hub-Id"] };
      appels.push(appel);
      if (!etat) return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: depart as number }));
      if (appel.method !== "GET") apres?.(etat, appel);
      return Promise.resolve(new Response(JSON.stringify(appel.method === "GET" ? etat : { id: 55 }), { status: 200 }));
    }),
  );
  return appels;
}

function rendre(annoncer = vi.fn()) {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <MemoryRouter initialEntries={["/projets/7/messages/55"]}>
        <Routes>
          <Route path="/projets/7/messages/55" element={<GestesDeLElement recordingId={55} hubId={3} annoncer={annoncer} nom="ce message" />} />
          <Route path="/projets/:id" element={<p>Accueil du projet cible</p>} />
        </Routes>
      </MemoryRouter>
    </QueryClientProvider>,
  );
  return annoncer;
}

describe("Gestes communs d'un élément", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("charge les gestes dans le hub du projet et n'offre que ce que le serveur permet", async () => {
    const appels = stub({ ...BASE, movable: false, copyable: false, spotlightable: false, shareable: false });
    rendre();
    expect(await screen.findByRole("button", { name: "Historique" })).toBeInTheDocument();
    expect(appels[0]).toMatchObject({ url: expect.stringContaining("/recordings/55/gestures"), hub: "3" });
    expect(screen.queryByRole("button", { name: /Déplacer/ })).toBeNull();
    expect(screen.queryByRole("button", { name: /Copier/ })).toBeNull();
    expect(screen.queryByRole("button", { name: /Mettre en avant/ })).toBeNull();
    expect(screen.queryByRole("button", { name: "Lien public" })).toBeNull();
  });

  it("ne rend rien quand la réponse échoue", async () => {
    stub(404);
    rendre();
    await waitFor(() => expect(screen.queryByRole("button")).toBeNull());
  });

  it("met en avant puis retire, et annonce", async () => {
    const appels = stub(BASE, (etat, a) => {
      etat.spotlighted = a.method === "POST";
    });
    const annoncer = rendre();
    fireEvent.click(await screen.findByRole("button", { name: "Mettre en avant" }));
    await waitFor(() => expect(annoncer).toHaveBeenCalledWith("Mis en avant sur la page du projet."));
    expect(appels.find((a) => a.method === "POST")?.url).toMatch(/\/recordings\/55\/spotlight$/);
    fireEvent.click(await screen.findByRole("button", { name: "Ne plus mettre en avant" }));
    await waitFor(() => expect(annoncer).toHaveBeenCalledWith("Retiré de la page du projet."));
    expect(appels.some((a) => a.method === "DELETE")).toBe(true);
  });

  it("déplace vers un projet choisi dans une liste avec recherche, puis ouvre ce projet", async () => {
    const appels = stub(BASE);
    rendre();
    fireEvent.click(await screen.findByRole("button", { name: "Déplacer vers un autre projet" }));
    expect(screen.getByRole("heading", { name: "Déplacer ce message vers un autre projet" })).toHaveFocus();
    // Sans choix, le champ est refusé et prend le focus.
    fireEvent.click(screen.getByRole("button", { name: "Déplacer" }));
    const champ = screen.getByRole("combobox", { name: "Projet de destination" });
    expect(await screen.findByText("Choisis le projet de destination.")).toBeInTheDocument();
    expect(champ).toHaveAttribute("aria-invalid", "true");
    fireEvent.change(champ, { target: { value: "verger" } });
    expect(screen.queryByText("Potager de Namur")).toBeNull();
    fireEvent.click(screen.getByText("Verger d'Erpent"));
    fireEvent.click(screen.getByRole("button", { name: "Déplacer" }));
    expect(await screen.findByText("Accueil du projet cible")).toBeInTheDocument();
    const appel = appels.find((a) => a.method === "PATCH")!;
    expect(appel.url).toMatch(/\/recordings\/55\/move$/);
    expect(JSON.parse(appel.body!)).toEqual({ target_project_id: 8 });
  });

  it("copie vers un autre projet et reste sur la page", async () => {
    const appels = stub(BASE);
    const annoncer = rendre();
    fireEvent.click(await screen.findByRole("button", { name: "Copier vers un autre projet" }));
    fireEvent.change(screen.getByRole("combobox", { name: "Projet de destination" }), { target: { value: "namur" } });
    fireEvent.click(screen.getByText("Potager de Namur"));
    fireEvent.click(screen.getByRole("button", { name: "Copier" }));
    await waitFor(() => expect(annoncer).toHaveBeenCalledWith("Copie faite dans le projet Potager de Namur."));
    expect(appels.find((a) => a.method === "PATCH")?.url).toMatch(/\/recordings\/55\/copy$/);
    expect(screen.queryByText("Accueil du projet cible")).toBeNull();
  });

  it("n'offre pas la copie quand l'élément n'est que déplaçable", async () => {
    stub({ ...BASE, copyable: false });
    rendre();
    expect(await screen.findByRole("button", { name: "Déplacer vers un autre projet" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Copier vers un autre projet" })).toBeNull();
  });

  it("crée le lien public avec ses commentaires, le copie et le désactive après confirmation", async () => {
    const lien = { recording_id: 55, active: true, include_comments: true, token: "tok", url: "https://exemple.org/public/tok" };
    const appels = stub(BASE, (etat, a) => {
      if (a.method === "POST") etat.public_link = lien;
      else etat.public_link = { ...lien, active: JSON.parse(a.body!).active };
    });
    const annoncer = rendre();
    fireEvent.click(await screen.findByRole("button", { name: "Lien public" }));
    fireEvent.click(screen.getByRole("checkbox", { name: "Inclure les commentaires" }));
    fireEvent.click(screen.getByRole("button", { name: "Obtenir un lien public" }));
    expect(await screen.findByDisplayValue("https://exemple.org/public/tok")).toBeInTheDocument();
    expect(JSON.parse(appels.find((a) => a.method === "POST")!.body!)).toEqual({ include_comments: true });
    fireEvent.click(screen.getByRole("button", { name: "Désactiver le lien" }));
    fireEvent.click(screen.getAllByRole("button", { name: "Désactiver le lien" }).at(-1)!);
    await waitFor(() => expect(annoncer).toHaveBeenCalledWith("Lien public désactivé."));
    expect(JSON.parse(appels.find((a) => a.method === "PATCH")!.body!)).toEqual({ active: false });
    expect(await screen.findByRole("button", { name: "Réactiver le lien" })).toBeInTheDocument();
  });

  it("lit l'historique de l'élément, même sans droit d'écriture", async () => {
    stub({ ...BASE, writable: false, movable: false, copyable: false, spotlightable: false, shareable: false });
    rendre();
    fireEvent.click(await screen.findByRole("button", { name: "Historique" }));
    expect(screen.getByRole("heading", { name: "Historique" })).toHaveFocus();
    expect(screen.getByText(/Julie Exemple a créé l'élément/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Fermer l'historique" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Historique" })).toHaveFocus());
  });
});
