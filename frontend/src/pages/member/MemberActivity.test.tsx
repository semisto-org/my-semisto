import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { sendFile } from "../../api/directUpload";
import type { ActivityRecord } from "../../api/memberActivities";
import { waitFocus } from "../../test/waitFor";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { probeRetry, stubRetainedFailure } from "../../test/followUpFailure";

// L'envoi direct (MD5, PUT XHR) a ses propres tests : ici, chaque fichier rend un signed_id.
vi.mock("../../api/directUpload", async (original) => ({
  ...(await original<typeof import("../../api/directUpload")>()),
  sendFile: vi.fn(async (file: File) => `signed-${file.name}`),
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
const body = { notes_html: null, practical: null, album_url: null, album_input: null, documents: [], feedback: null };

const RECORD: ActivityRecord = {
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
    appointment: "RDV 10h · Parking de la gare",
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
    { ...body, id: 1, index: 1, topic: "Les outils", dates: "1 nov. 2026", state: "past", pill: { key: "past", label: "Passée" } },
    {
      ...body,
      id: 2,
      index: 2,
      topic: "Tailler les groseilliers",
      dates: "6 nov. 2026",
      state: "upcoming",
      pill: { key: "next", label: "Prochaine" },
      documents: [doc(2, "Fiche taille")],
    },
    { ...body, id: 3, index: 3, topic: "Session 3", dates: "20 nov. 2026", state: "cancelled", pill: { key: "cancelled", label: "Annulée" } },
  ],
  general_documents: [doc(1, "Programme")],
  documents_empty: false,
  carpooling: null,
  trainer_tools: null,
  participants: [{ name: "Camille Essai", email: "camille@exemple.org", phone: null }],
  whatsapp_url: "https://wa.me/0?text=Bonjour",
  v1_href: "/my/academy/7",
};

type Call = { url: string; method: string; body: unknown };

// Le banc d'un geste : la fiche, puis la réponse à l'écriture (avis, trajet, relais) ; `relue`, la fiche lue après.
function stubReview(record: ActivityRecord, answer: { status: number; json: unknown }, reread?: ActivityRecord) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET") {
        calls.push({ url, method: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        return Promise.resolve(new Response(JSON.stringify(answer.json), { status: answer.status }));
      }
      const read = reread && calls.length > 0 ? reread : record;
      return Promise.resolve(new Response(JSON.stringify({ member_activity: structuredClone(read) }), { status: 200 }));
    }),
  );
  return calls;
}

function stub(answer: Partial<ActivityRecord> | number, code = "not_found") {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (typeof answer === "number") return Promise.resolve(new Response(JSON.stringify({ error: { code } }), { status: answer }));
      return Promise.resolve(new Response(JSON.stringify({ member_activity: structuredClone(answer) }), { status: 200 }));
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
    stub(RECORD);
    renderPage();
    await waitFocus("heading", { level: 1, name: "Taille des petits fruits" });
    expect(screen.getByRole("link", { name: "Mes activités" }).getAttribute("href")).toBe("/member/activities");
    expect(screen.getByRole("progressbar", { name: "1 / 3 sessions passées" }).getAttribute("aria-valuenow")).toBe("33");
    expect(screen.getByTestId("activite-album").getAttribute("href")).toBe("https://photos.exemple.org/album");
    expect(screen.getByTestId("activite-paiement").textContent).toBe("Acompte reçu");
    expect(screen.getByTestId("activite-inscription").textContent).toContain("50,00 € réglés sur 120,00 €");

    const featured = within(screen.getByTestId("activite-vedette"));
    expect(featured.getByRole("heading", { level: 2 }).textContent).toBe("#2 Tailler les groseilliers");
    expect(featured.getByTestId("activite-compte-a-rebours").textContent).toBe("Dans 2 jours");
    expect(featured.getByText("RDV 10h · Parking de la gare")).toBeTruthy();
    // Le titre écrit dans les notes descend sous la section.
    expect(featured.getByRole("heading", { level: 3 }).textContent).toBe("Le plan");
    expect(featured.getByRole("link", { name: "Télécharger Fiche taille" }).getAttribute("href")).toBe("/rails/active_storage/blobs/2/x.txt");

    const practice = screen.getByTestId("activite-pratique");
    expect(practice.textContent).toContain("Ferme du Bois, Rue des Vergers 1, Namur");
    expect(practice.textContent).toContain("Repas bio partagé");
    expect(
      within(practice)
        .getAllByRole("listitem")
        .map((li) => li.textContent),
    ).toEqual(["Ferme du Bois, Rue des Vergers 1, Namur", "Bottes", "Gants"]);

    const rows = screen.getAllByTestId("activite-session");
    expect(rows.map((l) => l.querySelector("summary")?.textContent)).toEqual([
      "1Session 1 : Les outils1 nov. 2026Passée",
      "2Session 2 : Tailler les groseilliers6 nov. 2026Prochaine",
      "3Session 320 nov. 2026Annulée",
    ]);
    // Le sujet de chaque ligne est un titre de niveau 3 ; le libellé de repli ne se répète pas.
    expect(rows.map((l) => l.querySelector("summary h3")?.textContent)).toEqual([
      "Session 1 : Les outils",
      "Session 2 : Tailler les groseilliers",
      "Session 3",
    ]);
    // Repliée, la ligne garde ses documents pour qui la déplie.
    expect(within(rows[1]!).getByRole("link", { name: "Télécharger Fiche taille", hidden: true })).toBeTruthy();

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
    const open = { ...RECORD, sessions: [], featured: { ...RECORD.featured!, state: "past" as const, feedback: { state: "open" as const } } };
    const given = {
      ...open,
      featured: { ...open.featured, feedback: { state: "done" as const, rating: 4, would_recommend: false, comment: "Trop court" } },
    };
    const calls = stubReview(open, { status: 201, json: { member_activity: given, notice: "Merci, ton avis a bien été enregistré." } });
    renderPage();
    const form = await screen.findByTestId("avis-formulaire");
    const send = within(form).getByRole("button", { name: "Envoyer mon avis" });
    fireEvent.click(send);
    const alert = await within(form).findByRole("alert");
    expect(alert.textContent).toBe("Donne une note de 1 à 5.");
    const star1 = within(form).getByRole("radio", { name: "1 étoile" });
    expect(document.activeElement).toBe(star1);
    for (const r of within(within(form).getByRole("group", { name: "Note globale" })).getAllByRole("radio")) {
      expect(r.getAttribute("aria-invalid")).toBe("true");
      expect(r.getAttribute("aria-describedby")).toBe(alert.id);
    }
    fireEvent.click(within(within(form).getByRole("group", { name: "Note globale" })).getByRole("radio", { name: "4 étoiles" }));
    fireEvent.click(send);
    const alert2 = await within(form).findByRole("alert");
    expect(alert2.textContent).toBe("Dis-nous si tu recommanderais cette session.");
    expect(document.activeElement).toBe(within(form).getByRole("radio", { name: "Oui" }));
    expect(within(form).getByRole("radio", { name: "Non" }).getAttribute("aria-describedby")).toBe(alert2.id);
    expect(within(form).getByRole("radio", { name: "4 étoiles" }).hasAttribute("aria-invalid")).toBe(false);
    fireEvent.click(within(within(form).getByRole("group", { name: "Recommanderais-tu cette session ?" })).getByRole("radio", { name: "Non" }));
    fireEvent.change(within(form).getByLabelText("Un commentaire ? (facultatif)"), { target: { value: "Trop court" } });
    expect(calls).toHaveLength(0);
    fireEvent.click(send);

    const thanks = await screen.findByTestId("avis-donne");
    await waitFor(() => expect(document.activeElement).toBe(thanks));
    expect(calls).toEqual([
      {
        url: expect.stringMatching(/\/my\/activities\/7\/sessions\/2\/feedback$/),
        method: "POST",
        body: { rating: 4, would_recommend: false, comment: "Trop court" },
      },
    ]);
    expect(within(thanks).getByRole("img", { name: "4 sur 5" })).toBeTruthy();
    expect(thanks.textContent).toContain("Ne recommande pas");
    expect(thanks.textContent).toContain("« Trop court »");
    await waitFor(() => expect(within(thanks).getByRole("status").textContent).toBe("Merci, ton avis a bien été enregistré."));
    expect(screen.queryByTestId("avis-formulaire")).toBeNull();
  });

  it("mon avis : un refus du serveur se dit avec sa phrase", async () => {
    const open = { ...RECORD, sessions: [], featured: { ...RECORD.featured!, state: "past" as const, feedback: { state: "open" as const } } };
    stubReview(open, { status: 422, json: { error: { code: "future_session", message: "Cette session n'a pas encore eu lieu." } } });
    renderPage();
    const form = await screen.findByTestId("avis-formulaire");
    fireEvent.click(within(form).getByRole("radio", { name: "5 étoiles" }));
    fireEvent.click(within(form).getByRole("radio", { name: "Oui" }));
    fireEvent.click(within(form).getByRole("button", { name: "Envoyer mon avis" }));
    expect((await within(form).findByRole("alert")).textContent).toBe("Cette session n'a pas encore eu lieu.");
  });

  it("mon avis : déjà donné ailleurs (409), la fiche relue montre l'avis rendu et dit pourquoi", async () => {
    const open = { ...RECORD, sessions: [], featured: { ...RECORD.featured!, state: "past" as const, feedback: { state: "open" as const } } };
    const given = { ...open, featured: { ...open.featured, feedback: { state: "done" as const, rating: 3, would_recommend: true, comment: null } } };
    stubReview(open, { status: 409, json: { error: { code: "duplicate", message: "Tu as déjà laissé un avis pour cette session." } } }, given);
    renderPage();
    const form = await screen.findByTestId("avis-formulaire");
    fireEvent.click(within(form).getByRole("radio", { name: "5 étoiles" }));
    fireEvent.click(within(form).getByRole("radio", { name: "Oui" }));
    fireEvent.click(within(form).getByRole("button", { name: "Envoyer mon avis" }));
    const thanks = await screen.findByTestId("avis-donne");
    await waitFor(() => expect(document.activeElement).toBe(thanks));
    expect(within(thanks).getByRole("img", { name: "3 sur 5" })).toBeTruthy();
    await waitFor(() => expect(within(thanks).getByRole("status").textContent).toBe("Tu as déjà laissé un avis pour cette session."));
    expect(screen.queryByTestId("avis-formulaire")).toBeNull();
  });

  const CARPOOL: NonNullable<ActivityRecord["carpooling"]> = {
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
    const before = { ...RECORD, carpooling: CARPOOL };
    const after = {
      ...before,
      carpooling: {
        ...CARPOOL,
        mine: { ...CARPOOL.mine, place: "Liège (4000), France", status: CARPOOL.options[2]!, city: "Liège", postal_code: "4000", country: "FR" },
      },
    };
    const calls = stubReview(before, { status: 200, json: { member_activity: after, notice: "Ton trajet a été mis à jour." } });
    renderPage();
    const section = await screen.findByTestId("activite-covoiturage");
    expect(within(section).getByRole("heading", { level: 2, name: "Covoiturage" })).toBeTruthy();
    expect(section.id).toBe("covoiturage");
    expect(within(section).getByTestId("covoiturage-lieu").textContent).toBe("Non renseigné");
    const edit = within(section).getByRole("button", { name: "Modifier mon trajet" });
    expect(edit.getAttribute("aria-expanded")).toBe("false");
    fireEvent.click(edit);
    expect(edit.getAttribute("aria-expanded")).toBe("true");
    const form = within(section).getByRole("form", { name: "Mon trajet" });
    fireEvent.change(within(form).getByLabelText("Ville de départ"), { target: { value: "Liège" } });
    fireEvent.change(within(form).getByLabelText("Code postal"), { target: { value: "4000" } });
    fireEvent.change(within(form).getByLabelText("Pays"), { target: { value: "FR" } });
    fireEvent.click(within(within(form).getByRole("group", { name: "Ma situation" })).getByRole("radio", { name: "Je cherche un covoiturage" }));
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));

    await waitFor(() => expect(within(section).getByTestId("covoiturage-lieu").textContent).toBe("Liège (4000), France"));
    expect(calls).toEqual([
      {
        url: expect.stringMatching(/\/my\/activities\/7\/carpooling$/),
        method: "PATCH",
        body: { carpooling: "seeking", departure_city: "Liège", departure_postal_code: "4000", departure_country: "FR" },
      },
    ]);
    expect(within(section).queryByRole("form", { name: "Mon trajet" })).toBeNull();
    expect(document.activeElement).toBe(edit);
    expect(within(section).getByTestId("covoiturage-statut").textContent).toBe("Je cherche un covoiturage");
    await waitFor(() => expect(within(section).getByTestId("covoiturage-annonce").textContent).toBe("Ton trajet a été mis à jour."));
  });

  it("le covoiturage : les listes anonymisées et le relais par e-mail", async () => {
    const calls = stubReview({ ...RECORD, carpooling: CARPOOL }, { status: 202, json: { notice: "Message envoyé" } });
    renderPage();
    const section = await screen.findByTestId("activite-covoiturage");
    const drivers = within(section).getByTestId("covoiturage-conducteurs");
    expect(within(drivers).getByRole("heading", { level: 3, name: "Conducteur disponible (1)" })).toBeTruthy();
    const searchers = within(section).getByTestId("covoiturage-chercheurs");
    expect(searchers.textContent).toContain("Sacha");
    expect(within(searchers).queryByRole("button")).toBeNull();

    const contacter = within(drivers).getByRole("button", { name: "Contacter Dominique" });
    expect(contacter.className).toContain("min-h-11");
    fireEvent.click(contacter);
    const form = within(drivers).getByRole("form", { name: "Message à Dominique" });
    fireEvent.click(within(form).getByRole("button", { name: "Envoyer" }));
    const alert = await within(form).findByRole("alert");
    expect(alert.textContent).toBe("Écris un message avant d'envoyer.");
    const zone = within(form).getByLabelText("Ton message à Dominique");
    expect(document.activeElement).toBe(zone);
    expect(zone.getAttribute("aria-invalid")).toBe("true");
    expect(zone.getAttribute("aria-describedby")?.split(" ")).toContain(alert.id);
    expect(calls).toHaveLength(0);
    fireEvent.change(within(form).getByLabelText("Ton message à Dominique"), { target: { value: "Je passe par Namur" } });
    fireEvent.click(within(form).getByRole("button", { name: "Envoyer" }));

    await waitFor(() => expect(within(section).getByTestId("covoiturage-annonce").textContent).toBe("Message envoyé"));
    expect(calls).toEqual([
      { url: expect.stringMatching(/\/my\/activities\/7\/carpooling\/contact$/), method: "POST", body: { participant_id: 41, message: "Je passe par Namur" } },
    ]);
    expect(within(drivers).queryByRole("form")).toBeNull();
    expect(document.activeElement).toBe(contacter);
  });

  it("le covoiturage : un refus du serveur se dit ; en prise d'identité, aucun geste", async () => {
    stubReview({ ...RECORD, carpooling: CARPOOL }, { status: 422, json: { error: { code: "invalid_country", message: "Choisis un pays de la liste." } } });
    renderPage();
    const section = await screen.findByTestId("activite-covoiturage");
    fireEvent.click(within(section).getByRole("button", { name: "Modifier mon trajet" }));
    const form = within(section).getByRole("form", { name: "Mon trajet" });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    expect((await within(form).findByRole("alert")).textContent).toBe("Choisis un pays de la liste.");
    cleanup();

    const reading = {
      ...CARPOOL,
      can_act: false,
      drivers: { ...CARPOOL.drivers, riders: CARPOOL.drivers.riders.map((r) => ({ ...r, contactable: false })) },
    };
    stub({ ...RECORD, carpooling: reading });
    renderPage();
    const read = await screen.findByTestId("activite-covoiturage");
    expect(within(read).queryByRole("button")).toBeNull();
    expect(within(read).getByTestId("covoiturage-lieu").textContent).toBe("Non renseigné");
  });

  it("le relais : un refus de cadence se dit en clair, sans mettre le message en erreur", async () => {
    stubReview(
      { ...RECORD, carpooling: CARPOOL },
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
    stub({ ...RECORD, carpooling: { ...CARPOOL, drivers: { ...CARPOOL.drivers, riders: [] }, seekers: { ...CARPOOL.seekers, riders: [] } } });
    renderPage();
    expect((await screen.findByTestId("covoiturage-vide")).textContent).toBe("Aucun autre participant n'a encore renseigné ses infos de covoiturage.");
  });

  // Un formateur qui lit la fiche sans y être inscrit : dépôt, retrait, album.
  const TRAINER: ActivityRecord = {
    ...RECORD,
    registration: null,
    participants: null,
    trainer_tools: {
      max_bytes: 1024,
      sessions: [
        { id: 1, label: "Les outils · 1 nov. 2026" },
        { id: 2, label: "Tailler les groseilliers · 6 nov. 2026" },
      ],
    },
    featured: { ...RECORD.featured!, album_input: "" },
    sessions: RECORD.sessions.map((s) => ({ ...s, album_input: s.id === 1 ? "https://photos.exemple.org/un" : "" })),
  };

  it("le formateur dépose des documents : la limite d'abord, puis l'envoi et l'annonce", async () => {
    const calls = stubReview(TRAINER, { status: 201, json: { count: 1, notice: "1 document ajouté." } });
    renderPage();
    const upload = await screen.findByTestId("formateur-depot");
    expect(within(upload).getByRole("heading", { level: 3, name: "Ajouter un document" })).toBeTruthy();
    const files = within(upload).getByLabelText("Fichier(s)");
    fireEvent.click(within(upload).getByRole("button", { name: "Envoyer" }));
    expect((await within(upload).findByRole("alert")).textContent).toBe("Choisis au moins un fichier.");
    expect(document.activeElement).toBe(files);
    expect(files.getAttribute("aria-invalid")).toBe("true");

    fireEvent.change(files, { target: { files: [new File(["x".repeat(2048)], "gros.pdf", { type: "application/pdf" })] } });
    fireEvent.click(within(upload).getByRole("button", { name: "Envoyer" }));
    expect((await within(upload).findByRole("alert")).textContent).toBe("Le fichier « gros.pdf » dépasse la limite de 1 Ko.");
    expect(calls).toHaveLength(0);

    fireEvent.change(files, { target: { files: [new File(["x"], "programme.pdf", { type: "application/pdf" })] } });
    fireEvent.change(within(upload).getByLabelText("Rattacher à"), { target: { value: "2" } });
    fireEvent.change(within(upload).getByLabelText("Nom"), { target: { value: "Programme" } });
    fireEvent.click(within(upload).getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(screen.getByTestId("formateur-annonce").textContent).toBe("1 document ajouté."));
    expect(calls).toEqual([
      {
        url: expect.stringMatching(/\/my\/activities\/7\/documents$/),
        method: "POST",
        body: { files: ["signed-programme.pdf"], session_id: "2", name: "Programme" },
      },
    ]);
    expect((within(upload).getByLabelText("Nom") as HTMLInputElement).value).toBe("");
    // Réservé comme document de formation : la borne de 200 Mo de la v1, et ce fichier-là seulement.
    expect(vi.mocked(sendFile).mock.calls.at(-1)?.[1]).toMatchObject({ hubId: null, usage: "training_document" });
  });

  it("le formateur d'une activité sans document le lit aussi, au-dessus du dépôt, comme en v1", async () => {
    stub({
      ...TRAINER,
      general_documents: [],
      documents_empty: true,
      featured: { ...TRAINER.featured!, documents: [] },
      sessions: TRAINER.sessions.map((s) => ({ ...s, documents: [] })),
    });
    renderPage();
    const empty = await screen.findByTestId("activite-sans-documents");
    expect(empty.textContent).toBe("Aucun document disponible pour le moment.");
    expect(empty.compareDocumentPosition(screen.getByTestId("formateur-depot")) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it("le formateur retire un document après confirmation ; le focus rejoint le dépôt", async () => {
    const without = { ...TRAINER, general_documents: [] };
    const calls = stubReview(TRAINER, { status: 200, json: { notice: "Document supprimé." } }, without);
    renderPage();
    const general = await screen.findByTestId("activite-documents-generaux");
    fireEvent.click(within(general).getByRole("button", { name: "Supprimer Programme", hidden: true }));
    const confirmation = within(general).getByTestId("formateur-retrait");
    expect(confirmation.textContent).toContain("Supprimer « Programme » ?");
    fireEvent.click(within(confirmation).getByRole("button", { name: "Annuler", hidden: true }));
    expect(calls).toHaveLength(0);
    fireEvent.click(within(general).getByRole("button", { name: "Supprimer Programme", hidden: true }));
    fireEvent.click(within(within(general).getByTestId("formateur-retrait")).getByRole("button", { name: "Supprimer", hidden: true }));
    await waitFor(() => expect(screen.getByTestId("formateur-annonce").textContent).toBe("Document supprimé."));
    expect(calls).toEqual([{ url: expect.stringMatching(/\/my\/activities\/7\/documents\/1$/), method: "DELETE", body: null }]);
    await waitFor(() => expect(screen.queryByTestId("activite-documents-generaux")).toBeNull());
    expect(document.activeElement).toBe(screen.getByRole("heading", { name: "Ajouter un document" }));
  });

  it("le formateur pose l'album d'une session ; un lien refusé se dit sur le champ", async () => {
    const calls = stubReview(TRAINER, { status: 422, json: { error: { code: "invalid_album", message: "Lien d'album invalide." } } });
    renderPage();
    const featured = await screen.findByTestId("activite-vedette");
    const add = within(featured).getByRole("button", { name: "Ajouter l'album photo" });
    fireEvent.click(add);
    expect(add.getAttribute("aria-expanded")).toBe("true");
    const form = within(featured).getByRole("form", { name: "Album photo de la session" });
    const field = within(form).getByLabelText("Lien de l'album");
    fireEvent.change(field, { target: { value: "pas un lien" } });
    fireEvent.click(within(form).getByRole("button", { name: "Valider" }));
    const alert = await within(form).findByRole("alert");
    expect(alert.textContent).toBe("Lien d'album invalide.");
    expect(document.activeElement).toBe(field);
    expect(field.getAttribute("aria-invalid")).toBe("true");
    expect(field.getAttribute("aria-describedby")?.split(" ")).toContain(alert.id);
    expect(calls).toEqual([
      { url: expect.stringMatching(/\/my\/activities\/7\/sessions\/2\/album$/), method: "PATCH", body: { photo_album_url: "pas un lien" } },
    ]);
    fireEvent.keyDown(field, { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toBe(add));
    expect(within(featured).queryByRole("form")).toBeNull();
    expect(screen.getByRole("heading", { level: 2, name: "Documents" })).toBeTruthy();
    // Une session qui a déjà son album se modifie.
    const timeline = screen.getByTestId("activite-frise");
    expect(within(timeline).getByRole("button", { name: "Modifier l'album photo", hidden: true })).toBeTruthy();
  });

  it("le formateur : l'album enregistré se dit, le formulaire se referme", async () => {
    stubReview(TRAINER, { status: 200, json: { notice: "Album photo mis à jour." } });
    renderPage();
    const featured = await screen.findByTestId("activite-vedette");
    fireEvent.click(within(featured).getByRole("button", { name: "Ajouter l'album photo" }));
    fireEvent.change(within(featured).getByLabelText("Lien de l'album"), { target: { value: "https://photos.exemple.org/deux" } });
    fireEvent.click(within(featured).getByRole("button", { name: "Valider" }));
    await waitFor(() => expect(screen.getByTestId("formateur-annonce").textContent).toBe("Album photo mis à jour."));
    expect(within(featured).queryByRole("form")).toBeNull();
  });

  it("sans session, sans document, sans inscription : rien que l'essentiel", async () => {
    stub({
      ...RECORD,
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
    await waitFocus("heading", { level: 1, name: "Page introuvable" });
    expect(screen.getByRole("link", { name: "Retour à l'accueil" }).className).toContain("min-h-11");
  });

  it("un échec garde « Réessayer » monté pendant le nouvel essai, et le focus dessus", async () => {
    const { relacher } = stubRetainedFailure(ME);
    renderPage();
    await probeRetry({ alerte: "Impossible de charger cette activité.", chargement: "Chargement de l'activité…", relacher });
  });

  it("le déroulement, jour par jour, une fois partagé par l'équipe", async () => {
    stub({ ...RECORD, program: { days: [{ date: "2027-03-15", items: [{ id: 1, starts: "08:30", ends: null, title: "Accueil", details_html: "<p>Café</p>", facilitators: ["Ada Exemple"] }] }] } });
    renderPage();
    expect(await screen.findByTestId("activity-program")).toHaveTextContent("Lundi 15 mars8h30Accueil avec Ada ExempleCafé");
  });
});
