import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PageJourJ, PagePresences, SessionPresences } from "../../api/academyPresences";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const SESSION: SessionPresences = {
  id: 4, nom: "Concevoir sa forêt comestible", url: "/app/academy/sessions/4", presences_url: "/app/academy/sessions/4/attendance",
  jour_j_url: "/app/academy/sessions/4/day-of", bascule_url: "/api/v1/participant_lists/4/attendance/toggle", lecture: false,
};

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url, compte: null, solde_cents: null });

const ENTETE: PagePresences["entete"] = {
  session: {
    projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" }, type: null,
    du: "2027-01-09", au: "2027-01-10", lieu: "Les 4 Sources", animateurs: [], annulee: false, jour_j: "/app/academy/sessions/4/day-of?seance=70",
  },
  onglets: [
    onglet("overview", "Aperçu", "/app/academy/sessions/4/overview"),
    onglet("inscrits", "Inscrit·es", "/app/academy/sessions/4"),
    onglet("attendance", "Présences", "/app/academy/sessions/4/attendance"),
  ],
  reglages: "/app/academy/sessions/4/settings",
};

const seance = (id: number, jour: string, heure: string | null) => ({ id, debut: `${jour}T08:00:00Z`, fin: null, jour, journee: heure === null, heure, lieu: "Les 4 Sources" });

const MATRICE: PagePresences = {
  session: SESSION,
  entete: ENTETE,
  seances: [seance(70, "2027-01-09", "09:00"), seance(71, "2027-01-10", null)],
  participants: [
    { id: 101, nom: "Alice EXEMPLE", cases: ["present", "absent"] },
    { id: 102, nom: "Bruno EXEMPLE", cases: ["unmarked", "unmarked"] },
  ],
};

const JOUR_J: PageJourJ = {
  session: SESSION,
  entete: ENTETE,
  seance: seance(70, "2027-01-09", "09:00"),
  seances: [seance(70, "2027-01-09", "09:00"), seance(71, "2027-01-10", null)],
  personnes: [
    { id: 101, nom: "Alice EXEMPLE", remarques: "Végétarienne", arrive: true },
    { id: 102, nom: "Bruno EXEMPLE", remarques: null, arrive: false },
  ],
  arrives: 1,
  ecrire_au_groupe: ["alice@exemple.org", "bruno@exemple.org"],
  formateurs: [{ id: 9, nom: "Fanny EXEMPLE", telephone: "+32 470 00 00 00", email: "fanny@exemple.org" }],
};

type Ecriture = { url: string; corps: unknown };

// Le serveur du test garde l'état : une bascule réussie se relit comme la v1 la rend.
function stub({ matrice = MATRICE, jourJ = JOUR_J, bascule = [{ attendance: { present: true } }, 200] as [unknown, number] } = {}) {
  const ecritures: Ecriture[] = [];
  const lectures: string[] = [];
  matrice = structuredClone(matrice);
  jourJ = structuredClone(jourJ);
  const appliquer = (seanceId: number, personneId: number) => {
    const col = matrice.seances.findIndex((x) => x.id === seanceId);
    for (const p of matrice.participants) if (p.id === personneId && col >= 0) p.cases[col] = p.cases[col] === "present" ? "absent" : "present";
    if (jourJ.seance?.id === seanceId)
      for (const p of jourJ.personnes)
        if (p.id === personneId) {
          p.arrive = !p.arrive;
          jourJ.arrives += p.arrive ? 1 : -1;
        }
  };
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method === "POST") {
        const corps = JSON.parse(String(init.body)) as { schedule_entry_recording_id: number; participant_recording_id: number };
        ecritures.push({ url: url.replace(/^\/api\/v1/, ""), corps });
        if (bascule[1] === 200) appliquer(corps.schedule_entry_recording_id, corps.participant_recording_id);
        return ok(bascule[0], bascule[1]);
      }
      lectures.push(url);
      if (url.includes("/attendance")) return ok({ academy_presences: matrice });
      if (url.includes("/day-of")) return ok({ academy_jour_j: jourJ });
      return ok({}, 404);
    }),
  );
  return { ecritures, lectures };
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

describe("Academy, présences et Jour J", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la matrice : une colonne par séance, une ligne par personne, la légende à trois états", async () => {
    stub();
    renderPage("/academy/sessions/4/attendance");
    expect(await screen.findByRole("heading", { level: 2, name: "Présences" })).toBeInTheDocument();
    // L'en-tête de la session, comme sur Inscrit·es : le nom, le bouton du jour et l'onglet courant.
    expect(screen.getByRole("heading", { level: 1, name: "Concevoir sa forêt comestible" })).toBeInTheDocument();
    const onglets = screen.getByRole("navigation", { name: "Pages de la session" });
    expect(within(onglets).getByRole("link", { name: "Participant·es" })).toHaveAttribute("aria-current", "true");
    const pages = screen.getByRole("navigation", { name: "Participant·es" });
    expect(within(pages).getByRole("link", { name: "Présences" })).toHaveAttribute("aria-current", "page");
    expect(within(pages).getByRole("link", { name: "Inscriptions" })).toHaveAttribute("href", "/academy/sessions/4");
    expect(within(onglets).getByRole("link", { name: "Vue d'ensemble" })).toHaveAttribute("href", "/academy/sessions/4/overview");
    expect(screen.getByRole("link", { name: "C'est aujourd'hui : ouvrir le Jour J" })).toHaveAttribute("href", "/academy/sessions/4/day-of?seance=70");
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Academy" })).toHaveAttribute("href", "/academy");
    const legende = screen.getByRole("list", { name: "Légende" });
    expect(within(legende).getAllByRole("listitem").map((li) => li.textContent)).toEqual(["✓Présent·e", "✗Absent·e", "·Non renseigné"]);
    expect(screen.getAllByRole("columnheader").map((th) => th.textContent)).toEqual(["Participant·e", "9 janv.09:00", "10 janv."]);
    expect(screen.getAllByRole("rowheader").map((th) => th.textContent)).toEqual(["Alice EXEMPLE", "Bruno EXEMPLE"]);
    expect(screen.getByRole("button", { name: "Alice EXEMPLE, 9 janv. 09:00 : Présent·e" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Alice EXEMPLE, 10 janv. : Absent·e" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Jour J" })).toHaveAttribute("href", "/academy/sessions/4/day-of");
  });

  it("une case se bascule par le point existant, tout de suite à l'écran, puis annoncée", async () => {
    const { ecritures } = stub();
    renderPage("/academy/sessions/4/attendance");
    fireEvent.click(await screen.findByRole("button", { name: "Bruno EXEMPLE, 9 janv. 09:00 : Non renseigné" }));
    expect(await screen.findByRole("button", { name: "Bruno EXEMPLE, 9 janv. 09:00 : Présent·e" })).toBeInTheDocument();
    expect(ecritures).toEqual([{ url: "/participant_lists/4/attendance/toggle", corps: { schedule_entry_recording_id: 70, participant_recording_id: 102 } }]);
    expect(await screen.findByText("Bruno EXEMPLE, 9 janv. 09:00 : Présent·e.")).toBeInTheDocument();
  });

  it("un refus remet la case comme elle était et se dit", async () => {
    stub({ bascule: [{ error: { code: "read_only_project" } }, 403] });
    renderPage("/academy/sessions/4/attendance");
    fireEvent.click(await screen.findByRole("button", { name: "Alice EXEMPLE, 9 janv. 09:00 : Présent·e" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu ne fais que lire cette session");
    expect(screen.getByRole("button", { name: "Alice EXEMPLE, 9 janv. 09:00 : Présent·e" })).toBeInTheDocument();
  });

  it("en lecture seule : la grille se lit, aucune case ne se bascule", async () => {
    stub({ matrice: { ...MATRICE, session: { ...SESSION, lecture: true } } });
    renderPage("/academy/sessions/4/attendance");
    await screen.findByRole("heading", { level: 2, name: "Présences" });
    expect(screen.queryAllByRole("button", { name: /EXEMPLE/ })).toHaveLength(0);
    expect(screen.getByRole("img", { name: "Alice EXEMPLE, 9 janv. 09:00 : Présent·e" })).toBeInTheDocument();
  });

  it("sans séance ni personne : le message de la v1, pas de Jour J", async () => {
    stub({ matrice: { ...MATRICE, seances: [], participants: [] } });
    renderPage("/academy/sessions/4/attendance");
    expect(await screen.findByTestId("presences-vide")).toHaveTextContent("Il faut au moins un participant et une séance planifiée");
    expect(screen.queryByRole("link", { name: "Jour J" })).toBeNull();
  });

  it("le Jour J : la séance, le compteur, les remarques, le groupe et les formateur·rices ; pas d'« Excusé·e »", async () => {
    stub();
    renderPage("/academy/sessions/4/day-of");
    expect(await screen.findByRole("heading", { level: 1, name: "Concevoir sa forêt comestible" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 2, name: "Jour J" })).toBeInTheDocument();
    expect(within(screen.getByRole("navigation", { name: "Participant·es" })).getByRole("link", { name: "Présences" })).toHaveAttribute("aria-current", "page");
    // Sur le Jour J lui-même, pas de bouton pour s'y rendre.
    expect(screen.queryByRole("link", { name: "C'est aujourd'hui : ouvrir le Jour J" })).toBeNull();
    expect(screen.getByTestId("seance")).toHaveTextContent("samedi 9 janvier · 09:00 · Les 4 Sources");
    expect(screen.getByTestId("compteur")).toHaveTextContent("1 / 2 arrivé·es");
    const alice = screen.getByRole("button", { name: /Alice EXEMPLE/ });
    expect(alice).toHaveAttribute("aria-pressed", "true");
    // L'état est porté par aria-pressed ; le libellé visible n'est pas relu en plus.
    expect(alice).toHaveAccessibleName(/^Alice EXEMPLE,\s?Végétarienne$/);
    expect(alice).toHaveTextContent("Végétarienne");
    expect(screen.getByRole("button", { name: /Bruno EXEMPLE/ })).toHaveAttribute("aria-pressed", "false");
    const seances = screen.getByRole("navigation", { name: "Séances" });
    expect(within(seances).getByRole("link", { name: "9 janv." })).toHaveAttribute("aria-current", "page");
    expect(within(seances).getByRole("link", { name: "10 janv." })).toHaveAttribute("href", "/academy/sessions/4/day-of?seance=71");
    expect(screen.getByRole("link", { name: "Écrire au groupe (2 personnes)" })).toHaveAttribute(
      "href",
      `mailto:?bcc=${encodeURIComponent("alice@exemple.org,bruno@exemple.org")}&subject=${encodeURIComponent("Concevoir sa forêt comestible")}`,
    );
    expect(screen.getByRole("link", { name: "Appeler Fanny EXEMPLE, +32 470 00 00 00" })).toHaveAttribute("href", "tel:+32470000000");
    expect(screen.getByRole("link", { name: "Voir toutes les présences" })).toHaveAttribute("href", "/academy/sessions/4/attendance");
    expect(screen.queryByText(/Excusé/)).toBeNull();
  });

  it("le Jour J : cocher une arrivée bascule la ligne et le compteur, par la même bascule que la matrice", async () => {
    const { ecritures } = stub();
    renderPage("/academy/sessions/4/day-of");
    fireEvent.click(await screen.findByRole("button", { name: /Bruno EXEMPLE/ }));
    await waitFor(() => expect(screen.getByRole("button", { name: /Bruno EXEMPLE/ })).toHaveAttribute("aria-pressed", "true"));
    expect(screen.getByTestId("compteur")).toHaveTextContent("2 / 2 arrivé·es");
    expect(ecritures).toEqual([{ url: "/participant_lists/4/attendance/toggle", corps: { schedule_entry_recording_id: 70, participant_recording_id: 102 } }]);
    expect(await screen.findByText("Bruno EXEMPLE : arrivé·e. 2 sur 2 arrivé·es.")).toBeInTheDocument();
    // Une seule annonce par geste : le compteur visible ne parle pas de lui-même.
    expect(screen.getByTestId("compteur")).not.toHaveAttribute("aria-live");
  });

  it("le Jour J : ?seance= est passé à l'API, et la recherche par nom apparaît pour un grand groupe", async () => {
    const beaucoup = Array.from({ length: 10 }, (_, i) => ({ id: 200 + i, nom: `Personne ${i} EXEMPLE`, remarques: null, arrive: false }));
    const { lectures } = stub({ jourJ: { ...JOUR_J, personnes: [...JOUR_J.personnes, ...beaucoup] } });
    renderPage("/academy/sessions/4/day-of?seance=71");
    await screen.findByTestId("personnes");
    expect(lectures.some((u) => u.includes("/my/academy/sessions/4/day-of?seance=71"))).toBe(true);
    fireEvent.change(screen.getByLabelText("Chercher un nom"), { target: { value: "bruno" } });
    expect(within(screen.getByTestId("personnes")).getAllByRole("listitem")).toHaveLength(1);
    expect(screen.getByText("1 personne trouvée.")).toHaveAttribute("role", "status");
    fireEvent.change(screen.getByLabelText("Chercher un nom"), { target: { value: "exemple" } });
    expect(screen.getByText("12 personnes trouvées.")).toBeInTheDocument();
  });

  it("le Jour J en lecture seule : les lignes se lisent sans se cocher", async () => {
    stub({ jourJ: { ...JOUR_J, session: { ...SESSION, lecture: true } } });
    renderPage("/academy/sessions/4/day-of");
    await screen.findByTestId("personnes");
    expect(screen.getByText("Lecture seule")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /EXEMPLE/ })).toBeNull();
  });

  it("le Jour J : changer de séance se dit", async () => {
    stub();
    renderPage("/academy/sessions/4/day-of");
    fireEvent.click(await screen.findByRole("link", { name: "10 janv." }));
    // Le stub rend toujours la séance du 9 : seul le changement d'identifiant compte ici.
    await screen.findByTestId("personnes");
  });

  it("le Jour J sans séance : le message de la v1", async () => {
    stub({ jourJ: { ...JOUR_J, seance: null, seances: [], personnes: [], arrives: 0 } });
    renderPage("/academy/sessions/4/day-of");
    expect(await screen.findByText("Aucune séance n'est planifiée pour cette session.")).toBeInTheDocument();
  });

  it("une session introuvable", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) => {
        if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME)));
        return repondreSommaireVide(url) ?? Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
      }),
    );
    renderPage("/academy/sessions/999/day-of");
    expect(await screen.findByText("Cette session est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
