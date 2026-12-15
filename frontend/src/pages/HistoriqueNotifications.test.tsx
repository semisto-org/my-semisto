import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { HistoriqueNotifications as Historique, LigneHistorique } from "../api/myNotifications";
import { repondreSommaireVide } from "../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const ligne = (id: number, title: string, extra: Partial<LigneHistorique> = {}): LigneHistorique => ({
  id, ids: [id], kind: "comment", phrase: "a commenté", complement: null, acteurs: ["Julie"], acteurs_total: 1, title,
  recording_id: 100 + id, project: "Verger", hub_id: 1, created_at: new Date(Date.now() - 3_600_000).toISOString(), count: 1,
  lue: false, groupe: "7", arretable: true, ...extra,
});

const DONNEES: Historique = {
  hub: { id: 1, name: "Semisto Wallonie" },
  nouveautes: [
    ligne(1, "Tailler les pommiers"),
    ligne(2, "Semer", { groupe: "8", project: "Potager" }),
    ligne(3, "Rappel", { groupe: "none", project: null, recording_id: null, arretable: false, kind: "hub_export_ready", phrase: "Ton export est prêt", acteurs: [], acteurs_total: 0 }),
  ],
  precedentes: [ligne(4, "Déjà vu", { lue: true })],
};

function stub(initial: Historique | null = DONNEES, geste500 = false) {
  let etat = initial && structuredClone(initial);
  const appels: { url: string; method: string; body: unknown }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const method = init.method ?? "GET";
      if (url.endsWith("/my/notifications/history")) return etat ? ok({ notifications_history: etat }) : ok({}, 500);
      const lue = url.match(/\/notifications\/(\d+)\/read$/);
      if (lue || url.endsWith("/notifications/read_all") || url.includes("/subscription")) {
        const body = init.body ? JSON.parse(String(init.body)) : undefined;
        appels.push({ url, method, body });
        if (geste500) return ok({}, 500);
        if (etat && lue) {
          const id = Number(lue[1]);
          const a = etat.nouveautes.find((l) => l.id === id);
          const b = etat.precedentes.find((l) => l.id === id);
          if (a && body?.read !== "0") {
            etat.nouveautes = etat.nouveautes.filter((l) => l.id !== id);
            etat.precedentes = [{ ...a, lue: true }, ...etat.precedentes];
          } else if (b && body?.read === "0") {
            etat.precedentes = etat.precedentes.filter((l) => l.id !== id);
            etat.nouveautes = [{ ...b, lue: false }, ...etat.nouveautes];
          }
        } else if (etat && url.endsWith("/read_all")) {
          const vus = etat.nouveautes.filter((l) => !body?.group || l.groupe === body.group).map((l) => ({ ...l, lue: true }));
          etat.nouveautes = etat.nouveautes.filter((l) => body?.group && l.groupe !== body.group);
          etat.precedentes = [...vus, ...etat.precedentes];
        }
        return ok({ marked_read: 1 });
      }
      return ok({});
    }),
  );
  return appels;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/notifications/historique"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Historique des notifications", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("nouveautés rangées par projet, précédentes à part, chaque ligne ouvre sa cible", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Historique des notifications" })).toBeInTheDocument();
    expect(await screen.findByText("Ce qui t'a été signalé dans Semisto Wallonie.")).toBeInTheDocument();
    const nouveautes = screen.getByTestId("historique-nouveautes");
    const groupes = within(nouveautes).getAllByTestId("historique-groupe");
    expect(groupes).toHaveLength(3);
    expect(within(groupes[0]!).getByRole("heading", { level: 3, name: "Verger" })).toBeInTheDocument();
    expect(within(groupes[2]!).getByRole("heading", { level: 3, name: "Sans projet" })).toBeInTheDocument();
    // La ligne mène à la cible par la porte qui la marque lue ; sans élément, pas de lien.
    expect(within(groupes[0]!).getByRole("link", { name: /Julie a commenté «\sTailler les pommiers\s»/ })).toHaveAttribute("href", "/ouvrir/notification/1");
    expect(within(groupes[2]!).queryByRole("link")).not.toBeInTheDocument();
    expect(within(groupes[2]!).getByText(/Ton export est prêt/)).toBeInTheDocument();
    expect(within(groupes[2]!).queryByRole("button", { name: /Arrêter les notifications/ })).not.toBeInTheDocument();
    const precedentes = screen.getByTestId("historique-precedentes");
    expect(within(precedentes).getByRole("link", { name: /Déjà vu/ })).toBeInTheDocument();
    expect(within(precedentes).getByText("Verger")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Retour à « Pour toi »" })).toHaveAttribute("href", "/notifications");
    expect(screen.getByRole("link", { name: "Tes conversations (Messagerie)" })).toHaveAttribute("href", "/messagerie");
  });

  it("l'en-tête d'un groupe mène au projet et compte ses lignes ; la ligne garde son indice et son brief hors du lien", async () => {
    const donnees: Historique = {
      ...DONNEES,
      nouveautes: [
        ligne(1, "Tailler les pommiers", { indice: "3 voix à attribuer" }),
        ligne(5, "Réunion du cercle", { kind: "reminder", phrase: "Rappel", acteurs: [], acteurs_total: 0, brief: { phrase: "3 tâches encore ouvertes de la dernière fois · 5 points à l'ordre du jour", url: "/schedule_entries/105#ordre-du-jour" } }),
      ],
    };
    stub(donnees);
    renderPage();
    const groupe = (await screen.findAllByTestId("historique-groupe"))[0]!;
    expect(within(groupe).getByRole("link", { name: "Verger" })).toHaveAttribute("href", "/ouvrir/projet/7");
    expect(within(groupe).getByTestId("historique-groupe-compte")).toHaveTextContent("2 notifications");
    expect(within(groupe).getByText("3 voix à attribuer")).toBeInTheDocument();
    const lien = within(groupe).getByRole("link", { name: "Préparer l'ordre du jour" });
    expect(lien).toHaveAttribute("href", "/schedule_entries/105#ordre-du-jour");
    expect(lien).toHaveClass("min-h-11");
    // Hors du lien de la ligne : un lien ne contient pas un lien.
    expect(lien.closest("a")).toBe(lien);
    expect(within(groupe).getByText(/5 points à l'ordre du jour/)).toBeInTheDocument();
  });

  it("marquer lue : la ligne passe dans Précédentes, annoncé, le focus reste dans la page", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /Marquer comme lue\s*:\s*Tailler les pommiers/ }));
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/notifications/1/read", method: "POST", body: {} }));
    await waitFor(() => expect(within(screen.getByTestId("historique-precedentes")).getByRole("link", { name: /Tailler les pommiers/ })).toBeInTheDocument());
    expect(screen.getByRole("status", { name: "" })).toBeDefined();
    expect(document.activeElement).toBe(screen.getByRole("heading", { level: 2, name: "Nouveautés pour toi" }));
  });

  it("marquer comme non lue ramène la ligne dans les nouveautés", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /Marquer comme non lue\s*:\s*Déjà vu/ }));
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/notifications/4/read", method: "POST", body: { read: "0" } }));
    await waitFor(() => expect(within(screen.getByTestId("historique-nouveautes")).getByRole("link", { name: /Déjà vu/ })).toBeInTheDocument());
  });

  it("tout marquer lu, du hub puis d'un seul projet", async () => {
    const appels = stub();
    renderPage();
    const verger = (await screen.findAllByTestId("historique-groupe"))[0]!;
    fireEvent.click(within(verger).getByRole("button", { name: /Tout marquer lu/ }));
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/notifications/read_all", method: "POST", body: { group: "7" } }));
    await waitFor(() => expect(screen.getAllByTestId("historique-groupe")).toHaveLength(2));
    fireEvent.click(screen.getByTestId("historique-tout-lu"));
    await waitFor(() => expect(appels.at(-1)).toEqual({ url: "/api/v1/notifications/read_all", method: "POST", body: {} }));
    expect(await screen.findByText("Tu es à jour.")).toBeInTheDocument();
    expect(screen.queryByTestId("historique-tout-lu")).not.toBeInTheDocument();
  });

  it("arrêter les notifications d'un fil : désabonne l'élément", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /Arrêter les notifications\s*:\s*Tailler les pommiers/ }));
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/recordings/101/subscription", method: "DELETE", body: undefined }));
    await waitFor(() => expect(screen.getByRole("status", { hidden: true })).toBeDefined());
  });

  it("un geste refusé se dit, la ligne reste", async () => {
    stub(DONNEES, true);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /Marquer comme lue\s*:\s*Semer/ }));
    const statuts = await waitFor(() => {
      const s = screen.getAllByRole("status").find((n) => n.textContent === "Impossible de la marquer comme lue.");
      expect(s).toBeDefined();
      return s;
    });
    expect(statuts).toBeDefined();
    expect(within(screen.getByTestId("historique-nouveautes")).getByRole("link", { name: /Semer/ })).toBeInTheDocument();
  });

  it("rien : tu es à jour, rien de plus ancien ; un échec de lecture se relance", async () => {
    stub({ hub: DONNEES.hub, nouveautes: [], precedentes: [] });
    renderPage();
    expect(await screen.findByText("Tu es à jour.")).toBeInTheDocument();
    expect(screen.getByText("Rien de plus ancien.")).toBeInTheDocument();
    cleanup();
    stub(null);
    renderPage();
    expect(await screen.findByTestId("historique-echec")).toBeInTheDocument();
  });

  it("le panneau « Pour toi » mène à l'historique", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) => {
        if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
        if (url.endsWith("/my/notifications")) return Promise.resolve(new Response(JSON.stringify({ my_notifications: { hubs: [], a_toi: [], du_nouveau: [] } }), { status: 200 }));
        return Promise.resolve(new Response("{}", { status: 200 }));
      }),
    );
    const router = createMemoryRouter(routes, { initialEntries: ["/notifications"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    await waitFor(() => expect(router.state.location.pathname).toBe("/"));
    const panneau = await screen.findByRole("dialog", { name: "Pour toi" });
    expect(within(panneau).getByRole("link", { name: "Tout l'historique" })).toHaveAttribute("href", "/notifications/historique");
  });
});
