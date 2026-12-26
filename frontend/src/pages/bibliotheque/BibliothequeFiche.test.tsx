import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";

// La fiche d'un fichier (détails, précédent / suivant, gestes) et la corbeille
// de la Bibliothèque, d'après les Documents de Claudy.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }], grants: [],
  },
};

const FICHIER = {
  id: 80, title: "Budget.pdf", caption: null, parent_id: 71, writable: true,
  file: { filename: "budget-final-v3.pdf", byte_size: 2048, content_type: "application/pdf", download_url: "https://exemple.org/dl/80", preview_url: "https://exemple.org/voir/80" },
  versions: [{ id: 1, filename: "budget-v2.pdf", created_at: "2026-11-01T10:00:00Z", author: "Tom", byte_size: 1000 }],
  created_at: "2026-11-16T10:00:00Z", creator: { id: 2, name: "Tom" },
  folder: { id: 71, title: "Gouvernance", path: ["Bibliothèque"] },
  breadcrumb: [{ id: 70, title: "Bibliothèque" }, { id: 71, title: "Gouvernance" }],
  access: { folder: { id: 71, title: "Gouvernance" }, groups: [{ id: 5, name: "Bureau" }] },
  previous: { id: 79, title: "Annexe.pdf", type: "upload" }, next: { id: 81, title: "Charte", type: "document" },
  position: { index: 2, total: 3 },
  commentaires: [], boosts: [], abonnes: [], abonne: false, references: [],
};

const WORD = {
  ...FICHIER, title: "Contrat.docx", versions: [],
  file: { filename: "Contrat.docx", byte_size: 2048, content_type: "application/vnd.openxmlformats-officedocument.wordprocessingml.document", download_url: "https://exemple.org/dl/80" },
  pdf_conversion: { available: true, state: null as string | null },
};

const JETES = [
  { id: 60, title: "Vieux dossier", type: "vault", created_at: "2026-11-01T10:00:00Z", updated_at: "2026-11-01T10:00:00Z", trashed_at: "2026-12-10T10:00:00Z", folder: { id: 70, title: "Bibliothèque", path: [] } },
  { id: 61, title: "Brouillon.pdf", type: "upload", created_at: "2026-11-01T10:00:00Z", updated_at: "2026-11-01T10:00:00Z", trashed_at: "2026-12-12T10:00:00Z", folder: { id: 71, title: "Gouvernance", path: ["Bibliothèque"] }, file: { byte_size: 4096 } },
];

type Appel = { chemin: string; corps: unknown };

function renderPage(entree: string, fichiers: unknown[] = [FICHIER]) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const chemin = url.replace(/^.*\/api\/v1/, "");
      if ((init.method ?? "GET") !== "GET") appels.push({ chemin, corps: JSON.parse(String(init.body ?? "{}")) });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return json(ME);
      if (chemin === "/my/library/uploads/80") return json({ upload: fichiers.length > 1 ? fichiers.shift() : fichiers[0] });
      if (chemin === "/my/library/uploads/80/convert_to_pdf") return json({ upload: { ...WORD, pdf_conversion: { available: true, state: "pending" } } }, 202);
      if (chemin === "/my/library/trash") return json({ items: JETES });
      if (chemin === "/my/library/restore") return json({ restored: [] });
      if (chemin === "/my/library/purge") return json({ purged: [61] });
      if (chemin === "/my/library/folders") return json({ folders: [] });
      return json({ error: { code: "not_found" } }, 404);
    }),
  );
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return { appels, router };
}

describe("Bibliothèque : la fiche d'un fichier", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("dit ce qu'il est, où il vit, qui l'a ajouté et qui le voit", async () => {
    renderPage("/bibliotheque/fichiers/80");
    const details = await screen.findByRole("region", { name: "Détails" });
    expect(within(details).getByText("2 Ko")).toBeInTheDocument();
    expect(within(details).getByText("PDF")).toBeInTheDocument();
    expect(within(details).getByRole("link", { name: "Gouvernance" })).toHaveAttribute("href", "/bibliotheque/dossiers/71");
    expect(within(details).getByText(/16 nov.* par Tom/)).toBeInTheDocument();
    expect(within(details).getByText("budget-final-v3.pdf")).toBeInTheDocument();
    expect(within(details).getByText("réservé à Bureau")).toBeInTheDocument();
    expect(within(details).getByText("1 version précédente")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Télécharger" })).toHaveAttribute("href", "https://exemple.org/dl/80");
    expect(screen.getByRole("link", { name: "Ouvrir à part" })).toHaveAttribute("target", "_blank");
    const fil = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(fil).getByRole("link", { name: "Gouvernance" })).toHaveAttribute("href", "/bibliotheque/dossiers/71");
  });

  it("passe au voisin par les flèches, à l'écran comme au clavier", async () => {
    const { router } = renderPage("/bibliotheque/fichiers/80");
    expect(await screen.findByText("2 sur 3")).toBeInTheDocument();
    fireEvent.keyDown(window, { key: "ArrowRight" });
    expect(router.state.location.pathname).toBe("/bibliotheque/documents/81");
  });

  it("le bouton précédent mène au fichier d'avant", async () => {
    const { router } = renderPage("/bibliotheque/fichiers/80");
    fireEvent.click(await screen.findByRole("button", { name: "Élément précédent" }));
    expect(router.state.location.pathname).toBe("/bibliotheque/fichiers/79");
  });

  it("mettre à la corbeille ramène au dossier", async () => {
    const { appels, router } = renderPage("/bibliotheque/fichiers/80");
    fireEvent.click(await screen.findByRole("button", { name: "Corbeille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/bibliotheque/dossiers/71"));
    expect(appels).toContainEqual({ chemin: "/my/library/trash", corps: { ids: [80] } });
  });
});

describe("Bibliothèque : convertir un fichier Word en PDF", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const PDF = {
    ...FICHIER, title: "Contrat.pdf", pdf_conversion: { available: false, state: null },
    versions: [{ id: 2, filename: "Contrat.docx", created_at: "2026-12-26T10:00:00Z", author: "Léa", byte_size: 2048, download_url: "https://exemple.org/dl/v2" }],
  };

  it("lance la conversion, attend le PDF et garde le Word à télécharger", async () => {
    const { appels } = renderPage("/bibliotheque/fichiers/80", [WORD, PDF]);
    fireEvent.click(await screen.findByRole("button", { name: "Convertir en PDF" }));
    expect(await screen.findByRole("button", { name: "Conversion en cours…" })).toBeDisabled();
    expect(appels).toContainEqual({ chemin: "/my/library/uploads/80/convert_to_pdf", corps: {} });
    expect(await screen.findByText(/^Converti en PDF\./, {}, { timeout: 4000 })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Convertir|Conversion/ })).toBeNull();
    expect(screen.getByText("Contrat.docx", { selector: "a span" }).closest("a")).toHaveAttribute("href", "https://exemple.org/dl/v2");
  });

  it("dit l'échec et laisse réessayer", async () => {
    renderPage("/bibliotheque/fichiers/80", [{ ...WORD, pdf_conversion: { available: true, state: "failed" } }]);
    expect(await screen.findByRole("alert")).toHaveTextContent("Le fichier Word est intact.");
    expect(screen.getByRole("button", { name: "Réessayer la conversion" })).toBeEnabled();
  });

  it("n'est pas proposée à qui ne peut que lire, ni pour un autre fichier", async () => {
    renderPage("/bibliotheque/fichiers/80", [{ ...WORD, writable: false }]);
    await screen.findByRole("region", { name: "Détails" });
    expect(screen.queryByRole("button", { name: "Convertir en PDF" })).toBeNull();
    cleanup();
    renderPage("/bibliotheque/fichiers/80");
    await screen.findByRole("region", { name: "Détails" });
    expect(screen.queryByRole("button", { name: "Convertir en PDF" })).toBeNull();
  });
});

describe("Bibliothèque : la corbeille", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("restaure un élément dans son dossier", async () => {
    const { appels } = renderPage("/bibliotheque/corbeille");
    expect(await screen.findByText("Vieux dossier")).toBeInTheDocument();
    expect(screen.getByText(/Dossier, avec ce qu'il contient/)).toBeInTheDocument();
    fireEvent.click(screen.getAllByRole("button", { name: "Restaurer" })[1]!);
    expect(await screen.findByText("« Brouillon.pdf » est revenu dans « Gouvernance ».")).toBeInTheDocument();
    expect(appels).toContainEqual({ chemin: "/my/library/restore", corps: { ids: [61] } });
  });

  it("supprime définitivement après confirmation, et vide la corbeille", async () => {
    const { appels } = renderPage("/bibliotheque/corbeille");
    fireEvent.click((await screen.findAllByRole("button", { name: "Supprimer définitivement" }))[1]!);
    const modale = screen.getByRole("alertdialog", { name: "Supprimer « Brouillon.pdf » définitivement ?" });
    fireEvent.click(within(modale).getByRole("button", { name: "Supprimer définitivement" }));
    expect(await screen.findByText("1 élément supprimé définitivement.")).toBeInTheDocument();
    expect(appels).toContainEqual({ chemin: "/my/library/purge", corps: { ids: [61] } });

    fireEvent.click(screen.getByRole("button", { name: "Vider la corbeille" }));
    fireEvent.click(within(screen.getByRole("alertdialog", { name: "Vider la corbeille ?" })).getByRole("button", { name: "Vider la corbeille" }));
    await waitFor(() => expect(appels).toContainEqual({ chemin: "/my/library/purge", corps: { all: true } }));
  });
});
