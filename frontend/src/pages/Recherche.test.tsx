import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Recherche, Resultat } from "../api/mySearch";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const resultat = (id: number, title: string, extra: Partial<Resultat> = {}): Resultat => ({
  id, hub_id: 1, type: "Todo", type_label: "Tâche", title, annule: false, contenant: null, extrait: null,
  projet: { id: 10, name: "Verger des Sources" }, auteur: "Julie Exemple", date: "2026-11-20T10:00:00Z", ...extra,
});

const REPONSE: Recherche = {
  q: "pommiers", outil: null, tri: "best_match", periode: "last_12_months",
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  outils: [],
  resultats: [
    resultat(1, "Tailler les pommiers", { contenant: "Hiver" }),
    resultat(2, "Plan de plantation", {
      type: "Message", type_label: "Message", hub_id: 2, projet: { id: 20, name: "Bosc" },
      extrait: [{ texte: "On plante les ", trouve: false }, { texte: "pommiers", trouve: true }, { texte: " en mars.", trouve: false }],
    }),
    resultat(3, "Visite des pommiers", { type: "ScheduleEntry", type_label: "Événement", annule: true }),
  ],
};

type Reponse = Recherche | "erreur" | "attente";

function stub(reponses: Reponse[] = [REPONSE]) {
  const urls: string[] = [];
  const file = [...reponses];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      urls.push(url);
      const r = file.length > 1 ? file.shift()! : file[0]!;
      if (r === "attente") return new Promise(() => {});
      if (r === "erreur") return Promise.resolve(new Response("{}", { status: 500 }));
      return Promise.resolve(new Response(JSON.stringify({ my_search: structuredClone(r) }), { status: 200 }));
    }),
  );
  return urls;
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

describe("Recherche", () => {
  afterEach(() => {
    cleanup();
    window.history.replaceState(null, "", "/");
    vi.unstubAllGlobals();
  });

  it("sans requête : un conseil, le champ a le focus, aucun appel", () => {
    const urls = stub();
    renderPage("/recherche");
    const champ = screen.getByRole("searchbox", { name: "Chercher dans tous tes hubs" });
    expect(champ).toHaveFocus();
    expect(screen.getByText(/Tape un mot pour chercher/)).toBeInTheDocument();
    expect(urls).toEqual([]);
  });

  it("soumettre met à jour ?q= et le focus reste dans le champ", async () => {
    const urls = stub();
    renderPage("/recherche");
    const champ = screen.getByRole("searchbox", { name: "Chercher dans tous tes hubs" });
    fireEvent.change(champ, { target: { value: " pommiers " } });
    fireEvent.submit(champ.closest("form")!);
    await screen.findByText("Tailler les pommiers");
    expect(window.location.search).toBe("?q=pommiers");
    expect(champ).toHaveFocus();
    expect(urls[0]).toContain("/api/v1/my/search?q=pommiers");
  });

  it("les résultats : type, titre, extrait surligné, projet, date, pastille de hub, lien étiré vers /ouvrir", async () => {
    stub();
    renderPage("/recherche?q=pommiers");
    const lien = await screen.findByRole("link", { name: "Tailler les pommiers" });
    expect(lien.getAttribute("href")).toBe("/ouvrir/recording/1");
    const ligne = lien.closest("li")!;
    expect(within(ligne).getByText("Tâche")).toBeInTheDocument();
    expect(within(ligne).getByText("Semisto Wallonie")).toBeInTheDocument();
    expect(within(ligne).getByText(/Verger des Sources · Hiver · Julie Exemple/)).toBeInTheDocument();
    expect(within(ligne).getByText("20 nov. 2026")).toBeInTheDocument();

    const message = screen.getByRole("link", { name: "Plan de plantation" }).closest("li")!;
    expect(within(message).getByText("pommiers").tagName).toBe("MARK");
    expect(within(message).getByText("Semisto Catalunya")).toBeInTheDocument();

    const annule = screen.getByRole("link", { name: "Visite des pommiers" }).closest("li")!;
    expect(within(annule).getByText("Annulé")).toBeInTheDocument();

    expect(screen.getByRole("status")).toHaveTextContent("3 résultats pour « pommiers ».");
  });

  it("un seul hub : pas de pastille de hub", async () => {
    stub([{ ...REPONSE, hubs: [{ id: 1, name: "Semisto Wallonie" }] }]);
    renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    expect(screen.queryByText("Semisto Wallonie")).not.toBeInTheDocument();
  });

  it("les facettes passent dans l'URL et l'appel", async () => {
    const urls = stub();
    renderPage("/recherche?q=pommiers");
    await screen.findByText("Tailler les pommiers");
    fireEvent.click(screen.getByRole("button", { name: "Tâches" }));
    await waitFor(() => expect(window.location.search).toBe("?q=pommiers&outil=todos"));
    expect(screen.getByRole("button", { name: "Tâches" })).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(screen.getByRole("button", { name: "Plus récents" }));
    fireEvent.click(screen.getByRole("button", { name: "Tout" }));
    await waitFor(() => expect(urls.at(-1)).toContain("tri=most_recent&periode=all_time&outil=todos"));
  });

  it("aucun résultat", async () => {
    stub([{ ...REPONSE, resultats: [] }]);
    renderPage("/recherche?q=pommiers");
    expect(await screen.findByText(/Aucun résultat pour « pommiers » avec ces filtres\./)).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("Aucun résultat pour « pommiers ».");
  });

  it("pendant le chargement", async () => {
    stub(["attente"]);
    renderPage("/recherche?q=pommiers");
    expect(await screen.findByText("Recherche en cours…")).toBeInTheDocument();
  });

  it("une erreur : Réessayer relance et rend le focus au titre", async () => {
    stub(["erreur", "erreur", "erreur", REPONSE]);
    renderPage("/recherche?q=pommiers");
    const alerte = await screen.findByRole("alert", {}, { timeout: 5000 });
    expect(alerte).toHaveTextContent("Impossible de lancer la recherche.");
    fireEvent.click(within(alerte).getByRole("button", { name: "Réessayer" }));
    await screen.findByText("Tailler les pommiers");
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Recherche" })).toHaveFocus());
  });
});
