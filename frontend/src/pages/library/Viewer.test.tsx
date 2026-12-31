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

const comment = (id: number, body_html: string) => ({
  id, body_html, author: { id: 2, name: "Noé Petit" }, created_at: "2026-12-01T10:00:00Z", nature: "internal", voice_note: null,
});

function renderPage() {
  const comments = [comment(90, "<p>Déjà là</p>")];
  const lineItems: unknown[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      if (url.endsWith("/recordings/80/comments") && init.method === "POST") {
        lineItems.push(JSON.parse(String(init.body)));
        comments.push(comment(91, "<p>Tout neuf</p>"));
        return Promise.resolve(new Response("{}", { status: 201 }));
      }
      const file = {
        id: 80, title: "plan.zip", caption: null, parent_id: 71, writable: true,
        file: { url: "/plan.zip", content_type: "application/zip" },
        commentaires: comments, boosts: [], subscribers: [], abonne: false, references: [],
      };
      const body = url.endsWith("/me") ? ME : /library\/uploads\/80$/.test(url) ? { upload: file } : null;
      return Promise.resolve(new Response(JSON.stringify(body ?? {}), { status: body ? 200 : 404 }));
    }),
  );
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: ["/library/files/80"] })} />
    </QueryClientProvider>,
  );
  return lineItems;
}

describe("Bibliothèque : les commentaires d'un fichier", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("s'écrivent dans l'éditeur riche des autres pages, et le fil se recharge", async () => {
    const lineItems = renderPage();
    const thread = await screen.findByRole("region", { name: "Commentaires" });
    expect(within(thread).getByText("Déjà là")).toBeInTheDocument();
    expect(within(thread).getByRole("button", { name: "Liste à puces" })).toBeInTheDocument();

    const field = within(thread).getByRole("textbox", { name: "Ajouter un commentaire" });
    field.innerHTML = "<p>Tout neuf</p>";
    fireEvent.input(field);
    fireEvent.click(within(thread).getByRole("button", { name: "Commenter" }));

    expect(await within(thread).findByText("Tout neuf", { selector: "li *" })).toBeInTheDocument();
    expect(lineItems).toEqual([{ body: "<p>Tout neuf</p>" }]);
  });

  it("ni note vocale, ni clôture des commentaires", async () => {
    // L'enregistrement est possible ici : son absence ne vient pas du navigateur.
    vi.stubGlobal("MediaRecorder", class { static isTypeSupported() { return true; } });
    vi.stubGlobal("navigator", Object.assign(Object.create(navigator), { mediaDevices: { getUserMedia: vi.fn() } }));
    renderPage();
    expect(await screen.findByRole("button", { name: "Commenter" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Enregistrer une note vocale" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Clore les commentaires" })).toBeNull();
  });
});

// jsdom does not apply the stylesheet: the markers Tailwind's reset strips are checked in the source.
it("l'éditeur de document montre les puces et les numéros", () => {
  const css = readFileSync(resolve(process.cwd(), "src/styles/collab-editor.css"), "utf8");
  expect(css).toMatch(/\.tn-collab-field ul \{ list-style: disc; \}/);
  expect(css).toMatch(/\.tn-collab-field ol \{ list-style: decimal; \}/);
});
