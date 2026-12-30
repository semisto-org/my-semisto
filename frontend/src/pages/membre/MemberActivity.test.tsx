import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { envoyerFichier } from "../../api/envoiDirect";
import type { FicheActivite } from "../../api/memberActivities";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { eprouverReessayer, stubEchecRetenu } from "../../test/echecRelance";

// L'envoi direct (MD5, PUT XHR) a ses propres tests : ici, chaque fichier rend un signed_id.
vi.mock("../../api/envoiDirect", async (original) => ({
  ...(await original<typeof import("../../api/envoiDirect")>()),
  envoyerFichier: vi.fn(async (file: File) => `signed-${file.name}`),
}));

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
  },
};

const doc = (id: number, name: string) => ({ id, name, meta: "Texte · 1 Ko", date: "4 nov. 2026", download_url: `/rails/active_storage/blobs/${id}/x.txt` });
const corps = { notes_html: null, practical: null, album_url: null, album_input: null, documents: [], feedback: null };

const FICHE: FicheActivite = {
  id: 7,
  trainer_space: null,
  name: "Taille des petits fruits",
  eyebrow: "Semisto Academy",
  album_url: "https://photos.exemple.org/album",
  progress: { label: "1 / 3 sessions passées", percent: 33 },
  registration: { state: "partial", label: "Acompte reçu", amounts: "50,00 € réglés sur 120,00 €" },
  featured: {
    id: 2,
    feedback: null,
    state: "upcoming",
    eyebrow: "Prochaine session",
    countdown: "Dans 2 jours",
    heading: "#2 Tailler les groseilliers",
    dates: "vendredi 6 novembre 2026",
    rdv: "RDV 10h · Parking de la gare",
    notes_html: "<h1>Le plan</h1><p>On taille <strong>ensemble</strong>.</p>",
    practical: {
      locations: [{ name: "Ferme du Bois", address: "Rue des Vergers 1, Namur" }],
      meals_html: "<p>Repas bio partagé</p>",
      accommodation_html: null,
      packing: ["Bottes", "Gants"],
    },
    album_url: null,
    album_input: null,
    documents: [doc(2, "Fiche taille")],
  },
  sessions: [
    { ...corps, id: 1, index: 1, topic: "Les outils", dates: "1 nov. 2026", state: "past", pill: { key: "past", label: "Passée" } },
    {
      ...corps,
      id: 2,
      index: 2,
      topic: "Tailler les groseilliers",
      dates: "6 nov. 2026",
      state: "upcoming",
      pill: { key: "next", label: "Prochaine" },
      documents: [doc(2, "Fiche taille")],
    },
    { ...corps, id: 3, index: 3, topic: "Session 3", dates: "20 nov. 2026", state: "cancelled", pill: { key: "cancelled", label: "Annulée" } },
  ],
  general_documents: [doc(1, "Programme")],
  documents_empty: false,
  carpooling: null,
  trainer_tools: null,
  participants: [{ name: "Camille Essai", email: "camille@exemple.org", phone: null }],
  whatsapp_url: "https://wa.me/0?text=Bonjour",
  v1_href: "/my/academy/7",
};

type Appel = { url: string; method: string; body: unknown };

// Le banc d'un geste : la fiche, puis la réponse à l'écriture (avis, trajet, relais) ; `relue`, la fiche lue après.
function stubAvis(fiche: FicheActivite, reponse: { status: number; json: unknown }, relue?: FicheActivite) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET") {
        appels.push({ url, method: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        return Promise.resolve(new Response(JSON.stringify(reponse.json), { status: reponse.status }));
      }
      const lue = relue && appels.length > 0 ? relue : fiche;
      return Promise.resolve(new Response(JSON.stringify({ member_activity: structuredClone(lue) }), { status: 200 }));
    }),
  );
  return appels;
}

function stub(reponse: Partial<FicheActivite> | number, code = "not_found") {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (typeof reponse === "number") return Promise.resolve(new Response(JSON.stringify({ error: { code } }), { status: reponse }));
      return Promise.resolve(new Response(JSON.stringify({ member_activity: structuredClone(reponse) }), { status: 200 }));
    }),
  );
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/member/activities/7"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("La fiche d'une activité", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'en-tête, l'inscription, la session vedette et ses infos pratiques, la frise, les documents, les participants", async () => {
    stub(FICHE);
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Taille des petits fruits" });
    expect(screen.getByRole("link", { name: "Mes activités" }).getAttribute("href")).toBe("/member/activities");
    expect(screen.getByRole("progressbar", { name: "1 / 3 sessions passées" }).getAttribute("aria-valuenow")).toBe("33");
    expect(screen.getByTestId("activite-album").getAttribute("href")).toBe("https://photos.exemple.org/album");
    expect(screen.getByTestId("activite-paiement").textContent).toBe("Acompte reçu");
    expect(screen.getByTestId("activite-inscription").textContent).toContain("50,00 € réglés sur 120,00 €");

    const vedette = within(screen.getByTestId("activite-vedette"));
    expect(vedette.getByRole("heading", { level: 2 }).textContent).toBe("#2 Tailler les groseilliers");
    expect(vedette.getByTestId("activite-compte-a-rebours").textContent).toBe("Dans 2 jours");
    expect(vedette.getByText("RDV 10h · Parking de la gare")).toBeTruthy();
    // Le titre écrit dans les notes descend sous la section.
    expect(vedette.getByRole("heading", { level: 3 }).textContent).toBe("Le plan");
    expect(vedette.getByRole("link", { name: "Télécharger Fiche taille" }).getAttribute("href")).toBe("/rails/active_storage/blobs/2/x.txt");

    const pratique = screen.getByTestId("activite-pratique");
    expect(pratique.textContent).toContain("Ferme du Bois, Rue des Vergers 1, Namur");
    expect(pratique.textContent).toContain("Repas bio partagé");
    expect(
      within(pratique)
        .getAllByRole("listitem")
        .map((li) => li.textContent),
    ).toEqual(["Ferme du Bois, Rue des Vergers 1, Namur", "Bottes", "Gants"]);

    const lignes = screen.getAllByTestId("activite-session");
    expect(lignes.map((l) => l.querySelector("summary")?.textContent)).toEqual([
      "1Session 1 : Les outils1 nov. 2026Passée",
      "2Session 2 : Tailler les groseilliers6 nov. 2026Prochaine",
      "3Session 320 nov. 2026Annulée",
    ]);
    // Le sujet de chaque ligne est un titre de niveau 3 ; le libellé de repli ne se répète pas.
    expect(lignes.map((l) => l.querySelector("summary h3")?.textContent)).toEqual([
      "Session 1 : Les outils",
      "Session 2 : Tailler les groseilliers",
      "Session 3",
    ]);
    // Repliée, la ligne garde ses documents pour qui la déplie.
    expect(within(lignes[1]!).getByRole("link", { name: "Télécharger Fiche taille", hidden: true })).toBeTruthy();

    expect(within(screen.getByTestId("activite-documents-generaux")).getByText("Programme")).toBeTruthy();
    expect(screen.queryByTestId("activite-sans-documents")).toBeNull();
    const participant = screen.getByTestId("activite-participant");
    expect(within(participant).getByRole("link", { name: "camille@exemple.org" }).getAttribute("href")).toBe("mailto:camille@exemple.org");
    expect(participant.textContent).toContain("Téléphone non renseigné");
    // Des cibles de 44 px sur téléphone.
    expect(within(participant).getByRole("link", { name: "camille@exemple.org" }).className).toContain("min-h-11");

    // Tous les gestes de la fiche sont portés : plus de renvoi vers la fiche v1.
    expect(screen.queryByTestId("activite-v1")).toBeNull();
    expect(document.body.textContent).not.toMatch(/formation/i);
  });

  it("mon avis : la note et la recommandation sont requises, l'envoi, puis l'avis rendu prend le focus", async () => {
    const ouverte = { ...FICHE, sessions: [], featured: { ...FICHE.featured!, state: "past" as const, feedback: { state: "open" as const } } };
    const donne = {
      ...ouverte,
      featured: { ...ouverte.featured, feedback: { state: "done" as const, rating: 4, would_recommend: false, comment: "Trop court" } },
    };
    const appels = stubAvis(ouverte, { status: 201, json: { member_activity: donne, notice: "Merci, ton avis a bien été enregistré." } });
    renderPage();
    const form = await screen.findByTestId("avis-formulaire");
    const envoyer = within(form).getByRole("button", { name: "Envoyer mon avis" });
    fireEvent.click(envoyer);
    const alerte = await within(form).findByRole("alert");
    expect(alerte.textContent).toBe("Donne une note de 1 à 5.");
    const etoile1 = within(form).getByRole("radio", { name: "1 étoile" });
    expect(document.activeElement).toBe(etoile1);
    for (const r of within(within(form).getByRole("group", { name: "Note globale" })).getAllByRole("radio")) {
      expect(r.getAttribute("aria-invalid")).toBe("true");
      expect(r.getAttribute("aria-describedby")).toBe(alerte.id);
    }
    fireEvent.click(within(within(form).getByRole("group", { name: "Note globale" })).getByRole("radio", { name: "4 étoiles" }));
    fireEvent.click(envoyer);
    const alerte2 = await within(form).findByRole("alert");
    expect(alerte2.textContent).toBe("Dis-nous si tu recommanderais cette session.");
    expect(document.activeElement).toBe(within(form).getByRole("radio", { name: "Oui" }));
    expect(within(form).getByRole("radio", { name: "Non" }).getAttribute("aria-describedby")).toBe(alerte2.id);
    expect(within(form).getByRole("radio", { name: "4 étoiles" }).hasAttribute("aria-invalid")).toBe(false);
    fireEvent.click(within(within(form).getByRole("group", { name: "Recommanderais-tu cette session ?" })).getByRole("radio", { name: "Non" }));
    fireEvent.change(within(form).getByLabelText("Un commentaire ? (facultatif)"), { target: { value: "Trop court" } });
    expect(appels).toHaveLength(0);
    fireEvent.click(envoyer);

    const merci = await screen.findByTestId("avis-donne");
    await waitFor(() => expect(document.activeElement).toBe(merci));
    expect(appels).toEqual([
      {
        url: expect.stringMatching(/\/my\/activities\/7\/sessions\/2\/feedback$/),
        method: "POST",
        body: { rating: 4, would_recommend: false, comment: "Trop court" },
      },
    ]);
    expect(within(merci).getByRole("img", { name: "4 sur 5" })).toBeTruthy();
    expect(merci.textContent).toContain("Ne recommande pas");
    expect(merci.textContent).toContain("« Trop court »");
    await waitFor(() => expect(within(merci).getByRole("status").textContent).toBe("Merci, ton avis a bien été enregistré."));
    expect(screen.queryByTestId("avis-formulaire")).toBeNull();
  });

  it("mon avis : un refus du serveur se dit avec sa phrase", async () => {
    const ouverte = { ...FICHE, sessions: [], featured: { ...FICHE.featured!, state: "past" as const, feedback: { state: "open" as const } } };
    stubAvis(ouverte, { status: 422, json: { error: { code: "future_session", message: "Cette session n'a pas encore eu lieu." } } });
    renderPage();
    const form = await screen.findByTestId("avis-formulaire");
    fireEvent.click(within(form).getByRole("radio", { name: "5 étoiles" }));
    fireEvent.click(within(form).getByRole("radio", { name: "Oui" }));
    fireEvent.click(within(form).getByRole("button", { name: "Envoyer mon avis" }));
    expect((await within(form).findByRole("alert")).textContent).toBe("Cette session n'a pas encore eu lieu.");
  });

  it("mon avis : déjà donné ailleurs (409), la fiche relue montre l'avis rendu et dit pourquoi", async () => {
    const ouverte = { ...FICHE, sessions: [], featured: { ...FICHE.featured!, state: "past" as const, feedback: { state: "open" as const } } };
    const donne = { ...ouverte, featured: { ...ouverte.featured, feedback: { state: "done" as const, rating: 3, would_recommend: true, comment: null } } };
    stubAvis(ouverte, { status: 409, json: { error: { code: "duplicate", message: "Tu as déjà laissé un avis pour cette session." } } }, donne);
    renderPage();
    const form = await screen.findByTestId("avis-formulaire");
    fireEvent.click(within(form).getByRole("radio", { name: "5 étoiles" }));
    fireEvent.click(within(form).getByRole("radio", { name: "Oui" }));
    fireEvent.click(within(form).getByRole("button", { name: "Envoyer mon avis" }));
    const merci = await screen.findByTestId("avis-donne");
    await waitFor(() => expect(document.activeElement).toBe(merci));
    expect(within(merci).getByRole("img", { name: "3 sur 5" })).toBeTruthy();
    await waitFor(() => expect(within(merci).getByRole("status").textContent).toBe("Tu as déjà laissé un avis pour cette session."));
    expect(screen.queryByTestId("avis-formulaire")).toBeNull();
  });

  const COVOIT: NonNullable<FicheActivite["carpooling"]> = {
    can_act: true,
    mine: { place: "Non renseigné", status: { key: "none", label: "Pas de covoiturage", color: "#a89f92" }, city: "", postal_code: "", country: "BE" },
    options: [
      { key: "none", label: "Pas de covoiturage", color: "#a89f92" },
      { key: "offering", label: "Je peux prendre des passagers", color: "#2D6A4F" },
      { key: "seeking", label: "Je cherche un covoiturage", color: "#EF9B0D" },
    ],
    countries: [
      { code: "BE", label: "Belgique" },
      { code: "FR", label: "France" },
    ],
    drivers: { title: "Conducteur disponible (1)", riders: [{ id: 41, first_name: "Dominique", place: "Namur", contactable: true }] },
    seekers: { title: "Cherche un covoiturage (1)", riders: [{ id: 42, first_name: "Sacha", place: "Non renseigné", contactable: false }] },
  };

  it("le covoiturage : mon trajet se modifie, la fiche relue revient, le focus rentre sur « Modifier »", async () => {
    const avant = { ...FICHE, carpooling: COVOIT };
    const apres = {
      ...avant,
      carpooling: {
        ...COVOIT,
        mine: { ...COVOIT.mine, place: "Liège (4000), France", status: COVOIT.options[2]!, city: "Liège", postal_code: "4000", country: "FR" },
      },
    };
    const appels = stubAvis(avant, { status: 200, json: { member_activity: apres, notice: "Ton trajet a été mis à jour." } });
    renderPage();
    const section = await screen.findByTestId("activite-covoiturage");
    expect(within(section).getByRole("heading", { level: 2, name: "Covoiturage" })).toBeTruthy();
    expect(section.id).toBe("covoiturage");
    expect(within(section).getByTestId("covoiturage-lieu").textContent).toBe("Non renseigné");
    const modifier = within(section).getByRole("button", { name: "Modifier mon trajet" });
    expect(modifier.getAttribute("aria-expanded")).toBe("false");
    fireEvent.click(modifier);
    expect(modifier.getAttribute("aria-expanded")).toBe("true");
    const form = within(section).getByRole("form", { name: "Mon trajet" });
    fireEvent.change(within(form).getByLabelText("Ville de départ"), { target: { value: "Liège" } });
    fireEvent.change(within(form).getByLabelText("Code postal"), { target: { value: "4000" } });
    fireEvent.change(within(form).getByLabelText("Pays"), { target: { value: "FR" } });
    fireEvent.click(within(within(form).getByRole("group", { name: "Ma situation" })).getByRole("radio", { name: "Je cherche un covoiturage" }));
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));

    await waitFor(() => expect(within(section).getByTestId("covoiturage-lieu").textContent).toBe("Liège (4000), France"));
    expect(appels).toEqual([
      {
        url: expect.stringMatching(/\/my\/activities\/7\/carpooling$/),
        method: "PATCH",
        body: { carpooling: "seeking", departure_city: "Liège", departure_postal_code: "4000", departure_country: "FR" },
      },
    ]);
    expect(within(section).queryByRole("form", { name: "Mon trajet" })).toBeNull();
    expect(document.activeElement).toBe(modifier);
    expect(within(section).getByTestId("covoiturage-statut").textContent).toBe("Je cherche un covoiturage");
    await waitFor(() => expect(within(section).getByTestId("covoiturage-annonce").textContent).toBe("Ton trajet a été mis à jour."));
  });

  it("le covoiturage : les listes anonymisées et le relais par e-mail", async () => {
    const appels = stubAvis({ ...FICHE, carpooling: COVOIT }, { status: 202, json: { notice: "Message envoyé" } });
    renderPage();
    const section = await screen.findByTestId("activite-covoiturage");
    const conducteurs = within(section).getByTestId("covoiturage-conducteurs");
    expect(within(conducteurs).getByRole("heading", { level: 3, name: "Conducteur disponible (1)" })).toBeTruthy();
    const chercheurs = within(section).getByTestId("covoiturage-chercheurs");
    expect(chercheurs.textContent).toContain("Sacha");
    expect(within(chercheurs).queryByRole("button")).toBeNull();

    const contacter = within(conducteurs).getByRole("button", { name: "Contacter Dominique" });
    expect(contacter.className).toContain("min-h-11");
    fireEvent.click(contacter);
    const form = within(conducteurs).getByRole("form", { name: "Message à Dominique" });
    fireEvent.click(within(form).getByRole("button", { name: "Envoyer" }));
    const alerte = await within(form).findByRole("alert");
    expect(alerte.textContent).toBe("Écris un message avant d'envoyer.");
    const zone = within(form).getByLabelText("Ton message à Dominique");
    expect(document.activeElement).toBe(zone);
    expect(zone.getAttribute("aria-invalid")).toBe("true");
    expect(zone.getAttribute("aria-describedby")?.split(" ")).toContain(alerte.id);
    expect(appels).toHaveLength(0);
    fireEvent.change(within(form).getByLabelText("Ton message à Dominique"), { target: { value: "Je passe par Namur" } });
    fireEvent.click(within(form).getByRole("button", { name: "Envoyer" }));

    await waitFor(() => expect(within(section).getByTestId("covoiturage-annonce").textContent).toBe("Message envoyé"));
    expect(appels).toEqual([
      { url: expect.stringMatching(/\/my\/activities\/7\/carpooling\/contact$/), method: "POST", body: { participant_id: 41, message: "Je passe par Namur" } },
    ]);
    expect(within(conducteurs).queryByRole("form")).toBeNull();
    expect(document.activeElement).toBe(contacter);
  });

  it("le covoiturage : un refus du serveur se dit ; en prise d'identité, aucun geste", async () => {
    stubAvis({ ...FICHE, carpooling: COVOIT }, { status: 422, json: { error: { code: "invalid_country", message: "Choisis un pays de la liste." } } });
    renderPage();
    const section = await screen.findByTestId("activite-covoiturage");
    fireEvent.click(within(section).getByRole("button", { name: "Modifier mon trajet" }));
    const form = within(section).getByRole("form", { name: "Mon trajet" });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    expect((await within(form).findByRole("alert")).textContent).toBe("Choisis un pays de la liste.");
    cleanup();

    const lecture = {
      ...COVOIT,
      can_act: false,
      drivers: { ...COVOIT.drivers, riders: COVOIT.drivers.riders.map((r) => ({ ...r, contactable: false })) },
    };
    stub({ ...FICHE, carpooling: lecture });
    renderPage();
    const lue = await screen.findByTestId("activite-covoiturage");
    expect(within(lue).queryByRole("button")).toBeNull();
    expect(within(lue).getByTestId("covoiturage-lieu").textContent).toBe("Non renseigné");
  });

  it("le relais : un refus de cadence se dit en clair, sans mettre le message en erreur", async () => {
    stubAvis(
      { ...FICHE, carpooling: COVOIT },
      { status: 429, json: { error: { code: "rate_limited", message: "Trop de demandes en peu de temps (plafond anti-abus), rien n'est parti." } } },
    );
    renderPage();
    const section = await screen.findByTestId("activite-covoiturage");
    fireEvent.click(within(section).getByRole("button", { name: "Contacter Dominique" }));
    const form = within(section).getByRole("form", { name: "Message à Dominique" });
    const zone = within(form).getByLabelText("Ton message à Dominique");
    fireEvent.change(zone, { target: { value: "Bonjour" } });
    fireEvent.click(within(form).getByRole("button", { name: "Envoyer" }));
    expect((await within(form).findByRole("alert")).textContent).toBe("Trop de demandes en peu de temps (plafond anti-abus), rien n'est parti.");
    expect(zone.hasAttribute("aria-invalid")).toBe(false);
  });

  it("le covoiturage : personne d'autre encore", async () => {
    stub({ ...FICHE, carpooling: { ...COVOIT, drivers: { ...COVOIT.drivers, riders: [] }, seekers: { ...COVOIT.seekers, riders: [] } } });
    renderPage();
    expect((await screen.findByTestId("covoiturage-vide")).textContent).toBe("Aucun autre participant n'a encore renseigné ses infos de covoiturage.");
  });

  // Un formateur qui lit la fiche sans y être inscrit : dépôt, retrait, album.
  const FORMATEUR: FicheActivite = {
    ...FICHE,
    registration: null,
    participants: null,
    trainer_tools: {
      max_bytes: 1024,
      sessions: [
        { id: 1, label: "Les outils · 1 nov. 2026" },
        { id: 2, label: "Tailler les groseilliers · 6 nov. 2026" },
      ],
    },
    featured: { ...FICHE.featured!, album_input: "" },
    sessions: FICHE.sessions.map((s) => ({ ...s, album_input: s.id === 1 ? "https://photos.exemple.org/un" : "" })),
  };

  it("le formateur dépose des documents : la limite d'abord, puis l'envoi et l'annonce", async () => {
    const appels = stubAvis(FORMATEUR, { status: 201, json: { count: 1, notice: "1 document ajouté." } });
    renderPage();
    const depot = await screen.findByTestId("formateur-depot");
    expect(within(depot).getByRole("heading", { level: 3, name: "Ajouter un document" })).toBeTruthy();
    const fichiers = within(depot).getByLabelText("Fichier(s)");
    fireEvent.click(within(depot).getByRole("button", { name: "Envoyer" }));
    expect((await within(depot).findByRole("alert")).textContent).toBe("Choisis au moins un fichier.");
    expect(document.activeElement).toBe(fichiers);
    expect(fichiers.getAttribute("aria-invalid")).toBe("true");

    fireEvent.change(fichiers, { target: { files: [new File(["x".repeat(2048)], "gros.pdf", { type: "application/pdf" })] } });
    fireEvent.click(within(depot).getByRole("button", { name: "Envoyer" }));
    expect((await within(depot).findByRole("alert")).textContent).toBe("Le fichier « gros.pdf » dépasse la limite de 1 Ko.");
    expect(appels).toHaveLength(0);

    fireEvent.change(fichiers, { target: { files: [new File(["x"], "programme.pdf", { type: "application/pdf" })] } });
    fireEvent.change(within(depot).getByLabelText("Rattacher à"), { target: { value: "2" } });
    fireEvent.change(within(depot).getByLabelText("Nom"), { target: { value: "Programme" } });
    fireEvent.click(within(depot).getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(screen.getByTestId("formateur-annonce").textContent).toBe("1 document ajouté."));
    expect(appels).toEqual([
      {
        url: expect.stringMatching(/\/my\/activities\/7\/documents$/),
        method: "POST",
        body: { files: ["signed-programme.pdf"], session_id: "2", name: "Programme" },
      },
    ]);
    expect((within(depot).getByLabelText("Nom") as HTMLInputElement).value).toBe("");
    // Réservé comme document de formation : la borne de 200 Mo de la v1, et ce fichier-là seulement.
    expect(vi.mocked(envoyerFichier).mock.calls.at(-1)?.[1]).toMatchObject({ hubId: null, usage: "training_document" });
  });

  it("le formateur d'une activité sans document le lit aussi, au-dessus du dépôt, comme en v1", async () => {
    stub({
      ...FORMATEUR,
      general_documents: [],
      documents_empty: true,
      featured: { ...FORMATEUR.featured!, documents: [] },
      sessions: FORMATEUR.sessions.map((s) => ({ ...s, documents: [] })),
    });
    renderPage();
    const vide = await screen.findByTestId("activite-sans-documents");
    expect(vide.textContent).toBe("Aucun document disponible pour le moment.");
    expect(vide.compareDocumentPosition(screen.getByTestId("formateur-depot")) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it("le formateur retire un document après confirmation ; le focus rejoint le dépôt", async () => {
    const sans = { ...FORMATEUR, general_documents: [] };
    const appels = stubAvis(FORMATEUR, { status: 200, json: { notice: "Document supprimé." } }, sans);
    renderPage();
    const generaux = await screen.findByTestId("activite-documents-generaux");
    fireEvent.click(within(generaux).getByRole("button", { name: "Supprimer Programme", hidden: true }));
    const confirmation = within(generaux).getByTestId("formateur-retrait");
    expect(confirmation.textContent).toContain("Supprimer « Programme » ?");
    fireEvent.click(within(confirmation).getByRole("button", { name: "Annuler", hidden: true }));
    expect(appels).toHaveLength(0);
    fireEvent.click(within(generaux).getByRole("button", { name: "Supprimer Programme", hidden: true }));
    fireEvent.click(within(within(generaux).getByTestId("formateur-retrait")).getByRole("button", { name: "Supprimer", hidden: true }));
    await waitFor(() => expect(screen.getByTestId("formateur-annonce").textContent).toBe("Document supprimé."));
    expect(appels).toEqual([{ url: expect.stringMatching(/\/my\/activities\/7\/documents\/1$/), method: "DELETE", body: null }]);
    await waitFor(() => expect(screen.queryByTestId("activite-documents-generaux")).toBeNull());
    expect(document.activeElement).toBe(screen.getByRole("heading", { name: "Ajouter un document" }));
  });

  it("le formateur pose l'album d'une session ; un lien refusé se dit sur le champ", async () => {
    const appels = stubAvis(FORMATEUR, { status: 422, json: { error: { code: "invalid_album", message: "Lien d'album invalide." } } });
    renderPage();
    const vedette = await screen.findByTestId("activite-vedette");
    const ajouter = within(vedette).getByRole("button", { name: "Ajouter l'album photo" });
    fireEvent.click(ajouter);
    expect(ajouter.getAttribute("aria-expanded")).toBe("true");
    const form = within(vedette).getByRole("form", { name: "Album photo de la session" });
    const champ = within(form).getByLabelText("Lien de l'album");
    fireEvent.change(champ, { target: { value: "pas un lien" } });
    fireEvent.click(within(form).getByRole("button", { name: "Valider" }));
    const alerte = await within(form).findByRole("alert");
    expect(alerte.textContent).toBe("Lien d'album invalide.");
    expect(document.activeElement).toBe(champ);
    expect(champ.getAttribute("aria-invalid")).toBe("true");
    expect(champ.getAttribute("aria-describedby")?.split(" ")).toContain(alerte.id);
    expect(appels).toEqual([
      { url: expect.stringMatching(/\/my\/activities\/7\/sessions\/2\/album$/), method: "PATCH", body: { photo_album_url: "pas un lien" } },
    ]);
    fireEvent.keyDown(champ, { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toBe(ajouter));
    expect(within(vedette).queryByRole("form")).toBeNull();
    expect(screen.getByRole("heading", { level: 2, name: "Documents" })).toBeTruthy();
    // Une session qui a déjà son album se modifie.
    const frise = screen.getByTestId("activite-frise");
    expect(within(frise).getByRole("button", { name: "Modifier l'album photo", hidden: true })).toBeTruthy();
  });

  it("le formateur : l'album enregistré se dit, le formulaire se referme", async () => {
    stubAvis(FORMATEUR, { status: 200, json: { notice: "Album photo mis à jour." } });
    renderPage();
    const vedette = await screen.findByTestId("activite-vedette");
    fireEvent.click(within(vedette).getByRole("button", { name: "Ajouter l'album photo" }));
    fireEvent.change(within(vedette).getByLabelText("Lien de l'album"), { target: { value: "https://photos.exemple.org/deux" } });
    fireEvent.click(within(vedette).getByRole("button", { name: "Valider" }));
    await waitFor(() => expect(screen.getByTestId("formateur-annonce").textContent).toBe("Album photo mis à jour."));
    expect(within(vedette).queryByRole("form")).toBeNull();
  });

  it("sans session, sans document, sans inscription : rien que l'essentiel", async () => {
    stub({
      ...FICHE,
      progress: null,
      registration: null,
      featured: null,
      sessions: [],
      general_documents: [],
      documents_empty: true,
      participants: null,
      album_url: null,
    });
    // carpooling: null (non inscrit·e, ou activité passée) : pas de section.
    renderPage();
    expect((await screen.findByTestId("activite-sans-documents")).textContent).toBe("Aucun document disponible pour le moment.");
    expect(screen.queryByTestId("activite-vedette")).toBeNull();
    expect(screen.queryByTestId("activite-frise")).toBeNull();
    expect(screen.queryByTestId("activite-inscription")).toBeNull();
    expect(screen.queryByTestId("activite-participants")).toBeNull();
    expect(screen.queryByTestId("activite-covoiturage")).toBeNull();
    expect(screen.queryByTestId("formateur-depot")).toBeNull();
    expect(screen.queryByRole("button", { name: /album photo/ })).toBeNull();
    expect(screen.queryByRole("progressbar")).toBeNull();
  });

  it("une activité que j'anime sans y être inscrit·e s'ouvre dans l'Espace formateur, comme en v1", async () => {
    stub({ id: 7, trainer_space: "/app/member/trainer/7" });
    const router = renderPage();
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/trainer/7"));
    expect(router.state.historyAction).toBe("REPLACE");
  });

  it("une activité qui ne m'est pas accessible est introuvable", async () => {
    stub(404);
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Page introuvable" });
    expect(screen.getByRole("link", { name: "Retour à l'accueil" }).className).toContain("min-h-11");
  });

  it("un échec garde « Réessayer » monté pendant le nouvel essai, et le focus dessus", async () => {
    const { relacher } = stubEchecRetenu(ME);
    renderPage();
    await eprouverReessayer({ alerte: "Impossible de charger cette activité.", chargement: "Chargement de l'activité…", relacher });
  });

  it("le déroulement, jour par jour, une fois partagé par l'équipe", async () => {
    stub({ ...FICHE, program: { days: [{ date: "2027-03-15", items: [{ id: 1, starts: "08:30", ends: null, title: "Accueil", details_html: "<p>Café</p>", facilitators: ["Ada Exemple"] }] }] } });
    renderPage();
    expect(await screen.findByTestId("activity-program")).toHaveTextContent("Lundi 15 mars8h30Accueil avec Ada ExempleCafé");
  });
});
