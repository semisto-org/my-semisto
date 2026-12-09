import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { NoteTab } from "../api/myNotes";
import { attendreFocus } from "../test/attentes";

// Fictitious person.
const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const tab = (id: number, title: string, position: number, body = ""): NoteTab => ({ id, title, position, body, updated_at: null, editable_here: true });

// A v1 note: a Lexxy checklist and an attachment, which the app's editor would strip.
const V1_HTML =
  '<p>Avant l\'hiver</p><ul><li role="checkbox" aria-checked="true">Pailler les buttes</li><li role="checkbox" aria-checked="false">Tailler les haies</li></ul>' +
  '<figure class="attachment"><img src="/rails/active_storage/blobs/plan.png" alt="plan"></figure>';
const v1Tab = (): NoteTab => ({ ...tab(1, "Mes notes", 0, V1_HTML), editable_here: false, html: V1_HTML });

type Call = { url: string; method: string; body: unknown };

// A small server: it keeps the tabs and answers each gesture as the API does.
function serve(fail: Record<string, [number, unknown]> = {}, first = tab(1, "Mes notes", 0, "<p>Commander du BRF</p>")) {
  let tabs = [first, tab(2, "Pépinière", 1, "<p>Bouturer le sureau</p>")];
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : null;
      calls.push({ url, method, body });
      const json = (data: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(data), { status }));
      if (url.endsWith("/me")) return json(ME);
      const f = fail[`${method} ${url}`];
      if (f) return json(f[1], f[0]);
      const renumber = () => (tabs = tabs.map((t, position) => ({ ...t, position })));
      if (url === "/api/v1/my/notes" && method === "GET") return json({ note: tabs[0], tabs });
      if (url === "/api/v1/my/notes" && method === "PUT") {
        tabs = tabs.map((t) => (t.id === body.id ? { ...t, body: body.body } : t));
        return json({ note: tabs.find((t) => t.id === body.id) });
      }
      if (url === "/api/v1/my/notes/tabs" && method === "POST") {
        const added = tab(9, "Nouvelle note", tabs.length);
        tabs = [...tabs, added];
        return json({ note: added }, 201);
      }
      const one = url.match(/\/my\/notes\/tabs\/(\d+)(\/move)?$/);
      if (one) {
        const id = Number(one[1]);
        if (one[2]) {
          const moved = tabs.find((t) => t.id === id)!;
          tabs = tabs.filter((t) => t !== moved);
          tabs.splice(body.position, 0, moved);
          renumber();
          return json({ tabs });
        }
        if (method === "DELETE") {
          tabs = tabs.filter((t) => t.id !== id);
          renumber();
          return json({ tabs });
        }
        tabs = tabs.map((t) => (t.id === id ? { ...t, title: body.title } : t));
        return json({ note: tabs.find((t) => t.id === id) });
      }
      return json({}, 404);
    }),
  );
  return calls;
}

const writes = (calls: Call[]) => calls.filter((c) => c.method !== "GET").map(({ url, method, body }) => ({ url, method, body }));

function renderPage(path = "/notes") {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const said = () => screen.getByTestId("notes-status");

describe("Mes notes", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    window.localStorage.clear();
  });

  it("the tabs, the first one open in its editor; arrows move between tabs, and the address remembers", async () => {
    serve();
    const router = renderPage();
    const first = await screen.findByRole("tab", { name: "Mes notes" });
    expect(first).toHaveAttribute("aria-selected", "true");
    // Arrivé sur la page, le focus est au titre, pas sur BODY.
    expect(screen.getByRole("heading", { level: 1, name: "Mes notes" })).toHaveFocus();
    expect(screen.getByRole("tablist", { name: "Mes notes, par onglet" })).toBeInTheDocument();
    const panel = screen.getByRole("tabpanel", { name: "Mes notes" });
    expect(within(panel).getByRole("textbox", { name: "Mes notes" })).toHaveTextContent("Commander du BRF");

    first.focus();
    fireEvent.keyDown(first, { key: "ArrowRight" });
    const second = screen.getByRole("tab", { name: "Pépinière" });
    await waitFor(() => expect(second).toHaveFocus());
    expect(second).toHaveAttribute("aria-selected", "true");
    expect(screen.getByRole("textbox", { name: "Pépinière" })).toHaveTextContent("Bouturer le sureau");
    expect(router.state.location.search).toBe("?tab=2");
  });

  it("typing saves after a pause, and leaving the tab sends what was still due", async () => {
    const calls = serve();
    renderPage();
    const editor = await screen.findByRole("textbox", { name: "Mes notes" });
    editor.innerHTML = "<p>Commander du BRF et des piquets</p>";
    fireEvent.input(editor);
    await waitFor(() => expect(writes(calls)).toEqual([{ url: "/api/v1/my/notes", method: "PUT", body: { id: 1, body: "<p>Commander du BRF et des piquets</p>" } }]), {
      timeout: 3000,
    });

    const again = screen.getByRole("textbox", { name: "Mes notes" });
    again.innerHTML = "<p>Tout de suite</p>";
    fireEvent.input(again);
    fireEvent.click(screen.getByRole("tab", { name: "Pépinière" }));
    await waitFor(() => expect(writes(calls).at(-1)).toEqual({ url: "/api/v1/my/notes", method: "PUT", body: { id: 1, body: "<p>Tout de suite</p>" } }));
    // Coming back, the tab shows what was written.
    fireEvent.click(screen.getByRole("tab", { name: "Mes notes" }));
    expect(await screen.findByRole("textbox", { name: "Mes notes" })).toHaveTextContent("Tout de suite");
  });

  it("a note with checklist, attached file, table and highlight opens in the editor and is saved without loss", async () => {
    const RICH =
      '<p>Avant l\'hiver</p><ul><li role="checkbox" aria-checked="true">Pailler les buttes</li><li role="checkbox" aria-checked="false">Tailler les haies</li></ul>' +
      '<action-text-attachment sgid="BAhsgid" filename="plan.txt" filesize="4" content-type="text/plain"></action-text-attachment>' +
      '<table><tbody><tr><th>Arbre</th><th>Nombre</th></tr><tr><td>Pommier</td><td>3</td></tr></tbody></table>' +
      '<p><mark style="background-color: rgba(229, 223, 6, 0.3)">à surveiller</mark></p>';
    const calls = serve({}, tab(1, "Mes notes", 0, RICH));
    renderPage();
    const panel = await screen.findByRole("tabpanel", { name: "Mes notes" });
    const editor = await within(panel).findByRole("textbox", { name: "Mes notes" });
    expect(within(panel).queryByTestId("notes-readonly")).toBeNull();
    expect(editor.querySelectorAll("li[role=checkbox]")).toHaveLength(2);
    expect(editor.querySelector("li[aria-checked=true]")).toHaveTextContent("Pailler les buttes");
    expect(editor.querySelector("table")).toHaveTextContent("Pommier");
    expect(editor.querySelector("mark")).toHaveTextContent("à surveiller");
    expect(screen.getByText("plan.txt (4 octets)")).toBeInTheDocument();

    // Ticking the second task saves the whole note: nothing else changes.
    const second = editor.querySelectorAll("li[role=checkbox]")[1] as HTMLElement;
    fireEvent.click(second);
    await waitFor(() => expect(writes(calls)).toHaveLength(1), { timeout: 3000 });
    const sent = String((writes(calls)[0]!.body as { body: string }).body);
    expect(sent).toContain('<li role="checkbox" aria-checked="true">Tailler les haies</li>');
    expect(sent).toContain('<li role="checkbox" aria-checked="true">Pailler les buttes</li>');
    expect(sent).toContain('<action-text-attachment sgid="BAhsgid"');
    expect(sent).toContain("<table><tbody><tr><th>Arbre</th><th>Nombre</th></tr><tr><td>Pommier</td><td>3</td></tr></tbody></table>");
    expect(sent).toContain('<mark style="background-color: rgba(229, 223, 6, 0.3)">à surveiller</mark>');
  });

  it("a v1 note with a checklist and an attachment opens read-only, sends nothing, and points to the v1 screen", async () => {
    const calls = serve({}, v1Tab());
    renderPage();
    const panel = await screen.findByRole("tabpanel", { name: "Mes notes" });
    const body = await within(panel).findByTestId("notes-readonly-body");
    expect(body).toHaveTextContent("☑ Pailler les buttes");
    expect(body).toHaveTextContent("☐ Tailler les haies");
    expect(within(panel).queryByRole("textbox")).toBeNull();
    const link = within(panel).getByRole("link", { name: "Modifier dans l'ancienne version" });
    expect(link).toHaveAttribute("href", "/my/notes?ancienne=1&tab=1");
    expect(link).toHaveAccessibleDescription(/mise en forme que l'éditeur de l'app ne sait pas encore garder/);

    // Typing anywhere, then leaving the tab and coming back: nothing is written.
    fireEvent.input(body);
    fireEvent.click(screen.getByRole("tab", { name: "Pépinière" }));
    await screen.findByRole("textbox", { name: "Pépinière" });
    fireEvent.click(screen.getByRole("tab", { name: "Mes notes" }));
    await screen.findByTestId("notes-readonly-body");
    await new Promise((r) => setTimeout(r, 1000));
    expect(writes(calls)).toEqual([]);
  });

  it("a new tab opens ready to be named; a blank name is refused on the field, then the name is saved", async () => {
    const calls = serve();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Nouvel onglet" }));
    const name = await screen.findByRole("textbox", { name: "Nom de l'onglet" });
    await waitFor(() => expect(name).toHaveFocus());
    expect(screen.getByRole("tab", { name: "Nouvelle note" })).toHaveAttribute("aria-selected", "true");

    fireEvent.change(name, { target: { value: "   " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Donne un nom à l'onglet.");
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(name).toHaveAccessibleDescription("Donne un nom à l'onglet.");

    fireEvent.change(name, { target: { value: "Idées de haies" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    const renamed = await screen.findByRole("tab", { name: "Idées de haies" });
    await waitFor(() => expect(renamed).toHaveFocus());
    await waitFor(() => expect(said()).toHaveTextContent("Onglet renommé « Idées de haies »."));
    expect(writes(calls)).toEqual([
      { url: "/api/v1/my/notes/tabs", method: "POST", body: {} },
      { url: "/api/v1/my/notes/tabs/9", method: "PATCH", body: { title: "Idées de haies" } },
    ]);
  });

  it("delete asks first, named by its question; cancel keeps it, confirm removes it and opens the neighbour", async () => {
    const calls = serve();
    renderPage("/notes?tab=2");
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer" }));
    const question = "Supprimer l'onglet « Pépinière » et tout son contenu ? Cette action est définitive.";
    const confirm = screen.getByRole("group", { name: question });
    fireEvent.click(within(confirm).getByRole("button", { name: "Annuler" }));
    await attendreFocus("button", { name: "Supprimer" });
    expect(writes(calls)).toEqual([]);

    fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
    fireEvent.click(within(screen.getByRole("group", { name: question })).getByRole("button", { name: "Supprimer" }));
    const left = await screen.findByRole("tab", { name: "Mes notes" });
    await waitFor(() => expect(left).toHaveFocus());
    expect(screen.queryByRole("tab", { name: "Pépinière" })).toBeNull();
    await waitFor(() => expect(said()).toHaveTextContent("Onglet « Pépinière » supprimé."));
    expect(writes(calls)).toEqual([{ url: "/api/v1/my/notes/tabs/2", method: "DELETE", body: null }]);
    // The last tab offers no delete.
    expect(screen.queryByRole("button", { name: "Supprimer" })).toBeNull();
  });

  it("reorder by keyboard or by dragging, said each time", async () => {
    const calls = serve();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Déplacer à droite" }));
    await waitFor(() => expect(said()).toHaveTextContent("« Mes notes » déplacé en position 2 sur 2."));
    expect(screen.getAllByRole("tab").map((t) => t.textContent)).toEqual(["Pépinière", "Mes notes"]);
    // At the end, the focus stays on a gesture that still works.
    await attendreFocus("button", { name: "Déplacer à gauche" });
    expect(screen.getByRole("button", { name: "Déplacer à droite" })).toHaveAttribute("aria-disabled", "true");

    const data = new Map<string, string>();
    const dataTransfer = { setData: (k: string, v: string) => data.set(k, v), getData: (k: string) => data.get(k) ?? "" };
    fireEvent.dragStart(screen.getByRole("tab", { name: "Mes notes" }), { dataTransfer });
    fireEvent.drop(screen.getByRole("tab", { name: "Pépinière" }), { dataTransfer });
    await waitFor(() => expect(screen.getAllByRole("tab").map((t) => t.textContent)).toEqual(["Mes notes", "Pépinière"]));
    expect(writes(calls).map((c) => c.body)).toEqual([{ position: 1 }, { position: 0 }]);
  });

  it("a failed save is said without taking the caret", async () => {
    serve({ "PUT /api/v1/my/notes": [500, { error: { code: "unknown" } }] });
    renderPage();
    const editor = await screen.findByRole("textbox", { name: "Mes notes" });
    editor.focus();
    editor.innerHTML = "<p>Premier jet</p>";
    fireEvent.input(editor);
    expect(await screen.findByTestId("notes-save-error", {}, { timeout: 3000 })).toHaveTextContent("Impossible d'enregistrer pour l'instant");
    expect(document.activeElement).toBe(editor);
  });

  it("the navigation leads to Mes notes", async () => {
    serve();
    renderPage();
    await screen.findByRole("tab", { name: "Mes notes" });
    for (const link of screen.getAllByRole("link", { name: "Mes notes" })) expect(link).toHaveAttribute("href", "/notes");
  });
});
