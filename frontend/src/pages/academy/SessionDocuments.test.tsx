import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { SessionDocumentsPage } from "../../api/academySessionDocuments";
import { repondreSommaireVide } from "../../test/sommaireVide";

// L'envoi direct (MD5, PUT XHR) a ses propres tests : ici, chaque fichier rend un signed_id.
vi.mock("../../api/envoiDirect", async (original) => ({
  ...(await original<typeof import("../../api/envoiDirect")>()),
  envoyerFichier: vi.fn(async (file: File, { progres }: { progres?: (f: number) => void }) => {
    for (const f of [0.1, 0.3, 0.6, 1]) {
      await new Promise((ok) => setTimeout(ok, 5));
      progres?.(f);
    }
    // Le dépôt qui suit prend son temps, comme sur le réseau.
    await new Promise((ok) => setTimeout(ok, 5));
    return `signed-${file.name}`;
  }),
}));

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url, compte: null, solde_cents: null });

const doc = (recording_id: number, name: string, origin: "team" | "trainer" = "team") => ({
  recording_id, name, origin, origin_label: origin === "team" ? "Équipe" : "Formateur",
  bytes: 348_160, uploaded_on: "2026-12-03", download_url: `/rails/active_storage/blobs/x/${recording_id}.pdf`,
});

const PAGE: SessionDocumentsPage = {
  id: 4,
  entete: {
    session: {
      projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" }, type: null,
      du: "2027-01-09", au: "2027-01-10", lieu: "Les 4 Sources", animateurs: [], annulee: false, jour_j: null,
    },
    onglets: [onglet("inscrits", "Inscrit·es", "/app/academy/sessions/4"), onglet("documents", "Documents", "/app/academy/sessions/4/documents")],
    reglages: "/app/academy/sessions/4/reglages",
  },
  can_write: true,
  total: 3,
  max_bytes: 100 * 1024 * 1024,
  sessions: [{ id: 90, label: "Week-end 1, 9 janv. 2027" }],
  groups: [
    { key: "general", title: "Généraux", dates: null, documents: [doc(201, "Plan d'accès"), doc(202, "Liste de matériel")] },
    { key: "session-90", title: "Week-end 1", dates: "9 janv. 2027", documents: [doc(203, "Support WE1", "trainer")] },
  ],
};

type Write = { method: string; url: string; body: unknown };

function stub({ page = PAGE, status = 200, error = {} as unknown } = {}) {
  const writes: Write[] = [];
  let state = structuredClone(page);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const path = url.replace(/^\/api\/v1/, "");
      const method = init?.method ?? "GET";
      if (method !== "GET") {
        writes.push({ method, url: path, body: init?.body ? JSON.parse(String(init.body)) : null });
        if (status >= 300) return ok(error, status);
        if (method === "DELETE") {
          const id = Number(path.split("/").pop());
          state = { ...state, total: state.total - 1, groups: state.groups.map((g) => ({ ...g, documents: g.documents.filter((x) => x.recording_id !== id) })).filter((g) => g.documents.length > 0) };
          return ok({});
        }
        if (method === "PATCH") {
          const id = Number(path.split("/").pop());
          const name = (JSON.parse(String(init!.body)) as { name: string }).name;
          state = { ...state, groups: state.groups.map((g) => ({ ...g, documents: g.documents.map((x) => (x.recording_id === id ? { ...x, name } : x)) })) };
          return ok({ training_document: { recording_id: id, name } });
        }
        const files = (JSON.parse(String(init!.body)) as { files: string[] }).files;
        state = { ...state, total: state.total + files.length };
        return ok({ count: files.length, documents: [] }, 201);
      }
      if (path === "/my/academy/sessions/4/documents") return ok({ academy_session_documents: state });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { writes };
}

// What a live region said, change after change (an empty text included).
function record(node: HTMLElement) {
  const heard: string[] = [];
  new MutationObserver(() => {
    const text = node.textContent ?? "";
    if (heard[heard.length - 1] !== text) heard.push(text);
  }).observe(node, { childList: true, characterData: true, subtree: true });
  return heard;
}

function renderPage(entry = "/academy/sessions/4/documents") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Academy, l'onglet Documents d'une session", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("reads like v1: count, general documents first, then each session; origin, size and date on each row", async () => {
    stub();
    renderPage();
    expect(await screen.findByTestId("documents-count")).toHaveTextContent("3 documents");
    const groups = screen.getAllByTestId("documents-group");
    expect(groups.map((g) => within(g).getByRole("heading").textContent)).toEqual(["Généraux", "Week-end 1"]);
    expect(groups[1]).toHaveTextContent("9 janv. 2027");
    const support = within(groups[1]!).getByTestId("document-item");
    expect(within(support).getByTestId("document-origin")).toHaveTextContent("Formateur");
    expect(support).toHaveTextContent("340 Ko · 3 déc. 2026");
    expect(within(support).getByRole("link", { name: "Télécharger Support WE1" })).toHaveAttribute("href", "/rails/active_storage/blobs/x/203.pdf");
    expect(screen.getByRole("link", { name: "Documents" })).toHaveAttribute("aria-current", "page");
  });

  it("deposits files attached to a session, announces it and gives the focus back to the trigger", async () => {
    const { writes } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter des documents" }));
    const form = screen.getByTestId("document-form");
    await waitFor(() => expect(within(form).getByLabelText(/Fichiers/)).toHaveFocus());

    fireEvent.click(within(form).getByRole("button", { name: "Déposer" }));
    expect(within(form).getByRole("alert")).toHaveTextContent("Choisis au moins un fichier.");
    expect(writes).toEqual([]);

    const files = [new File(["a"], "a.pdf", { type: "application/pdf" }), new File(["b"], "b.pdf", { type: "application/pdf" })];
    fireEvent.change(within(form).getByLabelText(/Fichiers/), { target: { files } });
    fireEvent.change(within(form).getByRole("combobox", { name: "Rattacher à" }), { target: { value: "90" } });
    fireEvent.click(within(form).getByRole("button", { name: "Déposer" }));

    await waitFor(() => expect(screen.getByTestId("documents-announce")).toHaveTextContent("2 documents déposés."));
    expect(writes).toEqual([{ method: "POST", url: "/my/academy/sessions/4/documents", body: { files: ["signed-a.pdf", "signed-b.pdf"], session_id: 90 } }]);
    await waitFor(() => expect(screen.getByRole("button", { name: "Ajouter des documents" })).toHaveFocus());
    await waitFor(() => expect(screen.getByTestId("documents-count")).toHaveTextContent("5 documents"));
  });

  it("the same success twice is announced twice, and the progress by steps", async () => {
    stub();
    renderPage();
    const status = await screen.findByTestId("documents-announce");
    const heard = record(status);
    for (let i = 0; i < 2; i++) {
      fireEvent.click(await screen.findByRole("button", { name: "Ajouter des documents" }));
      const form = screen.getByTestId("document-form");
      const progress = record(within(form).getByTestId("document-progress-announce"));
      fireEvent.change(within(form).getByLabelText(/Fichiers/), { target: { files: [new File(["a"], "a.pdf")] } });
      fireEvent.click(within(form).getByRole("button", { name: "Déposer" }));
      await waitFor(() => expect(heard.filter((t) => t === "1 document déposé.")).toHaveLength(i + 1));
      expect(progress.filter(Boolean)).toEqual(["Envoi : 0 %", "Envoi : 25 %", "Envoi : 50 %", "Envoi : 100 %"]);
    }
    expect(heard).toEqual(["1 document déposé.", "", "1 document déposé."]);
  });

  it("the same refusal twice is a new alert each time", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter des documents" }));
    const form = screen.getByTestId("document-form");
    fireEvent.click(within(form).getByRole("button", { name: "Déposer" }));
    const first = within(form).getByRole("alert");
    fireEvent.click(within(form).getByRole("button", { name: "Déposer" }));
    const second = within(form).getByRole("alert");
    expect(second).toHaveTextContent("Choisis au moins un fichier.");
    expect(second).not.toBe(first);
    expect(first).not.toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Renommer Plan d'accès" }));
    const rename = screen.getByTestId("document-rename-form");
    fireEvent.change(within(rename).getByRole("textbox", { name: "Nom du document" }), { target: { value: "" } });
    fireEvent.click(within(rename).getByRole("button", { name: "Renommer" }));
    const once = within(rename).getByRole("alert");
    fireEvent.click(within(rename).getByRole("button", { name: "Renommer" }));
    expect(within(rename).getByRole("alert")).not.toBe(once);
    expect(within(rename).getByRole("textbox", { name: "Nom du document" })).toHaveAttribute("aria-invalid", "true");
  });

  it("the same success twice: the rename is announced again", async () => {
    stub();
    renderPage();
    const heard = record(await screen.findByTestId("documents-announce"));
    for (const [i, name] of ["Plan A", "Plan B"].entries()) {
      const current = name === "Plan A" ? "Plan d'accès" : "Plan A";
      const button = await screen.findByRole("button", { name: `Renommer ${current}` });
      await waitFor(() => expect(button).not.toHaveAttribute("aria-disabled"));
      fireEvent.click(button);
      fireEvent.change(screen.getByRole("textbox", { name: "Nom du document" }), { target: { value: name } });
      fireEvent.click(within(screen.getByTestId("document-rename-form")).getByRole("button", { name: "Renommer" }));
      await screen.findByRole("button", { name: `Renommer ${name}` });
      // The announcement lands 50 ms after the gesture: a second rename sent
      // before it would cancel the first one (the announcer's timer is reset),
      // which is what made this test flaky in CI. Wait to hear it each time.
      await waitFor(() => expect(heard.filter((t) => t === "Document renommé.")).toHaveLength(i + 1));
    }
    await waitFor(() => expect(heard).toEqual(["Document renommé.", "", "Document renommé."]));
  });

  it("refuses a file over the limit before sending anything", async () => {
    const { writes } = stub({ page: { ...PAGE, max_bytes: 1024 } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter des documents" }));
    const form = screen.getByTestId("document-form");
    fireEvent.change(within(form).getByLabelText(/Fichiers/), { target: { files: [new File(["x".repeat(2048)], "gros.pdf")] } });
    fireEvent.click(within(form).getByRole("button", { name: "Déposer" }));
    expect(within(form).getByRole("alert")).toHaveTextContent("Le fichier « gros.pdf » dépasse la limite de 1 Ko.");
    expect(writes).toEqual([]);
  });

  it("says the server's refusal in the form", async () => {
    stub({ status: 422, error: { error: { code: "deposit_refused", message: "Cette séance n'appartient pas à cette formation." } } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter des documents" }));
    const form = screen.getByTestId("document-form");
    fireEvent.change(within(form).getByLabelText(/Fichiers/), { target: { files: [new File(["a"], "a.pdf")] } });
    fireEvent.click(within(form).getByRole("button", { name: "Déposer" }));
    await waitFor(() => expect(within(form).getByRole("alert")).toHaveTextContent("Cette séance n'appartient pas à cette formation."));
  });

  it("renames in place; an empty name is refused; Escape gives the focus back", async () => {
    const { writes } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Renommer Plan d'accès" }));
    const form = screen.getByTestId("document-rename-form");
    const input = within(form).getByRole("textbox", { name: "Nom du document" });
    await waitFor(() => expect(input).toHaveFocus());

    fireEvent.change(input, { target: { value: "  " } });
    fireEvent.click(within(form).getByRole("button", { name: "Renommer" }));
    expect(within(form).getByRole("alert")).toHaveTextContent("Un document a besoin d'un nom.");

    fireEvent.change(input, { target: { value: "Plan d'accès 2027" } });
    fireEvent.click(within(form).getByRole("button", { name: "Renommer" }));
    await waitFor(() => expect(screen.getByTestId("documents-announce")).toHaveTextContent("Document renommé."));
    expect(writes).toEqual([{ method: "PATCH", url: "/participant_lists/4/documents/201", body: { name: "Plan d'accès 2027" } }]);
    await waitFor(() => expect(screen.getByRole("button", { name: "Renommer Plan d'accès 2027" })).toHaveFocus());

    fireEvent.click(screen.getByRole("button", { name: "Renommer Liste de matériel" }));
    fireEvent.keyDown(screen.getByRole("textbox", { name: "Nom du document" }), { key: "Escape" });
    await waitFor(() => expect(screen.getByRole("button", { name: "Renommer Liste de matériel" })).toHaveFocus());
    expect(screen.queryByTestId("document-rename-form")).not.toBeInTheDocument();
  });

  it("removes to the project trash after a confirmation that names the document; the focus goes to the count", async () => {
    const { writes } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Retirer Support WE1" }));
    const confirm = screen.getByTestId("document-remove-confirm");
    expect(confirm).toHaveTextContent("Retirer « Support WE1 » ? Le document part à la corbeille du projet");
    fireEvent.click(within(confirm).getByRole("button", { name: "Retirer" }));
    await waitFor(() => expect(screen.getByTestId("documents-announce")).toHaveTextContent("Document retiré : il est dans la corbeille du projet."));
    expect(writes).toEqual([{ method: "DELETE", url: "/recordings/203", body: null }]);
    await waitFor(() => expect(screen.getByTestId("documents-count")).toHaveTextContent("2 documents"));
    await waitFor(() => expect(screen.getByTestId("documents-count")).toHaveFocus());
    expect(screen.getAllByTestId("documents-group")).toHaveLength(1);
  });

  it("a failed removal is said in an alert that takes the focus", async () => {
    stub({ status: 403, error: { error: { code: "read_only_project" } } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Retirer Support WE1" }));
    fireEvent.click(within(screen.getByTestId("document-remove-confirm")).getByRole("button", { name: "Retirer" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Tu ne fais que lire cette session : le document ne se retire pas d'ici.");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("who only reads downloads, without any gesture", async () => {
    stub({ page: { ...PAGE, can_write: false, sessions: [] } });
    renderPage();
    await screen.findByTestId("documents-count");
    expect(screen.getAllByRole("link", { name: /^Télécharger / })).toHaveLength(3);
    expect(screen.queryByRole("button", { name: "Ajouter des documents" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /^Renommer / })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /^Retirer / })).not.toBeInTheDocument();
  });

  it("the empty state carries the action", async () => {
    stub({ page: { ...PAGE, total: 0, groups: [] } });
    renderPage();
    const empty = await screen.findByTestId("documents-empty");
    expect(empty).toHaveTextContent("Aucun document pour cette formation");
    expect(screen.getByTestId("documents-count")).toHaveTextContent("Aucun document");
    fireEvent.click(within(empty).getByRole("button", { name: "Ajouter des documents" }));
    expect(screen.getByTestId("document-form")).toBeInTheDocument();
  });

  it("an unknown session says so", async () => {
    stub();
    renderPage("/academy/sessions/999/documents");
    expect(await screen.findByText("Cette session est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
