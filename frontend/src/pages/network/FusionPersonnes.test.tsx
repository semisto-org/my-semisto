import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { repondreSommaireVide } from "../../test/sommaireVide";

const moi = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "human",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: [],
    espace_membre: false,
    superadmin: true,
    impersonation: null,
  },
};

const hub = { id: 1, name: "Semisto Wallonie" };
const CAMILLE = { id: 10, name: "Camille Gagnante", display_name: "Camille", email: "gagnante@exemple.org", hubs: [hub] };
const DOUBLON = { id: 11, name: "Camille Doublon", display_name: "Camille D.", email: "doublon@exemple.org", hubs: [hub, { id: 2, name: "Semisto Catalunya" }] };
const RECAP = {
  preview: {
    recordings: 3,
    events: 1,
    comments: 0,
    boosts: 2,
    subscriptions: 1,
    assignments: 4,
    timesheet_hours: 1.5,
    enrollments: 1,
    double_paid_hubs: ["Semisto Wallonie"],
  },
  survivor: CAMILLE,
  absorbed: { ...DOUBLON, alias_email: "doublon@exemple.org" },
};

type Appel = { url: string; method: string; body: Record<string, unknown> | null };

let recherches: string[] = [];
let echecRecherche: { status: number; json: unknown } | null = null;

function stub(ecrire: { status: number; json: unknown } = { status: 200, json: { merged: true, message: "Comptes fusionnés : Camille porte maintenant tout l'historique de Doublon." } }) {
  const appels: Appel[] = [];
  recherches = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(moi), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET") {
        const body = init.body ? (JSON.parse(String(init.body)) as Record<string, unknown>) : null;
        appels.push({ url, method: init.method, body });
        if (body?.dry_run) return Promise.resolve(new Response(JSON.stringify(RECAP), { status: 200 }));
        return Promise.resolve(new Response(JSON.stringify(ecrire.json), { status: ecrire.status }));
      }
      const q = new URL(url, "http://x").searchParams.get("q") ?? "";
      recherches.push(q);
      if (echecRecherche) return Promise.resolve(new Response(JSON.stringify(echecRecherche.json), { status: echecRecherche.status }));
      const results = q.includes("gagn") ? [CAMILLE] : q.includes("doublon") ? [DOUBLON] : [];
      return Promise.resolve(new Response(JSON.stringify({ people_merges: { query: q, results, truncated: false, results_max: 50 } }), { status: 200 }));
    }),
  );
  return appels;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/network/people-merges"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

async function choisir(testId: string, motif: string, nom: string) {
  const bloc = await screen.findByTestId(testId);
  fireEvent.change(within(bloc).getByLabelText("Nom, prénom ou e-mail"), { target: { value: motif } });
  fireEvent.click(within(bloc).getByRole("button", { name: "Chercher" }));
  fireEvent.click(await within(bloc).findByRole("button", { name: `Choisir ${nom}` }));
}

afterEach(() => {
  cleanup();
  echecRecherche = null;
  vi.unstubAllGlobals();
});

describe("Fusionner des personnes", () => {
  it("le récapitulatif chiffré précède tout, puis la confirmation nomme les deux personnes avant l'envoi", async () => {
    const appels = stub();
    renderPage();
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Fusionner des personnes"));
    expect(screen.queryByTestId("fusion-recap")).toBeNull();

    await choisir("fusion-gardee", "gagn", "Camille Gagnante");
    await choisir("fusion-absorbee", "doublon", "Camille Doublon");

    const recap = await screen.findByTestId("fusion-recap");
    expect(within(recap).getByTestId("fusion-comptes").textContent).toContain("3 enregistrements créés");
    expect(within(recap).getByTestId("fusion-comptes").textContent).toContain("1,5 heures de timesheet");
    expect(within(recap).getByTestId("fusion-double-paiement").textContent).toContain("Semisto Wallonie");
    expect(within(recap).getByTestId("fusion-alias").textContent).toContain("doublon@exemple.org");
    // Le récapitulatif n'a rien fusionné.
    expect(appels).toHaveLength(1);
    expect(appels[0]?.body).toMatchObject({ survivor_id: 10, absorbed_id: 11, dry_run: true });

    fireEvent.click(screen.getByTestId("fusion-demander"));
    const confirmation = await screen.findByTestId("fusion-confirmation");
    expect(confirmation.textContent).toContain("Fusionner Camille Doublon dans Camille Gagnante ?");
    expect(confirmation.textContent).toContain("C'est définitif");
    await waitFor(() => expect(document.activeElement).toBe(confirmation));
    expect(appels).toHaveLength(1);

    fireEvent.click(screen.getByTestId("fusion-valider"));
    await waitFor(() => expect(screen.getByTestId("fusion-faite")).toBeTruthy());
    expect(appels).toHaveLength(2);
    expect(appels[1]?.body).toEqual({ survivor_id: 10, absorbed_id: 11, confirmed: true });
    expect(screen.getByTestId("fusion-faite").textContent).toContain("Comptes fusionnés");
    // Le formulaire repart à zéro et le focus revient au titre.
    expect(screen.queryByTestId("fusion-recap")).toBeNull();
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Fusionner des personnes"));
  });

  it("« Annuler » ne fusionne rien et rend le focus au bouton", async () => {
    const appels = stub();
    renderPage();
    await choisir("fusion-gardee", "gagn", "Camille Gagnante");
    await choisir("fusion-absorbee", "doublon", "Camille Doublon");
    fireEvent.click(await screen.findByTestId("fusion-demander"));
    fireEvent.click(within(await screen.findByTestId("fusion-confirmation")).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("fusion-demander")));
    expect(appels.filter((a) => !a.body?.dry_run)).toHaveLength(0);
  });

  it("on ne peut pas choisir deux fois la même personne", async () => {
    stub();
    renderPage();
    await choisir("fusion-gardee", "gagn", "Camille Gagnante");
    const bloc = screen.getByTestId("fusion-absorbee");
    fireEvent.change(within(bloc).getByLabelText("Nom, prénom ou e-mail"), { target: { value: "gagn" } });
    fireEvent.click(within(bloc).getByRole("button", { name: "Chercher" }));
    const bouton = await within(bloc).findByRole("button", { name: "Choisir Camille Gagnante" });
    expect((bouton as HTMLButtonElement).disabled).toBe(true);
  });

  it("un refus du serveur à la fusion est dit, rattaché par une alerte", async () => {
    stub({ status: 403, json: { error: { code: "impersonation_refused", message: "Pendant une prise d'identité, on ne fusionne pas de comptes." } } });
    renderPage();
    await choisir("fusion-gardee", "gagn", "Camille Gagnante");
    await choisir("fusion-absorbee", "doublon", "Camille Doublon");
    fireEvent.click(await screen.findByTestId("fusion-demander"));
    fireEvent.click(await screen.findByTestId("fusion-valider"));
    const alerte = await screen.findByTestId("fusion-erreur");
    expect(alerte.textContent).toContain("on ne fusionne pas de comptes");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("fusion-demander")));
  });

  it("une recherche en échec le dit (alerte) au lieu de rester sur « Recherche… »", async () => {
    stub();
    echecRecherche = { status: 500, json: {} };
    renderPage();
    const bloc = await screen.findByTestId("fusion-gardee");
    fireEvent.change(within(bloc).getByLabelText("Nom, prénom ou e-mail"), { target: { value: "gagn" } });
    fireEvent.click(within(bloc).getByRole("button", { name: "Chercher" }));
    const alerte = await within(bloc).findByRole("alert");
    expect(alerte.textContent).toContain("La recherche n'a pas abouti");
    expect(within(bloc).queryByText("Recherche…")).toBeNull();
  });

  it("un 403 de la recherche est dit au niveau de la page, avec le message de la prise d'identité", async () => {
    stub();
    echecRecherche = { status: 403, json: { error: { code: "impersonation_refused" } } };
    renderPage();
    const bloc = await screen.findByTestId("fusion-gardee");
    fireEvent.change(within(bloc).getByLabelText("Nom, prénom ou e-mail"), { target: { value: "gagn" } });
    fireEvent.click(within(bloc).getByRole("button", { name: "Chercher" }));
    const refus = await screen.findByTestId("fusion-refus");
    expect(refus.textContent).toContain("Pendant une prise d'identité");
    expect(within(bloc).queryByText("Recherche…")).toBeNull();
  });

  it("un 403 sans code particulier dit que la page est réservée aux superadmins", async () => {
    stub();
    echecRecherche = { status: 403, json: { error: { code: "forbidden" } } };
    renderPage();
    const bloc = await screen.findByTestId("fusion-gardee");
    fireEvent.change(within(bloc).getByLabelText("Nom, prénom ou e-mail"), { target: { value: "gagn" } });
    fireEvent.click(within(bloc).getByRole("button", { name: "Chercher" }));
    expect((await screen.findByTestId("fusion-refus")).textContent).toContain("réservée aux superadmins");
  });

  it("le focus ne tombe pas sur BODY : « Choisir » mène à « Changer », « Changer » au champ de recherche", async () => {
    stub();
    renderPage();
    await choisir("fusion-gardee", "gagn", "Camille Gagnante");
    const bloc = screen.getByTestId("fusion-gardee");
    const changer = within(bloc).getByRole("button", { name: "Changer la personne : Camille Gagnante" });
    await waitFor(() => expect(document.activeElement).toBe(changer));
    fireEvent.click(changer);
    const champ = await within(bloc).findByLabelText("Nom, prénom ou e-mail");
    await waitFor(() => expect(document.activeElement).toBe(champ));
  });

  it("après une fusion, les recherches en cache sont jetées et les deux choix repartent à zéro", async () => {
    stub();
    renderPage();
    await choisir("fusion-gardee", "gagn", "Camille Gagnante");
    await choisir("fusion-absorbee", "doublon", "Camille Doublon");
    fireEvent.click(await screen.findByTestId("fusion-demander"));
    fireEvent.click(await screen.findByTestId("fusion-valider"));
    await waitFor(() => expect(screen.getByTestId("fusion-faite")).toBeTruthy());
    // Les deux blocs ont retrouvé leur champ de recherche, sans personne choisie.
    expect(screen.queryByTestId("fusion-gardee-choisie")).toBeNull();
    expect(screen.queryByTestId("fusion-absorbee-choisie")).toBeNull();
    // Une même recherche repart au serveur : plus de compte absorbé en cache.
    const avant = recherches.filter((q) => q === "doublon").length;
    const bloc = screen.getByTestId("fusion-absorbee");
    fireEvent.change(within(bloc).getByLabelText("Nom, prénom ou e-mail"), { target: { value: "doublon" } });
    fireEvent.click(within(bloc).getByRole("button", { name: "Chercher" }));
    await within(bloc).findByRole("button", { name: "Choisir Camille Doublon" });
    expect(recherches.filter((q) => q === "doublon").length).toBe(avant + 1);
  });

  it("le succès n'est annoncé qu'une fois (une seule région de statut le porte)", async () => {
    stub();
    renderPage();
    await choisir("fusion-gardee", "gagn", "Camille Gagnante");
    await choisir("fusion-absorbee", "doublon", "Camille Doublon");
    fireEvent.click(await screen.findByTestId("fusion-demander"));
    fireEvent.click(await screen.findByTestId("fusion-valider"));
    await waitFor(() => expect(screen.getByTestId("fusion-faite")).toBeTruthy());
    await new Promise((r) => setTimeout(r, 120));
    expect(screen.getAllByText(/Comptes fusionnés/)).toHaveLength(1);
  });
});
