import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { MonBrouillon } from "../api/myDrafts";
import { attendreFocus } from "../test/attentes";
import { renderPage } from "../test/hubSettings";
import { repondreSommaireVide } from "../test/sommaireVide";

const HUBS = [
  { id: 1, name: "Semisto Wallonie" },
  { id: 3, name: "Semisto Catalunya" },
];

const brouillon = (id: number, title: string | null, extra: Partial<MonBrouillon> = {}): MonBrouillon => ({
  id,
  kind: "message",
  title,
  extrait: null,
  hub_id: 1,
  publish_at: null,
  scheduled: false,
  updated_at: "2026-12-01T10:00:00Z",
  shared: false,
  share_url: null,
  destination: { project_id: 7, project: "Forêt comestible d'Erpent", place: "Tableau de messages" },
  v2: true,
  url: `/projets/7/messages/nouveau?tableau=72&brouillon=${id}`,
  ...extra,
});

type Appel = { url: string; method: string; hub?: string };

function stub(brouillons: MonBrouillon[], { hubs = HUBS, refus = false, disparu = 0 } = {}) {
  const appels: Appel[] = [];
  let liste = [...brouillons];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      appels.push({ url, method, hub: headers["X-Hub-Id"] });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url === "/api/v1/my/drafts") return ok({ my_drafts: { hubs, brouillons: liste } });
      const suppr = url.match(/^\/api\/v1\/drafts\/(\d+)$/);
      if (suppr && method === "DELETE") {
        const id = Number(suppr[1]);
        if (id === disparu) {
          liste = liste.filter((b) => b.id !== id);
          return ok({ error: { code: "not_found" } }, 404);
        }
        if (refus) return ok({ error: { code: "internal" } }, 500);
        liste = liste.filter((b) => b.id !== id);
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      const pub = url.match(/^\/api\/v1\/drafts\/(\d+)\/publish$/);
      if (pub && method === "POST") {
        const id = Number(pub[1]);
        if (id === disparu) return ok({ error: { code: "destination_gone" } }, 422);
        liste = liste.filter((b) => b.id !== id);
        return ok({ recording: { id: 900 } }, 201);
      }
      const part = url.match(/^\/api\/v1\/drafts\/(\d+)\/share$/);
      if (part && method === "POST") {
        const id = Number(part[1]);
        const chemin = `/app/brouillons/partage/jeton${id}?hub=1`;
        liste = liste.map((b) => (b.id === id ? { ...b, shared: true, share_url: chemin } : b));
        return ok({ url: `http://localhost${chemin}` });
      }
      const deprog = url.match(/^\/api\/v1\/drafts\/(\d+)\/unschedule$/);
      if (deprog && method === "POST") {
        const id = Number(deprog[1]);
        liste = liste.map((b) => (b.id === id ? { ...b, scheduled: false, publish_at: null } : b));
        return ok({ id });
      }
      return ok({});
    }),
  );
  return appels;
}

describe("Mes brouillons", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("chaque brouillon se rouvre dans le composeur v2 de son genre, sinon dans la v1 ; le hub se dit quand il y en a plusieurs", async () => {
    stub([
      brouillon(5, "Compte rendu", { extrait: "Première version" }),
      brouillon(6, null, {
        kind: "document",
        hub_id: 3,
        destination: { project_id: 8, project: "Verger", place: "Docs & fichiers" },
        url: "/projets/8/documents/nouveau?dossier=100&brouillon=6",
      }),
      brouillon(7, "Ancien", { v2: false, destination: null, url: "/ouvrir/brouillon/7" }),
    ]);
    renderPage("/brouillons");
    const liste = await screen.findByTestId("brouillons-liste");
    const cr = within(liste).getByRole("link", { name: /^Compte rendu/ });
    expect(cr).toHaveAttribute("href", "/projets/7/messages/nouveau?tableau=72&brouillon=5");
    expect(cr).toHaveTextContent("Message");
    expect(cr).toHaveTextContent("Forêt comestible d'Erpent › Tableau de messages");
    expect(cr).toHaveTextContent("Première version");
    const doc = within(liste).getByRole("link", { name: /^Document sans titre/ });
    expect(doc).toHaveAttribute("href", "/projets/8/documents/nouveau?dossier=100&brouillon=6");
    expect(doc).toHaveTextContent("Semisto Catalunya");
    const ancien = within(liste).getByRole("link", { name: /^Ancien/ });
    expect(ancien).toHaveAttribute("href", "/ouvrir/brouillon/7");
    expect(ancien).toHaveTextContent("Destination disparue");
    expect(ancien).toHaveTextContent("(ancienne version)");
    await attendreFocus("heading", { level: 1, name: "Mes brouillons" });
  });

  it("un seul hub : pas de pastille de hub ; aucun brouillon : l'écran le dit", async () => {
    stub([brouillon(5, "Compte rendu")], { hubs: [HUBS[0]!] });
    renderPage("/brouillons");
    const lien = await screen.findByRole("link", { name: /^Compte rendu/ });
    expect(lien).not.toHaveTextContent("Semisto Wallonie");
    cleanup();
    vi.unstubAllGlobals();
    stub([]);
    renderPage("/brouillons");
    expect(await screen.findByTestId("brouillons-vide")).toBeInTheDocument();
  });

  it("la liste se filtre en tapant, sans accents", async () => {
    stub([brouillon(5, "Compte rendu"), brouillon(6, "Récolte"), brouillon(7, "Réunion")]);
    renderPage("/brouillons");
    const filtre = await screen.findByLabelText("Chercher dans mes brouillons");
    fireEvent.change(filtre, { target: { value: "re" } });
    expect(within(screen.getByTestId("brouillons-liste")).getAllByRole("listitem")).toHaveLength(3);
    fireEvent.change(filtre, { target: { value: "recolte" } });
    expect(within(screen.getByTestId("brouillons-liste")).getAllByRole("listitem")).toHaveLength(1);
    expect(filtre).toHaveAccessibleDescription("1 brouillon sur 3");
    fireEvent.change(filtre, { target: { value: "xyz" } });
    expect(screen.getByText("Aucun brouillon ne correspond à « xyz ».")).toBeInTheDocument();
  });

  it("supprimer demande confirmation, l'annonce et pose le focus sur le voisin ; Annuler rend le focus au bouton", async () => {
    const appels = stub([brouillon(5, "Compte rendu", { hub_id: 3 }), brouillon(6, "Récolte")]);
    renderPage("/brouillons");
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer « Compte rendu »" }));
    const groupe = await screen.findByTestId("confirmer-supprimer-brouillon");
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    await attendreFocus("button", { name: "Supprimer « Compte rendu »" });

    fireEvent.click(screen.getByRole("button", { name: "Supprimer « Compte rendu »" }));
    fireEvent.click(within(await screen.findByTestId("confirmer-supprimer-brouillon")).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(screen.getByTestId("brouillons-annonce")).toHaveTextContent("« Compte rendu » est supprimé."));
    await attendreFocus("link", { name: /^Récolte/ });
    expect(appels.filter((a) => a.method !== "GET")).toEqual([{ url: "/api/v1/drafts/5", method: "DELETE", hub: "3" }]);
  });

  it("une suppression qui échoue le dit et garde le brouillon ; un brouillon disparu s'efface, focus jamais sur la page", async () => {
    stub([brouillon(5, "Compte rendu")], { refus: true });
    renderPage("/brouillons");
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer « Compte rendu »" }));
    fireEvent.click(within(await screen.findByTestId("confirmer-supprimer-brouillon")).getByRole("button", { name: "Supprimer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Le brouillon n'a pas pu être supprimé.");
    expect(screen.getByRole("link", { name: /^Compte rendu/ })).toBeInTheDocument();
    await attendreFocus("button", { name: "Supprimer « Compte rendu »" });
    cleanup();
    vi.unstubAllGlobals();

    stub([brouillon(5, "Compte rendu"), brouillon(6, "Récolte")], { disparu: 5 });
    renderPage("/brouillons");
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer « Compte rendu »" }));
    fireEvent.click(within(await screen.findByTestId("confirmer-supprimer-brouillon")).getByRole("button", { name: "Supprimer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ce brouillon n'existe plus.");
    await waitFor(() => expect(screen.queryByRole("link", { name: /^Compte rendu/ })).toBeNull());
    await attendreFocus("link", { name: /^Récolte/ });
    expect(document.activeElement).not.toBe(document.body);
  });

  it("un brouillon programmé dit quand il partira, et se déprogramme : il reste un brouillon", async () => {
    const appels = stub([brouillon(5, "Compte rendu", { scheduled: true, publish_at: "2026-12-10T08:00:00Z" })]);
    renderPage("/brouillons");
    expect(await screen.findByText(/Publication programmée le jeudi 10 décembre à 09:00/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Ne plus programmer « Compte rendu »" }));
    await waitFor(() => expect(screen.getByTestId("brouillons-annonce")).toHaveTextContent("n'est plus programmé. Il reste dans tes brouillons."));
    await waitFor(() => expect(screen.queryByText(/Publication programmée/)).toBeNull());
    await attendreFocus("link", { name: /^Compte rendu/ });
    expect(appels.filter((a) => a.method !== "GET")).toEqual([{ url: "/api/v1/drafts/5/unschedule", method: "POST", hub: "1" }]);
  });

  it("publier d'un geste, comme en v1 : annoncé, la ligne s'en va, le focus passe au voisin ; un refus se dit sur place", async () => {
    const appels = stub([brouillon(5, "Compte rendu", { hub_id: 3 }), brouillon(6, "Récolte"), brouillon(7, "Sans lieu", { destination: null, v2: false, url: "/ouvrir/brouillon/7" })], { disparu: 6 });
    renderPage("/brouillons");
    expect(await screen.findByRole("button", { name: "Publier « Compte rendu »" })).toBeInTheDocument();
    // Sans destination, il se publie depuis la v1 (qui en demande une).
    expect(screen.queryByRole("button", { name: "Publier « Sans lieu »" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Publier « Compte rendu »" }));
    await waitFor(() => expect(screen.getByTestId("brouillons-annonce")).toHaveTextContent("« Compte rendu » est publié."));
    await attendreFocus("link", { name: /^Récolte/ });
    expect(appels.filter((a) => a.method !== "GET")).toEqual([{ url: "/api/v1/drafts/5/publish", method: "POST", hub: "3" }]);

    fireEvent.click(screen.getByRole("button", { name: "Publier « Récolte »" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Sa destination ne t'est plus accessible");
    await attendreFocus("button", { name: "Publier « Récolte »" });
  });

  it("« Partager pour relecture » crée le lien dans le hub du brouillon, le copie, puis redonne le même", async () => {
    const ecrit = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: ecrit }, configurable: true });
    const appels = stub([brouillon(5, "Compte rendu", { hub_id: 3 })]);
    renderPage("/brouillons");
    fireEvent.click(await screen.findByRole("button", { name: "Partager pour relecture « Compte rendu »" }));
    await waitFor(() => expect(ecrit).toHaveBeenCalledWith(`${window.location.origin}/app/brouillons/partage/jeton5?hub=1`));
    expect(appels.find((a) => a.url === "/api/v1/drafts/5/share")).toMatchObject({ method: "POST", hub: "3" });
    expect(await screen.findByTestId("brouillon-lien")).toHaveTextContent("/app/brouillons/partage/jeton5?hub=1");
    // Le lien existe : le bouton le recopie sans rappeler le serveur.
    fireEvent.click(await screen.findByRole("button", { name: "Copier le lien de relecture de « Compte rendu »" }));
    await waitFor(() => expect(ecrit).toHaveBeenCalledTimes(2));
    expect(appels.filter((a) => a.url === "/api/v1/drafts/5/share")).toHaveLength(1);
    await attendreFocus("button", { name: "Copier le lien de relecture de « Compte rendu »" });
  });

  it("« Nouveau brouillon » (sans destination) mène encore à la v1", async () => {
    stub([brouillon(5, "Compte rendu")]);
    renderPage("/brouillons");
    expect(await screen.findByRole("link", { name: "Nouveau brouillon (ancienne version)" })).toHaveAttribute("href", "/drafts?ancienne=1");
  });
});
