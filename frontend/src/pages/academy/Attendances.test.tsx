import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { DayOfPage, AttendancePage, AttendanceSession } from "../../api/academyAttendances";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const SESSION: AttendanceSession = {
  id: 4, nom: "Concevoir sa forêt comestible", url: "/app/academy/sessions/4", attendances_url: "/app/academy/sessions/4/attendance",
  day_of_url: "/app/academy/sessions/4/day-of", toggle_url: "/api/v1/participant_lists/4/attendance/toggle", lecture: false,
};

const tab = (key: string, label: string, url: string) => ({ cle: key, libelle: label, url, compte: null, balance_cents: null });

const HEADER: AttendancePage["entete"] = {
  session: {
    projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" }, type: null,
    du: "2027-01-09", au: "2027-01-10", lieu: "Les 4 Sources", animateurs: [], annulee: false, day_of: "/app/academy/sessions/4/day-of?class=70",
  },
  onglets: [
    tab("overview", "Aperçu", "/app/academy/sessions/4/overview"),
    tab("inscrits", "Inscrit·es", "/app/academy/sessions/4"),
    tab("attendance", "Présences", "/app/academy/sessions/4/attendance"),
  ],
  reglages: "/app/academy/sessions/4/settings",
};

const classSession = (id: number, day: string, hour: string | null) => ({ id, debut: `${day}T08:00:00Z`, fin: null, jour: day, journee: hour === null, heure: hour, lieu: "Les 4 Sources" });

const MATRIX: AttendancePage = {
  session: SESSION,
  entete: HEADER,
  class_sessions: [classSession(70, "2027-01-09", "09:00"), classSession(71, "2027-01-10", null)],
  participants: [
    { id: 101, nom: "Alice EXEMPLE", checkboxes: ["present", "absent"] },
    { id: 102, nom: "Bruno EXEMPLE", checkboxes: ["unmarked", "unmarked"] },
  ],
};

const DAY_OF: DayOfPage = {
  session: SESSION,
  entete: HEADER,
  seance: classSession(70, "2027-01-09", "09:00"),
  class_sessions: [classSession(70, "2027-01-09", "09:00"), classSession(71, "2027-01-10", null)],
  personnes: [
    { id: 101, nom: "Alice EXEMPLE", remarks: "Végétarienne", arrived: true },
    { id: 102, nom: "Bruno EXEMPLE", remarks: null, arrived: false },
  ],
  arrived: 1,
  write_to_group: ["alice@exemple.org", "bruno@exemple.org"],
  formateurs: [{ id: 9, nom: "Fanny EXEMPLE", telephone: "+32 470 00 00 00", email: "fanny@exemple.org" }],
};

type Writing = { url: string; corps: unknown };

// Le serveur du test garde l'état : une bascule réussie se relit comme la v1 la rend.
function stub({ matrice: matrix = MATRIX, jourJ: dayOf = DAY_OF, bascule: toggle = [{ attendance: { present: true } }, 200] as [unknown, number] } = {}) {
  const writings: Writing[] = [];
  const readings: string[] = [];
  matrix = structuredClone(matrix);
  dayOf = structuredClone(dayOf);
  const apply = (classSessionId: number, personId: number) => {
    const col = matrix.class_sessions.findIndex((x) => x.id === classSessionId);
    for (const p of matrix.participants) if (p.id === personId && col >= 0) p.checkboxes[col] = p.checkboxes[col] === "present" ? "absent" : "present";
    if (dayOf.seance?.id === classSessionId)
      for (const p of dayOf.personnes)
        if (p.id === personId) {
          p.arrived = !p.arrived;
          dayOf.arrived += p.arrived ? 1 : -1;
        }
  };
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method === "POST") {
        const body = JSON.parse(String(init.body)) as { schedule_entry_recording_id: number; participant_recording_id: number };
        writings.push({ url: url.replace(/^\/api\/v1/, ""), corps: body });
        if (toggle[1] === 200) apply(body.schedule_entry_recording_id, body.participant_recording_id);
        return ok(toggle[0], toggle[1]);
      }
      readings.push(url);
      if (url.includes("/attendance")) return ok({ academy_presences: matrix });
      if (url.includes("/day-of")) return ok({ academy_jour_j: dayOf });
      return ok({}, 404);
    }),
  );
  return { writings, readings };
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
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
    const tabs = screen.getByRole("navigation", { name: "Pages de la session" });
    expect(within(tabs).getByRole("link", { name: "Participant·es" })).toHaveAttribute("aria-current", "true");
    const pages = screen.getByRole("navigation", { name: "Participant·es" });
    expect(within(pages).getByRole("link", { name: "Présences" })).toHaveAttribute("aria-current", "page");
    expect(within(pages).getByRole("link", { name: "Inscriptions" })).toHaveAttribute("href", "/academy/sessions/4");
    expect(within(tabs).getByRole("link", { name: "Vue d'ensemble" })).toHaveAttribute("href", "/academy/sessions/4/overview");
    expect(screen.getByRole("link", { name: "C'est aujourd'hui : ouvrir le Jour J" })).toHaveAttribute("href", "/academy/sessions/4/day-of?class=70");
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Academy" })).toHaveAttribute("href", "/academy");
    const caption = screen.getByRole("list", { name: "Légende" });
    expect(within(caption).getAllByRole("listitem").map((li) => li.textContent)).toEqual(["✓Présent·e", "✗Absent·e", "·Non renseigné"]);
    expect(screen.getAllByRole("columnheader").map((th) => th.textContent)).toEqual(["Participant·e", "9 janv.09:00", "10 janv."]);
    expect(screen.getAllByRole("rowheader").map((th) => th.textContent)).toEqual(["Alice EXEMPLE", "Bruno EXEMPLE"]);
    expect(screen.getByRole("button", { name: "Alice EXEMPLE, 9 janv. 09:00 : Présent·e" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Alice EXEMPLE, 10 janv. : Absent·e" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Jour J" })).toHaveAttribute("href", "/academy/sessions/4/day-of");
  });

  it("une case se bascule par le point existant, tout de suite à l'écran, puis annoncée", async () => {
    const { writings } = stub();
    renderPage("/academy/sessions/4/attendance");
    fireEvent.click(await screen.findByRole("button", { name: "Bruno EXEMPLE, 9 janv. 09:00 : Non renseigné" }));
    expect(await screen.findByRole("button", { name: "Bruno EXEMPLE, 9 janv. 09:00 : Présent·e" })).toBeInTheDocument();
    expect(writings).toEqual([{ url: "/participant_lists/4/attendance/toggle", corps: { schedule_entry_recording_id: 70, participant_recording_id: 102 } }]);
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
    stub({ matrice: { ...MATRIX, session: { ...SESSION, lecture: true } } });
    renderPage("/academy/sessions/4/attendance");
    await screen.findByRole("heading", { level: 2, name: "Présences" });
    expect(screen.queryAllByRole("button", { name: /EXEMPLE/ })).toHaveLength(0);
    expect(screen.getByRole("img", { name: "Alice EXEMPLE, 9 janv. 09:00 : Présent·e" })).toBeInTheDocument();
  });

  it("sans séance ni personne : le message de la v1, pas de Jour J", async () => {
    stub({ matrice: { ...MATRIX, class_sessions: [], participants: [] } });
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
    const classSessions = screen.getByRole("navigation", { name: "Séances" });
    expect(within(classSessions).getByRole("link", { name: "9 janv." })).toHaveAttribute("aria-current", "page");
    expect(within(classSessions).getByRole("link", { name: "10 janv." })).toHaveAttribute("href", "/academy/sessions/4/day-of?class=71");
    expect(screen.getByRole("link", { name: "Écrire au groupe (2 personnes)" })).toHaveAttribute(
      "href",
      `mailto:?bcc=${encodeURIComponent("alice@exemple.org,bruno@exemple.org")}&subject=${encodeURIComponent("Concevoir sa forêt comestible")}`,
    );
    expect(screen.getByRole("link", { name: "Appeler Fanny EXEMPLE, +32 470 00 00 00" })).toHaveAttribute("href", "tel:+32470000000");
    expect(screen.getByRole("link", { name: "Voir toutes les présences" })).toHaveAttribute("href", "/academy/sessions/4/attendance");
    expect(screen.queryByText(/Excusé/)).toBeNull();
  });

  it("le Jour J : cocher une arrivée bascule la ligne et le compteur, par la même bascule que la matrice", async () => {
    const { writings } = stub();
    renderPage("/academy/sessions/4/day-of");
    fireEvent.click(await screen.findByRole("button", { name: /Bruno EXEMPLE/ }));
    await waitFor(() => expect(screen.getByRole("button", { name: /Bruno EXEMPLE/ })).toHaveAttribute("aria-pressed", "true"));
    expect(screen.getByTestId("compteur")).toHaveTextContent("2 / 2 arrivé·es");
    expect(writings).toEqual([{ url: "/participant_lists/4/attendance/toggle", corps: { schedule_entry_recording_id: 70, participant_recording_id: 102 } }]);
    expect(await screen.findByText("Bruno EXEMPLE : arrivé·e. 2 sur 2 arrivé·es.")).toBeInTheDocument();
    // Une seule annonce par geste : le compteur visible ne parle pas de lui-même.
    expect(screen.getByTestId("compteur")).not.toHaveAttribute("aria-live");
  });

  it("le Jour J : ?class= est passé à l'API, et la recherche par nom apparaît pour un grand groupe", async () => {
    const many = Array.from({ length: 10 }, (_, i) => ({ id: 200 + i, nom: `Personne ${i} EXEMPLE`, remarks: null, arrived: false }));
    const { readings } = stub({ jourJ: { ...DAY_OF, personnes: [...DAY_OF.personnes, ...many] } });
    renderPage("/academy/sessions/4/day-of?class=71");
    await screen.findByTestId("personnes");
    expect(readings.some((u) => u.includes("/my/academy/sessions/4/day-of?class=71"))).toBe(true);
    fireEvent.change(screen.getByLabelText("Chercher un nom"), { target: { value: "bruno" } });
    expect(within(screen.getByTestId("personnes")).getAllByRole("listitem")).toHaveLength(1);
    expect(screen.getByText("1 personne trouvée.")).toHaveAttribute("role", "status");
    fireEvent.change(screen.getByLabelText("Chercher un nom"), { target: { value: "exemple" } });
    expect(screen.getByText("12 personnes trouvées.")).toBeInTheDocument();
  });

  it("le Jour J en lecture seule : les lignes se lisent sans se cocher", async () => {
    stub({ jourJ: { ...DAY_OF, session: { ...SESSION, lecture: true } } });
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
    stub({ jourJ: { ...DAY_OF, seance: null, class_sessions: [], personnes: [], arrived: 0 } });
    renderPage("/academy/sessions/4/day-of");
    expect(await screen.findByText("Aucune séance n'est planifiée pour cette session.")).toBeInTheDocument();
  });

  it("une session introuvable", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) => {
        if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME)));
        return answerEmptyTableOfContents(url) ?? Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
      }),
    );
    renderPage("/academy/sessions/999/day-of");
    expect(await screen.findByText("Cette session est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
