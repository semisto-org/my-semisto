import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { MyDraft } from "../api/myDrafts";
import { waitFocus } from "../test/waitFor";
import { renderPage } from "../test/hubSettings";
import { answerEmptyTableOfContents } from "../test/emptyTableOfContents";

const HUBS = [
  { id: 1, name: "Semisto Wallonie" },
  { id: 3, name: "Semisto Catalunya" },
];

const draft = (id: number, title: string | null, extra: Partial<MyDraft> = {}): MyDraft => ({
  id,
  kind: "message",
  title,
  excerpt: null,
  hub_id: 1,
  publish_at: null,
  scheduled: false,
  updated_at: "2026-12-01T10:00:00Z",
  shared: false,
  share_url: null,
  destination: { project_id: 7, project: "Forêt comestible d'Erpent", place: "Tableau de messages" },
  v2: true,
  url: `/projects/7/messages/new?board=72&draft=${id}`,
  ...extra,
});

type Call = { url: string; method: string; hub?: string };

function stub(drafts: MyDraft[], { hubs = HUBS, refus: refusal = false, disparu: gone = 0 } = {}) {
  const calls: Call[] = [];
  let list = [...drafts];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      calls.push({ url, method, hub: headers["X-Hub-Id"] });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url === "/api/v1/my/drafts") return ok({ my_drafts: { hubs, brouillons: list } });
      const remove = url.match(/^\/api\/v1\/drafts\/(\d+)$/);
      if (remove && method === "DELETE") {
        const id = Number(remove[1]);
        if (id === gone) {
          list = list.filter((b) => b.id !== id);
          return ok({ error: { code: "not_found" } }, 404);
        }
        if (refusal) return ok({ error: { code: "internal" } }, 500);
        list = list.filter((b) => b.id !== id);
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      const pub = url.match(/^\/api\/v1\/drafts\/(\d+)\/publish$/);
      if (pub && method === "POST") {
        const id = Number(pub[1]);
        if (id === gone) return ok({ error: { code: "destination_gone" } }, 422);
        list = list.filter((b) => b.id !== id);
        return ok({ recording: { id: 900 } }, 201);
      }
      const part = url.match(/^\/api\/v1\/drafts\/(\d+)\/share$/);
      if (part && method === "POST") {
        const id = Number(part[1]);
        const path = `/app/drafts/shared/jeton${id}?hub=1`;
        list = list.map((b) => (b.id === id ? { ...b, shared: true, share_url: path } : b));
        return ok({ url: `http://localhost${path}` });
      }
      const unscheduled = url.match(/^\/api\/v1\/drafts\/(\d+)\/unschedule$/);
      if (unscheduled && method === "POST") {
        const id = Number(unscheduled[1]);
        list = list.map((b) => (b.id === id ? { ...b, scheduled: false, publish_at: null } : b));
        return ok({ id });
      }
      return ok({});
    }),
  );
  return calls;
}

describe("Mes brouillons", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("chaque brouillon se rouvre dans le composeur v2 de son genre, sinon dans la v1 ; le hub se dit quand il y en a plusieurs", async () => {
    stub([
      draft(5, "Compte rendu", { excerpt: "Première version" }),
      draft(6, null, {
        kind: "document",
        hub_id: 3,
        destination: { project_id: 8, project: "Verger", place: "Docs & fichiers" },
        url: "/projects/8/documents/new?folder=100&draft=6",
      }),
      draft(7, "Ancien", { v2: false, destination: null, url: "/open/draft/7" }),
    ]);
    renderPage("/drafts");
    const list = await screen.findByTestId("brouillons-liste");
    const cr = within(list).getByRole("link", { name: /^Compte rendu/ });
    expect(cr).toHaveAttribute("href", "/projects/7/messages/new?board=72&draft=5");
    expect(cr).toHaveTextContent("Message");
    expect(cr).toHaveTextContent("Forêt comestible d'Erpent › Tableau de messages");
    expect(cr).toHaveTextContent("Première version");
    const doc = within(list).getByRole("link", { name: /^Document sans titre/ });
    expect(doc).toHaveAttribute("href", "/projects/8/documents/new?folder=100&draft=6");
    expect(doc).toHaveTextContent("Semisto Catalunya");
    const former = within(list).getByRole("link", { name: /^Ancien/ });
    expect(former).toHaveAttribute("href", "/open/draft/7");
    expect(former).toHaveTextContent("Sans destination");
    expect(former).not.toHaveTextContent("ancienne version");
    await waitFocus("heading", { level: 1, name: "Mes brouillons" });
  });

  it("un seul hub : pas de pastille de hub ; aucun brouillon : l'écran le dit", async () => {
    stub([draft(5, "Compte rendu")], { hubs: [HUBS[0]!] });
    renderPage("/drafts");
    const link = await screen.findByRole("link", { name: /^Compte rendu/ });
    expect(link).not.toHaveTextContent("Semisto Wallonie");
    cleanup();
    vi.unstubAllGlobals();
    stub([]);
    renderPage("/drafts");
    expect(await screen.findByTestId("brouillons-vide")).toBeInTheDocument();
  });

  it("la liste se filtre en tapant, sans accents", async () => {
    stub([draft(5, "Compte rendu"), draft(6, "Récolte"), draft(7, "Réunion")]);
    renderPage("/drafts");
    const filter = await screen.findByLabelText("Chercher dans mes brouillons");
    fireEvent.change(filter, { target: { value: "re" } });
    expect(within(screen.getByTestId("brouillons-liste")).getAllByRole("listitem")).toHaveLength(3);
    fireEvent.change(filter, { target: { value: "recolte" } });
    expect(within(screen.getByTestId("brouillons-liste")).getAllByRole("listitem")).toHaveLength(1);
    expect(filter).toHaveAccessibleDescription("1 brouillon sur 3");
    fireEvent.change(filter, { target: { value: "xyz" } });
    expect(screen.getByText("Aucun brouillon ne correspond à « xyz ».")).toBeInTheDocument();
  });

  it("supprimer demande confirmation, l'annonce et pose le focus sur le voisin ; Annuler rend le focus au bouton", async () => {
    const calls = stub([draft(5, "Compte rendu", { hub_id: 3 }), draft(6, "Récolte")]);
    renderPage("/drafts");
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer « Compte rendu »" }));
    const group = await screen.findByTestId("confirmer-supprimer-brouillon");
    fireEvent.click(within(group).getByRole("button", { name: "Annuler" }));
    await waitFocus("button", { name: "Supprimer « Compte rendu »" });

    fireEvent.click(screen.getByRole("button", { name: "Supprimer « Compte rendu »" }));
    fireEvent.click(within(await screen.findByTestId("confirmer-supprimer-brouillon")).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(screen.getByTestId("brouillons-annonce")).toHaveTextContent("« Compte rendu » est supprimé."));
    await waitFocus("link", { name: /^Récolte/ });
    expect(calls.filter((a) => a.method !== "GET")).toEqual([{ url: "/api/v1/drafts/5", method: "DELETE", hub: "3" }]);
  });

  it("une suppression qui échoue le dit et garde le brouillon ; un brouillon disparu s'efface, focus jamais sur la page", async () => {
    stub([draft(5, "Compte rendu")], { refus: true });
    renderPage("/drafts");
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer « Compte rendu »" }));
    fireEvent.click(within(await screen.findByTestId("confirmer-supprimer-brouillon")).getByRole("button", { name: "Supprimer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Le brouillon n'a pas pu être supprimé.");
    expect(screen.getByRole("link", { name: /^Compte rendu/ })).toBeInTheDocument();
    await waitFocus("button", { name: "Supprimer « Compte rendu »" });
    cleanup();
    vi.unstubAllGlobals();

    stub([draft(5, "Compte rendu"), draft(6, "Récolte")], { disparu: 5 });
    renderPage("/drafts");
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer « Compte rendu »" }));
    fireEvent.click(within(await screen.findByTestId("confirmer-supprimer-brouillon")).getByRole("button", { name: "Supprimer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ce brouillon n'existe plus.");
    await waitFor(() => expect(screen.queryByRole("link", { name: /^Compte rendu/ })).toBeNull());
    await waitFocus("link", { name: /^Récolte/ });
    expect(document.activeElement).not.toBe(document.body);
  });

  it("un brouillon programmé dit quand il partira, et se déprogramme : il reste un brouillon", async () => {
    const calls = stub([draft(5, "Compte rendu", { scheduled: true, publish_at: "2026-12-10T08:00:00Z" })]);
    renderPage("/drafts");
    expect(await screen.findByText(/Publication programmée le jeudi 10 décembre à 09:00/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Ne plus programmer « Compte rendu »" }));
    await waitFor(() => expect(screen.getByTestId("brouillons-annonce")).toHaveTextContent("n'est plus programmé. Il reste dans tes brouillons."));
    await waitFor(() => expect(screen.queryByText(/Publication programmée/)).toBeNull());
    await waitFocus("link", { name: /^Compte rendu/ });
    expect(calls.filter((a) => a.method !== "GET")).toEqual([{ url: "/api/v1/drafts/5/unschedule", method: "POST", hub: "1" }]);
  });

  it("publier d'un geste, comme en v1 : annoncé, la ligne s'en va, le focus passe au voisin ; un refus se dit sur place", async () => {
    const calls = stub([draft(5, "Compte rendu", { hub_id: 3 }), draft(6, "Récolte"), draft(7, "Sans lieu", { destination: null, v2: false, url: "/open/draft/7" })], { disparu: 6 });
    renderPage("/drafts");
    expect(await screen.findByRole("button", { name: "Publier « Compte rendu »" })).toBeInTheDocument();
    // Sans destination, il se publie depuis la v1 (qui en demande une).
    expect(screen.queryByRole("button", { name: "Publier « Sans lieu »" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Publier « Compte rendu »" }));
    await waitFor(() => expect(screen.getByTestId("brouillons-annonce")).toHaveTextContent("« Compte rendu » est publié."));
    await waitFocus("link", { name: /^Récolte/ });
    expect(calls.filter((a) => a.method !== "GET")).toEqual([{ url: "/api/v1/drafts/5/publish", method: "POST", hub: "3" }]);

    fireEvent.click(screen.getByRole("button", { name: "Publier « Récolte »" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Sa destination ne t'est plus accessible");
    await waitFocus("button", { name: "Publier « Récolte »" });
  });

  it("« Partager pour relecture » crée le lien dans le hub du brouillon, le copie, puis redonne le même", async () => {
    const written = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: written }, configurable: true });
    const calls = stub([draft(5, "Compte rendu", { hub_id: 3 })]);
    renderPage("/drafts");
    fireEvent.click(await screen.findByRole("button", { name: "Partager pour relecture « Compte rendu »" }));
    await waitFor(() => expect(written).toHaveBeenCalledWith(`${window.location.origin}/app/drafts/shared/jeton5?hub=1`));
    expect(calls.find((a) => a.url === "/api/v1/drafts/5/share")).toMatchObject({ method: "POST", hub: "3" });
    expect(await screen.findByTestId("brouillon-lien")).toHaveTextContent("/app/drafts/shared/jeton5?hub=1");
    // Le lien existe : le bouton le recopie sans rappeler le serveur.
    fireEvent.click(await screen.findByRole("button", { name: "Copier le lien de relecture de « Compte rendu »" }));
    await waitFor(() => expect(written).toHaveBeenCalledTimes(2));
    expect(calls.filter((a) => a.url === "/api/v1/drafts/5/share")).toHaveLength(1);
    await waitFocus("button", { name: "Copier le lien de relecture de « Compte rendu »" });
  });

  it("« Nouveau brouillon » (sans destination) a sa page React", async () => {
    stub([draft(5, "Compte rendu")]);
    renderPage("/drafts");
    expect(await screen.findByRole("link", { name: "Nouveau brouillon" })).toHaveAttribute("href", "/drafts/new");
  });
});
