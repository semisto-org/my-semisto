import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { envoyerFichier } from "../../api/envoiDirect";
import type { ComposeurDocument } from "../../api/projectDocument";
import type { FichierDuProjet } from "../../api/projectUpload";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { attendreFocus } from "../../test/attentes";

// L'envoi direct (MD5, PUT XHR) a ses propres tests : ici, chaque fichier rend
// un signed_id, sauf « coupure.pdf » dont l'envoi échoue.
vi.mock("../../api/envoiDirect", async (original) => {
  const { ApiError } = await import("../../api/client");
  return {
    ...(await original<typeof import("../../api/envoiDirect")>()),
    envoyerFichier: vi.fn(async (file: File, { progres }: { progres?: (f: number) => void }) => {
      await new Promise((ok) => setTimeout(ok, 5));
      if (file.name === "coupure.pdf") throw new ApiError(0, "upload_failed");
      progres?.(1);
      return `signed-${file.name}`;
    }),
  };
});

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [
      { id: 1, name: "Semisto Wallonie", role: "member", default: true },
      { id: 3, name: "Semisto Catalunya", role: "member", default: false },
    ],
    grants: [],
  },
};

const JULIE = { id: 2, name: "Julie Exemple" };

const signe = (filename: string, content_type = "application/pdf") => ({
  filename,
  content_type,
  byte_size: 2_516_582,
  checksum: "abc",
  download_url: `https://app.exemple.org/rails/active_storage/blobs/${filename}?disposition=attachment`,
  preview_url: `https://app.exemple.org/rails/active_storage/blobs/${filename}?disposition=inline`,
  expires_at: "2026-12-03T18:00:00Z",
});

const FICHIER: FichierDuProjet = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true },
  dossier: { id: 101, title: "Plans" },
  fichier: {
    id: 202,
    title: "Plan cadastral",
    status: "active",
    auteur: JULIE,
    created_at: "2026-11-20T10:00:00Z",
    caption: "Version signée",
    notes_html: "<p>Vient du géomètre.</p>",
    file: signe("plan.pdf"),
    transcribable: false,
  },
  versions: [{ id: 501, filename: "scan0007.pdf", auteur: JULIE, created_at: "2026-11-18T09:00:00Z", file: signe("scan0007.pdf") }],
  voisins: { precedent: { id: 201, title: "Bornage.pdf" }, suivant: null },
  commentaires: [],
  commentaires_clos: false,
  boosts: [],
  abonnes: [JULIE],
  abonne: false,
  edit: { notes_editable: true, notes_source_html: "<p>Vient du géomètre.</p>" },
};

const COMPOSEUR: ComposeurDocument = {
  project: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3 },
  vault: { id: 101, title: "Plans" },
  subscribers: [JULIE],
  people: [JULIE],
};

type Appel = { url: string; method: string; body?: Record<string, unknown>; hub?: string };
type Transcrit = { transcript: Record<string, unknown>; documents: { id: number; document_recording_id: number; created_at: string }[] };
type Options = {
  fichier?: FichierDuProjet;
  composeur?: ComposeurDocument | number;
  refus?: Record<string, { status: number; code: string; extra?: object }>;
  // La transcription du fichier : rien (404 transcript_not_found) ou son état.
  transcription?: Transcrit | null;
};

const TRANSCRIPT = (surcharge: Record<string, unknown> = {}) => ({
  id: 9,
  status: "pending",
  error_code: null,
  failure_message: null,
  processing_elapsed_seconds: null,
  duration_seconds: null,
  slices_done: 0,
  slices_total: 0,
  document_recording_id: null,
  ...surcharge,
});

function stub({ fichier = FICHIER, composeur = COMPOSEUR, refus = {}, transcription = null }: Options = {}) {
  const appels: Appel[] = [];
  const etat = structuredClone(fichier);
  let tr: Transcrit | null = transcription ? structuredClone(transcription) : null;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      const body = init.body ? JSON.parse(init.body as string) : undefined;
      appels.push({ url, method, body, hub: headers["X-Hub-Id"] });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      const vide = () => Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/me")) return json(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = refus[`${method} ${url.replace(/^.*\/api\/v1/, "")}`];
      if (r) return json({ error: { code: r.code }, ...r.extra }, r.status);
      if (url.endsWith("/read")) return vide();
      if (url.includes("/uploads/202/transcript")) {
        if (method === "POST") {
          tr = { transcript: TRANSCRIPT({ status: "pending" }), documents: tr?.documents ?? [] };
          return json({ transcript: tr.transcript }, 201);
        }
        return tr ? json(tr) : json({ error: { code: "transcript_not_found" } }, 404);
      }
      if (url.includes("/documents/new"))
        return typeof composeur === "number" ? json({ error: { code: "read_only_project" } }, composeur) : json({ document_composer: composeur });
      if (method === "POST" && url.endsWith("/my/projects/7/uploads")) {
        return json({ uploads: body.signed_ids.map((s: string, i: number) => ({ id: 300 + i, title: s })), failures: [] }, 201);
      }
      if (url.endsWith("/replace")) {
        etat.versions.unshift({
          id: 502,
          filename: etat.fichier.file!.filename,
          auteur: { id: 1, name: "Léa Martin" },
          created_at: "2026-12-03T10:00:00Z",
          file: etat.fichier.file,
        });
        etat.fichier.file = signe("plan-v2.pdf");
        return json({ project_upload: structuredClone(etat) });
      }
      if (method === "PATCH") {
        etat.fichier.title = body.title;
        etat.fichier.caption = body.caption || null;
        return json({ project_upload: structuredClone(etat) });
      }
      if (url.endsWith("/archive") || url.endsWith("/restore")) {
        etat.fichier.status = url.endsWith("/archive") ? "archived" : "active";
        return json({ id: 202 });
      }
      if (method === "DELETE") return json({ id: 202 });
      if (url.includes("/my/projects/7/uploads/202")) return json({ project_upload: structuredClone(etat) });
      return json({ error: { code: "not_found" } }, 404);
    }),
  );
  return appels;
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

const statut = () => document.querySelector('p.sr-only[role="status"]');
const choisir = (champ: HTMLElement, fichiers: File[]) => fireEvent.change(champ, { target: { files: fichiers } });
const pdf = (nom: string, octets = 10) => new File([new Uint8Array(octets)], nom, { type: "application/pdf" });

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  vi.mocked(envoyerFichier).mockClear();
});

describe("La page d'un fichier", () => {
  it("aperçu, téléchargement signé, métadonnées, notes, voisins et versions ; marqué lu dans le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets/7/documents/fichier/202");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(screen.getByRole("link", { name: /Plans/ })).toHaveAttribute("href", "/projets/7/documents/101");
    expect(screen.getByRole("link", { name: "Télécharger plan.pdf" })).toHaveAttribute("href", FICHIER.fichier.file!.download_url);
    expect(document.querySelector("embed")).toHaveAttribute("src", FICHIER.fichier.file!.preview_url);
    expect(screen.getByText("Version signée")).toBeInTheDocument();
    expect(screen.getByText("2,4 Mo")).toBeInTheDocument();
    expect(screen.getByText("Vient du géomètre.")).toBeInTheDocument();
    const voisins = screen.getByRole("navigation", { name: "Fichiers voisins du dossier" });
    expect(within(voisins).getByRole("link", { name: /Précédent/ })).toHaveAttribute("href", "/projets/7/documents/fichier/201");
    expect(within(voisins).queryByRole("link", { name: /Suivant/ })).not.toBeInTheDocument();
    const versions = screen.getByRole("region", { name: "Versions d'avant (1)" });
    expect(within(versions).getByRole("link", { name: "Télécharger la version scan0007.pdf" })).toHaveAttribute("href", signe("scan0007.pdf").download_url);
    expect(screen.getByRole("button", { name: "Suivre ce fichier" })).toBeInTheDocument();
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/recordings/202/read"))).toMatchObject({ method: "POST", hub: "3" }));
  });

  it("à l'impression, ne restent que le fichier et son contenu : gestes, renommer et remplacer masqués", async () => {
    stub();
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    expect(screen.getByRole("list", { name: "Gestes sur le fichier" })).toHaveClass("print:hidden");
    expect(screen.getByRole("region", { name: "Renommer ou annoter" })).toHaveClass("print:hidden");
  });

  it("une image s'affiche avec son nom en alternative ; un type inconnu n'a pas d'aperçu", async () => {
    const image = structuredClone(FICHIER);
    image.fichier.file = signe("haie.jpg", "image/jpeg");
    stub({ fichier: image });
    renderPage("/projets/7/documents/fichier/202");
    expect(await screen.findByRole("img", { name: "Plan cadastral" })).toHaveAttribute("src", signe("haie.jpg").preview_url);
    cleanup();
    const autre = structuredClone(FICHIER);
    autre.fichier.file = signe("plan.dwg", "application/acad");
    stub({ fichier: autre });
    renderPage("/projets/7/documents/fichier/202");
    expect(await screen.findByText("Aperçu indisponible.")).toBeInTheDocument();
  });

  it("audio et vidéo : un lecteur natif (tous les types lisibles) et la vitesse ×1, ×1,5, ×2, gardée pour toute l'app", async () => {
    window.localStorage.removeItem("terranova:playback-rate");
    for (const type of ["audio/mp4", "audio/mpeg", "audio/x-caf"]) {
      const f = structuredClone(FICHIER);
      f.fichier.file = signe("note.m4a", type);
      stub({ fichier: f });
      renderPage("/projets/7/documents/fichier/202");
      await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
      const lecteur = document.querySelector("audio");
      expect(lecteur).toHaveAttribute("controls");
      expect(lecteur).toHaveAttribute("preload", "metadata");
      expect(lecteur).toHaveAttribute("src", signe("note.m4a").preview_url);
      expect(screen.queryByText("Aperçu indisponible.")).not.toBeInTheDocument();
      cleanup();
    }
    const video = structuredClone(FICHIER);
    video.fichier.file = signe("visite.mp4", "video/quicktime");
    stub({ fichier: video });
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    const v = document.querySelector("video");
    expect(v).toHaveAttribute("controls");
    expect(v).toHaveAttribute("playsinline");
    expect(v).toHaveClass("max-h-[32rem]", "w-full");
    expect(document.querySelector("audio")).toBeNull();

    const groupe = screen.getByRole("group", { name: "Vitesse de lecture" });
    const boutons = within(groupe).getAllByRole("button");
    expect(boutons.map((b) => b.textContent)).toEqual(["×1", "×1,5", "×2"]);
    expect(boutons.map((b) => b.getAttribute("aria-pressed"))).toEqual(["true", "false", "false"]);
    boutons.forEach((b) => expect(b).toHaveClass("min-h-11", "min-w-11", "focus-visible:outline-offset-[-3px]"));
    expect(boutons[0]).toHaveClass("focus-visible:outline-white");
    expect(boutons[0]).not.toHaveClass("focus-visible:outline-brand-600");
    expect(boutons[1]).toHaveClass("focus-visible:outline-brand-600");
    expect(boutons[1]).not.toHaveClass("focus-visible:outline-white");
    expect(boutons.map((b) => b.getAttribute("aria-label"))).toEqual(["Vitesse 1 fois", "Vitesse 1,5 fois", "Vitesse 2 fois"]);
    fireEvent.click(within(groupe).getByRole("button", { name: "Vitesse 1,5 fois" }));
    expect(within(groupe).getByRole("button", { name: "Vitesse 1,5 fois" })).toHaveAttribute("aria-pressed", "true");
    expect(v?.playbackRate).toBe(1.5);
    expect(window.localStorage.getItem("terranova:playback-rate")).toBe("1.5");
    cleanup();

    // Une autre page de fichier reprend la vitesse gardée ; une valeur trafiquée retombe sur ×1.
    stub({ fichier: video });
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    expect(within(screen.getByRole("group", { name: "Vitesse de lecture" })).getByRole("button", { name: "Vitesse 1,5 fois" })).toHaveAttribute("aria-pressed", "true");
    cleanup();
    window.localStorage.setItem("terranova:playback-rate", "7");
    stub({ fichier: video });
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    expect(within(screen.getByRole("group", { name: "Vitesse de lecture" })).getByRole("button", { name: "Vitesse 1 fois" })).toHaveAttribute("aria-pressed", "true");
    window.localStorage.removeItem("terranova:playback-rate");
  });

  it("un PDF s'affiche en cadre intégré, sans lecteur ni vitesse", async () => {
    stub();
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    expect(document.querySelector("embed[type='application/pdf']")).toHaveAttribute("src", signe("plan.pdf").preview_url);
    expect(screen.queryByRole("group", { name: "Vitesse de lecture" })).not.toBeInTheDocument();
  });

  it("renommer et légender : le formulaire s'ouvre au nom, enregistre et l'annonce ; un nom vide est refusé", async () => {
    const appels = stub();
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    fireEvent.click(screen.getByRole("button", { name: "Renommer ou annoter" }));
    const nom = screen.getByRole("textbox", { name: "Nom" });
    await waitFor(() => expect(nom).toHaveFocus());
    fireEvent.change(nom, { target: { value: " " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Donne un nom à ce fichier.");
    expect(nom).toHaveAttribute("aria-invalid", "true");
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.change(nom, { target: { value: "Plan du notaire" } });
    fireEvent.change(screen.getByRole("textbox", { name: "Légende" }), { target: { value: "2026" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await screen.findByRole("heading", { level: 1, name: "Plan du notaire" });
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/my\/projects\/7\/uploads\/202$/);
    expect(patch.body).toMatchObject({ title: "Plan du notaire", caption: "2026" });
    expect(patch.body?.notes).toContain("Vient du géomètre.");
    await waitFor(() => expect(statut()).toHaveTextContent("Fichier mis à jour."));
    await attendreFocus("button", { name: "Renommer ou annoter" });
  });

  it("deux enregistrements de suite : le focus revient chaque fois à « Renommer ou annoter », et chaque ouverture va au nom", async () => {
    const appels = stub();
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    for (const [i, titre] of ["Plan du notaire", "Plan signé"].entries()) {
      fireEvent.click(screen.getByRole("button", { name: "Renommer ou annoter" }));
      const nom = screen.getByRole("textbox", { name: "Nom" });
      await waitFor(() => expect(nom).toHaveFocus());
      fireEvent.change(nom, { target: { value: titre } });
      fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
      await screen.findByRole("heading", { level: 1, name: titre });
      await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Renommer ou annoter"));
      expect(document.activeElement?.tagName).toBe("BUTTON");
      expect(appels.filter((a) => a.method === "PATCH")).toHaveLength(i + 1);
    }
  });

  it("des notes à pièce jointe restent hors de l'éditeur : seuls le nom et la légende partent", async () => {
    const f = structuredClone(FICHIER);
    f.edit = { notes_editable: false, notes_source_html: null };
    const appels = stub({ fichier: f });
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    fireEvent.click(screen.getByRole("button", { name: "Renommer ou annoter" }));
    expect(screen.queryByRole("textbox", { name: "Notes" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Modifier les notes dans l'ancienne version" })).not.toBeInTheDocument();
    expect(screen.getByText(/elles restent telles quelles/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    expect(appels.find((a) => a.method === "PATCH")?.body).not.toHaveProperty("notes");
  });

  it("remplacer : un fichier est exigé, puis l'envoi direct dans le hub du projet et l'annonce", async () => {
    const appels = stub();
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    const region = screen.getByRole("region", { name: "Remplacer par une nouvelle version" });
    fireEvent.click(within(region).getByRole("button", { name: "Remplacer" }));
    expect(await within(region).findByRole("alert")).toHaveTextContent("Choisis le fichier qui remplace celui-ci.");
    const champ = within(region).getByLabelText("Nouvelle version");
    await waitFor(() => expect(champ).toHaveFocus());

    choisir(champ, [pdf("plan-v2.pdf")]);
    fireEvent.click(within(region).getByRole("button", { name: "Remplacer" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Nouvelle version enregistrée."));
    expect(vi.mocked(envoyerFichier).mock.calls[0]?.[1]).toMatchObject({ hubId: 3 });
    expect(appels.find((a) => a.url.endsWith("/uploads/202/replace"))?.body).toEqual({ signed_id: "signed-plan-v2.pdf" });
    expect(screen.getByRole("region", { name: "Versions d'avant (2)" })).toBeInTheDocument();
  });

  it("remplacer par un gros fichier : l'envoi direct `project_upload` dit sa progression, sans renvoi vers l'ancienne version", async () => {
    stub();
    vi.mocked(envoyerFichier).mockImplementationOnce(async (_f, options) => {
      options.etape?.("empreinte");
      options.etape?.("envoi");
      options.progres?.(0.5);
      await new Promise((ok) => setTimeout(ok, 30));
      options.progres?.(1);
      return "signed-gros";
    });
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    const region = screen.getByRole("region", { name: "Remplacer par une nouvelle version" });
    expect(within(region).queryByRole("link", { name: /ancienne version/ })).toBeNull();
    expect(region).toHaveTextContent("5 Go au plus");
    const gros = pdf("chantier.mp4");
    Object.defineProperty(gros, "size", { value: 300 * 1024 * 1024 });
    choisir(within(region).getByLabelText("Nouvelle version"), [gros]);
    fireEvent.click(within(region).getByRole("button", { name: "Remplacer" }));
    const barre = await within(region).findByRole("progressbar", { name: "Envoi de chantier.mp4" });
    expect(barre).toHaveAttribute("aria-valuenow", "50");
    expect(barre).toHaveAttribute("aria-valuetext", "50 %");
    expect(within(region).getByRole("button", { name: "Annuler l'envoi" })).toBeInTheDocument();
    await waitFor(() => expect(statut()).toHaveTextContent("Nouvelle version enregistrée."));
    expect(vi.mocked(envoyerFichier).mock.calls.at(-1)?.[1]).toMatchObject({ hubId: 3, usage: "project_upload" });
  });

  it("remplacer : « Annuler l'envoi » interrompt le PUT, le fichier actuel ne change pas", async () => {
    const appels = stub();
    vi.mocked(envoyerFichier).mockImplementationOnce(
      (_f, options) =>
        new Promise((_ok, ko) => {
          options.progres?.(0.25);
          options.signal?.addEventListener("abort", () => ko(new DOMException("Envoi annulé", "AbortError")));
        }),
    );
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    const region = screen.getByRole("region", { name: "Remplacer par une nouvelle version" });
    choisir(within(region).getByLabelText("Nouvelle version"), [pdf("plan-v2.pdf")]);
    fireEvent.click(within(region).getByRole("button", { name: "Remplacer" }));
    fireEvent.click(await within(region).findByRole("button", { name: "Annuler l'envoi" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Envoi annulé."));
    expect(within(region).queryByRole("progressbar")).toBeNull();
    expect(within(region).queryByRole("alert")).toBeNull();
    expect(appels.some((a) => a.url.endsWith("/uploads/202/replace"))).toBe(false);
  });

  it("remplacer par un fichier au-delà de 5 Go : refusé avant tout envoi, sans renvoi vers l'ancienne version", async () => {
    stub();
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    const region = screen.getByRole("region", { name: "Remplacer par une nouvelle version" });
    const lourd = pdf("enorme.pdf");
    Object.defineProperty(lourd, "size", { value: 5 * 1024 ** 3 + 1 });
    choisir(within(region).getByLabelText("Nouvelle version"), [lourd]);
    fireEvent.click(within(region).getByRole("button", { name: "Remplacer" }));
    expect(await within(region).findByRole("alert")).toHaveTextContent("Ce fichier dépasse 5 Go");
    expect(within(region).queryByRole("link", { name: /ancienne version/ })).toBeNull();
    expect(envoyerFichier).not.toHaveBeenCalled();
  });

  it("remplacer : une panne du serveur s'annonce sans marquer le champ invalide ; un fichier trop lourd le marque", async () => {
    stub({ refus: { "POST /my/projects/7/uploads/202/replace": { status: 500, code: "internal_error" } } });
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    const region = screen.getByRole("region", { name: "Remplacer par une nouvelle version" });
    const champ = within(region).getByLabelText("Nouvelle version");
    choisir(champ, [pdf("plan-v2.pdf")]);
    fireEvent.click(within(region).getByRole("button", { name: "Remplacer" }));
    expect(champ).toHaveAttribute("aria-disabled", "true");
    expect(champ).not.toBeDisabled();
    expect(await within(region).findByRole("alert")).toHaveTextContent("La nouvelle version n'a pas pu être enregistrée.");
    expect(champ).not.toHaveAttribute("aria-invalid");
    await waitFor(() => expect(champ).toHaveFocus());
    expect(champ).not.toHaveAttribute("aria-disabled");

    const lourd = pdf("enorme.pdf");
    Object.defineProperty(lourd, "size", { value: 5 * 1024 ** 3 + 1 });
    choisir(champ, [lourd]);
    fireEvent.click(within(region).getByRole("button", { name: "Remplacer" }));
    expect(await within(region).findByRole("alert")).toHaveTextContent("Ce fichier dépasse 5 Go");
    expect(champ).toHaveAttribute("aria-invalid", "true");
  });

  it("corbeille annulée : le focus revient au bouton « Mettre à la corbeille »", async () => {
    stub();
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    fireEvent.click(screen.getByRole("button", { name: "Mettre à la corbeille" }));
    const groupe = screen.getByRole("group", { name: "Mettre ce fichier à la corbeille ?" });
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    await attendreFocus("button", { name: "Mettre à la corbeille" });
  });

  it("archiver puis restaurer ; la corbeille ramène au dossier avec l'annonce", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    const gestes = screen.getByRole("list", { name: "Gestes sur le fichier" });
    fireEvent.click(within(gestes).getByRole("button", { name: "Archiver" }));
    await within(gestes).findByRole("button", { name: "Restaurer" });
    await waitFor(() => expect(statut()).toHaveTextContent("Fichier archivé."));
    expect(appels.find((a) => a.url.endsWith("/recordings/202/archive"))?.hub).toBe("3");

    fireEvent.click(screen.getByRole("button", { name: "Mettre à la corbeille" }));
    const groupe = screen.getByRole("group", { name: "Mettre ce fichier à la corbeille ?" });
    fireEvent.click(within(groupe).getByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/documents/101"));
    expect(router.state.location.state).toMatchObject({ annonce: "Fichier mis à la corbeille." });
  });

  it("lecteur : tout se lit et se télécharge, aucun geste d'écriture", async () => {
    const f = structuredClone(FICHIER);
    f.projet.writable = false;
    f.edit = null;
    stub({ fichier: f });
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    expect(screen.getByRole("link", { name: "Télécharger plan.pdf" })).toBeInTheDocument();
    expect(screen.queryByRole("list", { name: "Gestes sur le fichier" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Renommer ou annoter" })).not.toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Remplacer par une nouvelle version" })).not.toBeInTheDocument();
  });

  const audio = (writable = true) => {
    const f = structuredClone(FICHIER);
    f.fichier.file = signe("note.m4a", "audio/mp4");
    f.fichier.transcribable = true;
    f.projet.writable = writable;
    return f;
  };

  it("audio transcriptible : on lance la transcription, l'état se suit, le focus reste dans la page", async () => {
    const appels = stub({ fichier: audio() });
    renderPage("/projets/7/documents/fichier/202");
    await screen.findByRole("heading", { level: 1, name: "Plan cadastral" });
    expect(document.querySelector("audio")).toHaveAttribute("src", signe("note.m4a").preview_url);
    expect(screen.queryByRole("link", { name: "ouvre-le dans l'ancienne version" })).not.toBeInTheDocument();
    const region = await screen.findByRole("region", { name: "Transcription" });
    await within(region).findByText("Ce fichier n'a pas encore été transcrit.");

    fireEvent.click(within(region).getByRole("button", { name: "Transcrire ce fichier audio" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/uploads/202/transcript"))).toBe(true));
    expect(appels.find((a) => a.method === "POST")?.hub).toBe("3");
    const etat = await within(region).findByText("en attente de transcription");
    await waitFor(() => expect(etat).toHaveFocus());
    await waitFor(() => expect(statut()).toHaveTextContent("Transcription lancée : le serveur s'en occupe."));
    // Une transcription en vol : le geste se grise (aria-disabled), il ne se redouble pas.
    const bouton = within(region).getByRole("button", { name: "Transcrire ce fichier audio" });
    expect(bouton).toHaveAttribute("aria-disabled", "true");
    fireEvent.click(bouton);
    expect(appels.filter((a) => a.method === "POST" && a.url.includes("/transcript"))).toHaveLength(1);
  });

  it("transcription prête : le document s'ouvre, « Retranscrire » en lance une autre, les prêtes se listent", async () => {
    const appels = stub({
      fichier: audio(),
      transcription: {
        transcript: TRANSCRIPT({ status: "ready", duration_seconds: 754, document_recording_id: 700 }),
        documents: [
          { id: 9, document_recording_id: 700, created_at: "2026-12-03T10:00:00Z" },
          { id: 8, document_recording_id: 650, created_at: "2026-12-01T10:00:00Z" },
        ],
      },
    });
    renderPage("/projets/7/documents/fichier/202");
    const region = await screen.findByRole("region", { name: "Transcription" });
    const lien = await within(region).findByRole("link", { name: /Transcription : voir le document/ });
    expect(lien).toHaveAttribute("href", "/projets/7/documents/document/700");
    expect(lien).toHaveTextContent("transcrit sur le serveur · 12 min 34 s");
    const liste = within(region).getByRole("list", { name: "Transcriptions prêtes" });
    expect(within(liste).getAllByRole("link")).toHaveLength(2);
    expect(within(liste).getAllByRole("link")[1]).toHaveAttribute("href", "/projets/7/documents/document/650");

    fireEvent.click(within(region).getByRole("button", { name: "Retranscrire" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/uploads/202/transcript"))).toBe(true));
  });

  it("transcription en échec : la phrase de l'écran, et « Relancer la transcription » passe par /retry", async () => {
    const appels = stub({
      fichier: audio(),
      transcription: {
        transcript: TRANSCRIPT({ status: "failed", error_code: "whisper_failed", failure_message: "La reconnaissance de la parole s'est arrêtée en route." }),
        documents: [],
      },
    });
    renderPage("/projets/7/documents/fichier/202");
    const region = await screen.findByRole("region", { name: "Transcription" });
    await within(region).findByText("la transcription a échoué");
    expect(within(region).getByText("La reconnaissance de la parole s'est arrêtée en route.")).toBeInTheDocument();
    fireEvent.click(within(region).getByRole("button", { name: "Relancer la transcription" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/uploads/202/transcript/retry"))).toBe(true));
  });

  it("transcription refusée par le serveur : l'erreur est dite, rien ne se perd", async () => {
    stub({ fichier: audio(), refus: { "POST /uploads/202/transcript": { status: 422, code: "not_transcribable" } } });
    renderPage("/projets/7/documents/fichier/202");
    const region = await screen.findByRole("region", { name: "Transcription" });
    await within(region).findByText("Ce fichier n'a pas encore été transcrit.");
    fireEvent.click(within(region).getByRole("button", { name: "Transcrire ce fichier audio" }));
    await waitFor(() => expect(within(region).getByRole("alert")).toHaveTextContent("Ce fichier n'a pas de piste sonore lisible"));
  });

  it("lecteur : la transcription se lit, mais aucun geste ne la lance", async () => {
    stub({ fichier: audio(false) });
    renderPage("/projets/7/documents/fichier/202");
    const region = await screen.findByRole("region", { name: "Transcription" });
    await within(region).findByText("Ce fichier n'a pas été transcrit.");
    expect(within(region).queryByRole("button")).not.toBeInTheDocument();
  });

  it("404 : introuvable, avec la corbeille du projet en recours, jamais la v1", async () => {
    stub();
    renderPage("/projets/7/documents/fichier/999");
    await screen.findByRole("heading", { level: 1, name: "Fichier introuvable" });
    expect(screen.getByRole("link", { name: "la corbeille du projet" })).toHaveAttribute("href", "/projets/7/corbeille");
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
  });
});

describe("Envoyer des fichiers", () => {
  it("plusieurs fichiers dans le dossier, dans le hub du projet, puis retour au dossier avec l'annonce", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/documents/fichiers/nouveau?dossier=101");
    const champ = await screen.findByLabelText("Fichiers");
    expect(screen.getByRole("heading", { level: 1, name: "Envoyer des fichiers" })).toHaveFocus();
    expect(screen.getByRole("link", { name: /Plans/ })).toHaveAttribute("href", "/projets/7/documents/101");
    choisir(champ, [pdf("a.pdf"), pdf("b.pdf")]);
    expect(within(screen.getByRole("list", { name: "Fichiers choisis" })).getAllByRole("listitem")).toHaveLength(2);
    fireEvent.change(screen.getByRole("textbox", { name: /Légende/ }), { target: { value: "Chantier" } });
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/documents/101"));
    expect(vi.mocked(envoyerFichier).mock.calls.map((c) => c[1].hubId)).toEqual([3, 3]);
    expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/uploads"))?.body).toEqual({
      vault_id: 101,
      signed_ids: ["signed-a.pdf", "signed-b.pdf"],
      caption: "Chantier",
    });
    expect(router.state.location.state).toMatchObject({ annonce: "2 fichiers ajoutés." });
  });

  it("un envoi coupé n'empêche pas les autres ; l'annonce le nomme", async () => {
    stub();
    const router = renderPage("/projets/7/documents/fichiers/nouveau?dossier=101");
    choisir(await screen.findByLabelText("Fichiers"), [pdf("a.pdf"), pdf("coupure.pdf")]);
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/documents/101"));
    expect(router.state.location.state).toMatchObject({ annonce: "1 fichier ajouté. Ce fichier n'a pas pu être ajouté : coupure.pdf (envoi interrompu)." });
  });

  it("aucun fichier posé : l'alerte nomme chacun, on reste sur l'écran", async () => {
    stub({
      refus: {
        "POST /my/projects/7/uploads": {
          status: 422,
          code: "no_file_added",
          extra: { uploads: [], failures: [{ signed_id: "signed-a.pdf", code: "too_large" }] },
        },
      },
    });
    const router = renderPage("/projets/7/documents/fichiers/nouveau?dossier=101");
    choisir(await screen.findByLabelText("Fichiers"), [pdf("a.pdf")]);
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ce fichier n'a pas pu être ajouté : a.pdf (plus de 5 Go).");
    expect(router.state.location.pathname).toBe("/projets/7/documents/fichiers/nouveau");
  });

  it("sans fichier, ou avec un fichier trop lourd : refusé avant tout envoi, focus au champ", async () => {
    stub();
    renderPage("/projets/7/documents/fichiers/nouveau?dossier=101");
    const champ = await screen.findByLabelText("Fichiers");
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis au moins un fichier.");
    await waitFor(() => expect(champ).toHaveFocus());
    expect(champ).toHaveAttribute("aria-invalid", "true");

    const lourd = pdf("enorme.pdf");
    Object.defineProperty(lourd, "size", { value: 5 * 1024 ** 3 + 1 });
    choisir(champ, [pdf("a.pdf"), lourd]);
    expect(screen.getByText(/: plus de 5 Go/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Retire le fichier de plus de 5 Go");
    expect(alerte).not.toHaveTextContent("ancienne version");
    expect(envoyerFichier).not.toHaveBeenCalled();
  });

  it("un fichier de plus de 100 Mo part par l'envoi direct `project_upload`, avec sa barre de progression", async () => {
    const appels = stub();
    vi.mocked(envoyerFichier).mockImplementationOnce(async (_f, options) => {
      options.etape?.("empreinte");
      options.etape?.("envoi");
      options.progres?.(0.4);
      await new Promise((ok) => setTimeout(ok, 30));
      options.progres?.(1);
      return "signed-gros";
    });
    const router = renderPage("/projets/7/documents/fichiers/nouveau?dossier=101");
    const gros = pdf("film.mp4");
    Object.defineProperty(gros, "size", { value: 2 * 1024 ** 3 });
    choisir(await screen.findByLabelText("Fichiers"), [gros]);
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    const barre = await screen.findByRole("progressbar", { name: "Envoi de film.mp4" });
    expect(barre).toHaveAttribute("aria-valuenow", "40");
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/documents/101"));
    expect(vi.mocked(envoyerFichier).mock.calls.at(-1)?.[1]).toMatchObject({ hubId: 3, usage: "project_upload" });
    expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/uploads"))?.body).toMatchObject({ signed_ids: ["signed-gros"] });
  });

  it("« Annuler l'envoi » interrompt tout : rien n'est posé, on reste sur l'écran", async () => {
    const appels = stub();
    vi.mocked(envoyerFichier).mockImplementationOnce(
      (_f, options) =>
        new Promise((_ok, ko) => {
          options.progres?.(0.1);
          options.signal?.addEventListener("abort", () => ko(new DOMException("Envoi annulé", "AbortError")));
        }),
    );
    const router = renderPage("/projets/7/documents/fichiers/nouveau?dossier=101");
    choisir(await screen.findByLabelText("Fichiers"), [pdf("a.pdf")]);
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    fireEvent.click(await screen.findByRole("button", { name: "Annuler l'envoi" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Envoi annulé."));
    expect(screen.queryByRole("progressbar")).toBeNull();
    expect(screen.queryByRole("alert")).toBeNull();
    expect(router.state.location.pathname).toBe("/projets/7/documents/fichiers/nouveau");
    expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/uploads"))).toBe(false);
  });

  it("projet en lecture seule : pas de formulaire", async () => {
    stub({ composeur: 403 });
    renderPage("/projets/7/documents/fichiers/nouveau?dossier=101");
    await screen.findByRole("heading", { level: 1, name: "Écriture impossible" });
    expect(screen.getByText(/tu ne peux pas y envoyer de fichier/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Envoyer" })).not.toBeInTheDocument();
  });
});
