import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { EspaceExperience, SessionExperience } from "../../api/memberExperience";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
    espace_membre: true,
    espace_experience: true,
  },
};

const ESPACE: EspaceExperience = {
  subtitle: "Tes activités Semisto Experience : tes inscrits, tes documents et tes messages aux participants.",
  sections: [
    {
      key: "upcoming",
      label: "À venir",
      sessions: [
        {
          id: 7,
          name: "Greffer ses fruitiers",
          cancelled: null,
          date: "Samedi 13 mars 2027, 09:30 – 15:30",
          place: "Ferme du Bois",
          registered: "1 inscrit · minimum 3, maximum 12",
          href: "/app/member/experience/7",
        },
      ],
    },
  ],
  pending_label: "Propositions en attente",
  pending: [{ id: 3, title: "Tailler en été", date: "10 avril 2027", status: "en cours d'examen" }],
  empty: null,
  propose: [{ label: "Proposer une activité sur une autre date", href: "https://exemple.org/experience/jeton" }],
};

const SESSION: SessionExperience = {
  id: 7,
  name: "Greffer ses fruitiers",
  subtitle: "Samedi 13 mars 2027, 09:30 – 15:30 · Ferme du Bois",
  cancelled_notice: null,
  registrants: {
    title: "Inscrits",
    gauge: "1 inscrit · minimum 3, maximum 12",
    below_min: "Encore 2 inscriptions pour atteindre le minimum.",
    people: [{ relay_id: 5, name: "Lou INSCRITE", messages: "2 messages", replied: null, write: "Écrire", href: "/app/member/experience/7/messages/5" }],
    none: "Personne n'est encore inscrit.",
    privacy: "Tu vois les noms des inscrits, pas leurs coordonnées.",
  },
  after: {
    title: "Après l'activité",
    body: "Coche les présences et encode tes frais.",
    links: [
      { key: "attendance", label: "Présences", href: "/app/member/experience/7/attendance" },
      { key: "expenses", label: "Frais", href: "/app/member/experience/7/expenses" },
    ],
  },
  documents: { title: "Documents", body: "Dépose tes supports.", label: "Ouvrir la page de l'activité", href: "/app/member/trainer/7" },
  profitability: {
    title: "Rentabilité de ta session",
    hint: "À 60,00 € par participant.",
    headers: { revenue: "Recette hors TVA", costs: "Frais", share: "Ta part" },
    rows: [
      { key: "now", label: "Aujourd'hui, 1 inscrit", revenue: "49,59 €", costs: "-0,00 €", share: "34,71 €" },
      { key: "min", label: "Au minimum, 3 inscrits", revenue: "148,76 €", costs: "-0,00 €", share: "104,13 €" },
    ],
    note: "Une estimation.",
  },
  statement: null,
  feedbacks: {
    title: "L'avis des participants",
    summary: "1 avis · 4,0 / 5 · 100 % recommandent",
    max: 5,
    items: [{ id: 1, rating: 4, comment: "Très clair" }],
    privacy: "Anonymes.",
  },
  email: {
    title: "Écrire aux inscrits",
    hint: "Chaque inscrit reçoit ton email.",
    subject_label: "Objet",
    body_label: "Message",
    send_label: "Envoyer à 1 inscrit",
    confirm: "Envoyer cet email à tous les inscrits ?",
    can_send: true,
    history_title: "Emails envoyés",
    history: [],
  },
};

type Appel = { url: string; method: string; body: unknown };

function stubFetch(lire: (url: string) => { status: number; json: unknown }, ecrire?: { status: number; json: unknown }) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET") {
        appels.push({ url, method: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        return Promise.resolve(new Response(JSON.stringify(ecrire?.json ?? {}), { status: ecrire?.status ?? 200 }));
      }
      const r = lire(url);
      return Promise.resolve(new Response(JSON.stringify(r.json), { status: r.status }));
    }),
  );
  return appels;
}

function renderAt(chemin: string) {
  const router = createMemoryRouter(routes, { initialEntries: [chemin] });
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

describe("Semisto Experience", () => {
  it("mes activités, mes propositions, le lien pour proposer ; une carte ouvre l'activité ; l'entrée du menu", async () => {
    stubFetch(() => ({ status: 200, json: { experience: ESPACE } }));
    const router = renderAt("/member/experience");
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Semisto Experience"));
    const carte = await screen.findByTestId("experience-carte");
    expect(carte.getAttribute("href")).toBe("/member/experience/7");
    expect(within(carte).getByTestId("experience-inscrits").textContent).toBe("1 inscrit · minimum 3, maximum 12");
    expect(within(screen.getByTestId("experience-pending")).getByText("Tailler en été")).toBeTruthy();
    expect(screen.getByRole("link", { name: "Proposer une activité sur une autre date" }).getAttribute("href")).toBe("https://exemple.org/experience/jeton");
    expect(screen.getAllByRole("link", { name: "Semisto Experience" }).map((l) => l.getAttribute("href"))).toContain("/member/experience");
    fireEvent.click(carte);
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/experience/7"));
  });

  it("qui n'est pas formateur·rice Experience est renvoyé·e vers « Mes activités »", async () => {
    stubFetch(() => ({ status: 404, json: { error: { code: "not_a_trainer" } } }));
    renderAt("/member/experience");
    expect(
      within(await screen.findByTestId("experience-aucune"))
        .getByRole("link", { name: "Mes activités" })
        .getAttribute("href"),
    ).toBe("/member/activities");
  });
});

describe("Une activité Semisto Experience", () => {
  it("les inscrit·es par leur nom, la jauge, les liens, la rentabilité, les avis", async () => {
    stubFetch(() => ({ status: 200, json: { experience_session: SESSION } }));
    renderAt("/member/experience/7");
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Greffer ses fruitiers"));
    const inscrit = screen.getByTestId("experience-inscrit");
    const lien = within(inscrit).getByRole("link");
    expect(lien.textContent).toBe("Lou INSCRITE · 2 messagesÉcrire à Lou INSCRITE");
    expect(lien.getAttribute("href")).toBe("/member/experience/7/messages/5");
    expect(screen.getByTestId("experience-sous-minimum").textContent).toBe("Encore 2 inscriptions pour atteindre le minimum.");
    expect(screen.getByRole("link", { name: "Présences" }).getAttribute("href")).toBe("/member/experience/7/attendance");
    expect(screen.getByRole("link", { name: "Frais" }).getAttribute("href")).toBe("/member/experience/7/expenses");
    expect(screen.getByRole("link", { name: "Ouvrir la page de l'activité" }).getAttribute("href")).toBe("/member/trainer/7");
    // La zone qui défile se nomme et se joint au clavier.
    const defilable = screen.getByRole("region", { name: "Tableau de rentabilité, défilable" });
    expect(defilable).toBeTruthy();
    const table = within(defilable).getByRole("table");
    expect(within(table).getByRole("rowheader", { name: "Aujourd'hui, 1 inscrit" })).toBeTruthy();
    expect(
      within(table)
        .getAllByRole("columnheader")
        .map((c) => c.textContent),
    ).toEqual(["Recette hors TVA", "Frais", "Ta part"]);
    expect(screen.getByTestId("experience-un-avis").textContent).toContain("4 sur 5");
    expect(screen.queryByTestId("experience-decompte")).toBeNull();
  });

  it("l'e-mail groupé : l'objet est exigé, puis une confirmation dans la page, l'envoi et l'annonce", async () => {
    const relue = {
      ...SESSION,
      email: { ...SESSION.email, history: [{ id: 1, subject: "Infos pratiques", meta: "8 oct. · 1 destinataire", body: "Bottes." }] },
    };
    const appels = stubFetch(() => ({ status: 200, json: { experience_session: SESSION } }), {
      status: 201,
      json: { experience_session: relue, notice: "Email envoyé à 1 inscrit, avec copie à formations@semisto.org." },
    });
    renderAt("/member/experience/7");
    const bloc = await screen.findByTestId("experience-email");
    const objet = within(bloc).getByLabelText("Objet");
    fireEvent.click(within(bloc).getByRole("button", { name: "Envoyer à 1 inscrit" }));
    expect((await within(bloc).findByRole("alert")).textContent).toBe("Écris un objet.");
    expect(document.activeElement).toBe(objet);
    expect(objet.getAttribute("aria-invalid")).toBe("true");
    // Les deux champs sont vides, la phrase ne parle que de l'objet : lui seul la porte.
    const erreurId = within(bloc).getByRole("alert").id;
    expect(objet.getAttribute("aria-describedby")).toBe(erreurId);
    expect(within(bloc).getByLabelText("Message").getAttribute("aria-describedby")).toBeNull();
    expect(appels).toHaveLength(0);

    fireEvent.change(objet, { target: { value: "Infos pratiques" } });
    fireEvent.change(within(bloc).getByLabelText("Message"), { target: { value: "Bottes." } });
    fireEvent.click(within(bloc).getByRole("button", { name: "Envoyer à 1 inscrit" }));
    const confirmation = await screen.findByTestId("experience-email-confirmation");
    expect(confirmation.textContent).toContain("Envoyer cet email à tous les inscrits ?");
    expect(appels).toHaveLength(0);
    fireEvent.click(within(confirmation).getByRole("button", { name: "Envoyer à 1 inscrit" }));
    await waitFor(() => expect(screen.getByTestId("experience-annonce").textContent).toBe("Email envoyé à 1 inscrit, avec copie à formations@semisto.org."));
    expect(appels).toEqual([
      { url: expect.stringMatching(/\/my\/experience\/7\/email$/), method: "POST", body: { subject: "Infos pratiques", body: "Bottes." } },
    ]);
    expect(within(screen.getByTestId("experience-historique")).getByText("Infos pratiques")).toBeTruthy();
    expect((within(bloc).getByLabelText("Objet") as HTMLInputElement).value).toBe("");
    // Le bouton n'a jamais été désactivé pendant l'envoi : le focus lui revient, pas au corps de la page.
    await waitFor(() => expect(document.activeElement).toBe(within(bloc).getByRole("button", { name: "Envoyer à 1 inscrit" })));
  });

  it("un refus du serveur se dit avec sa phrase, sur le champ nommé", async () => {
    stubFetch(() => ({ status: 200, json: { experience_session: SESSION } }), {
      status: 422,
      json: { error: { code: "invalid_email", message: "Objet doit être rempli(e)", fields: ["subject"] } },
    });
    renderAt("/member/experience/7");
    const bloc = await screen.findByTestId("experience-email");
    fireEvent.change(within(bloc).getByLabelText("Objet"), { target: { value: " x " } });
    fireEvent.change(within(bloc).getByLabelText("Message"), { target: { value: "y" } });
    fireEvent.click(within(bloc).getByRole("button", { name: "Envoyer à 1 inscrit" }));
    fireEvent.click(within(await screen.findByTestId("experience-email-confirmation")).getByRole("button", { name: "Envoyer à 1 inscrit" }));
    expect((await within(bloc).findByRole("alert")).textContent).toBe("Objet doit être rempli(e)");
    await waitFor(() => expect(document.activeElement).toBe(within(bloc).getByLabelText("Objet")));
  });

  it("le jour venu, mon décompte et ma facture ; une activité qui n'est pas la mienne est introuvable", async () => {
    stubFetch(() => ({
      status: 200,
      json: {
        experience_session: {
          ...SESSION,
          profitability: null,
          statement: {
            title: "Mon décompte",
            status: "estimation, la coordination le clôturera",
            no_rule: null,
            figures: [
              { key: "revenue", label: "Recette hors TVA", amount: "148,76 €" },
              { key: "invoice", label: "À facturer par le ou la formateur·rice (part + frais)", amount: "74,38 €" },
            ],
            footnote: null,
            invoice: { key: "invoice", title: "Ta facture : 74,38 €", lines: ["Au nom de Julien, BE01."], hint: "Envoie ta facture." },
          },
        },
      },
    }));
    renderAt("/member/experience/7");
    const decompte = await screen.findByTestId("experience-decompte");
    expect(within(decompte).getByTestId("decompte-invoice").textContent).toContain("74,38 €");
    expect(within(decompte).getByTestId("decompte-facture-invoice").textContent).toContain("Au nom de Julien, BE01.");
    expect(screen.queryByTestId("experience-rentabilite")).toBeNull();
    cleanup();
    vi.unstubAllGlobals();

    stubFetch(() => ({ status: 404, json: { error: { code: "not_found" } } }));
    renderAt("/member/experience/99");
    expect(await screen.findByRole("heading", { level: 1, name: /introuvable/i })).toBeTruthy();
  });
});
