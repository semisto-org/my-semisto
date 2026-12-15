import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const commentaire = (id: number, body_html: string) => ({
  id, body_html, auteur: { id: 2, name: "Noé Petit" }, created_at: "2026-12-01T10:00:00Z", nature: "internal", note_vocale: null,
});

function renderPage({ clos = false, writable = true } = {}) {
  const commentaires = [commentaire(90, "<p>Déjà là</p>")];
  const postes: unknown[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      if (url.endsWith("/recordings/80/comments") && init.method === "POST") {
        postes.push(JSON.parse(String(init.body)));
        commentaires.push(commentaire(91, "<p>Tout neuf</p>"));
        return Promise.resolve(new Response("{}", { status: 201 }));
      }
      const fichier = {
        id: 80, title: "plan.zip", caption: null, parent_id: 71, writable, comments_closed: clos,
        file: { url: "/plan.zip", content_type: "application/zip" },
        commentaires, commentaires_clos: clos, boosts: [], abonnes: [], abonne: false, references: [],
      };
      const corps = url.endsWith("/me") ? ME : /bibliotheque\/uploads\/80$/.test(url) ? { upload: fichier } : null;
      return Promise.resolve(new Response(JSON.stringify(corps ?? {}), { status: corps ? 200 : 404 }));
    }),
  );
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: ["/bibliotheque/fichiers/80"] })} />
    </QueryClientProvider>,
  );
  return postes;
}

describe("Bibliothèque : les commentaires d'un fichier", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("s'écrivent dans l'éditeur riche des autres pages, et le fil se recharge", async () => {
    const postes = renderPage();
    const fil = await screen.findByRole("region", { name: "Commentaires" });
    expect(within(fil).getByText("Déjà là")).toBeInTheDocument();
    expect(within(fil).getByRole("button", { name: "Liste à puces" })).toBeInTheDocument();

    const champ = within(fil).getByRole("textbox", { name: "Ajouter un commentaire" });
    champ.innerHTML = "<p>Tout neuf</p>";
    fireEvent.input(champ);
    fireEvent.click(within(fil).getByRole("button", { name: "Commenter" }));

    expect(await within(fil).findByText("Tout neuf", { selector: "li *" })).toBeInTheDocument();
    expect(postes).toEqual([{ body: "<p>Tout neuf</p>" }]);
  });

  it("clos : plus d'éditeur, une phrase le dit", async () => {
    renderPage({ clos: true });
    expect(await screen.findByText("Les commentaires sont clos.")).toBeInTheDocument();
    expect(screen.queryByRole("textbox", { name: "Ajouter un commentaire" })).toBeNull();
  });
});

// jsdom does not apply the stylesheet: the markers Tailwind's reset strips are checked in the source.
it("l'éditeur de document montre les puces et les numéros", () => {
  const css = readFileSync(resolve(process.cwd(), "src/styles/collab-editor.css"), "utf8");
  expect(css).toMatch(/\.tn-collab-field ul \{ list-style: disc; \}/);
  expect(css).toMatch(/\.tn-collab-field ol \{ list-style: decimal; \}/);
});
