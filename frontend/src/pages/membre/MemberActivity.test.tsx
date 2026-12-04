import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FicheActivite } from "../../api/memberActivities";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { eprouverReessayer, stubEchecRetenu } from "../../test/echecRelance";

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
const corps = { notes_html: null, practical: null, album_url: null, documents: [], feedback: null };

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
  participants: [{ name: "Camille Essai", email: "camille@exemple.org", phone: null }],
  whatsapp_url: "https://wa.me/0?text=Bonjour",
  v1_href: "/my/academy/7",
};

type Appel = { url: string; method: string; body: unknown };

// Le banc d'un geste : la fiche, puis la réponse au POST de l'avis.
function stubAvis(fiche: FicheActivite, reponse: { status: number; json: unknown }, relue?: FicheActivite) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method === "POST") {
        appels.push({ url, method: "POST", body: JSON.parse(String(init.body)) });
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
    expect(screen.getByRole("link", { name: "← Retour aux activités" }).getAttribute("href")).toBe("/member/activities");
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

    expect(screen.getByTestId("activite-v1").getAttribute("href")).toBe("/my/academy/7");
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
    renderPage();
    expect((await screen.findByTestId("activite-sans-documents")).textContent).toBe("Aucun document disponible pour le moment.");
    expect(screen.queryByTestId("activite-vedette")).toBeNull();
    expect(screen.queryByTestId("activite-frise")).toBeNull();
    expect(screen.queryByTestId("activite-inscription")).toBeNull();
    expect(screen.queryByTestId("activite-participants")).toBeNull();
    expect(screen.queryByRole("progressbar")).toBeNull();
  });

  it("une activité que j'anime sans y être inscrit·e s'ouvre dans l'Espace formateur, comme en v1", async () => {
    const remplace = vi.fn();
    vi.stubGlobal("location", { ...window.location, replace: remplace });
    stub({ id: 7, trainer_space: "/my/trainer/7" });
    renderPage();
    await waitFor(() => expect(remplace).toHaveBeenCalledWith("/my/trainer/7"));
    expect(screen.getByTestId("activite-formateur").textContent).toBe("Ouverture de ton Espace formateur…");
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
});
