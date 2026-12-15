import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "../App";
import type { NoteTab } from "../../api/myNotes";
import { NotesPanel } from "./NotesPanel";

// The Notes panel of the My Bar: one tab per personal note, the active one
// editable in place. Fictitious content only.

const tab = (id: number, title: string, position: number, body = "", editable = true): NoteTab => ({
  id, title, position, body, updated_at: null, editable_here: editable, html: editable ? undefined : body,
});

type Call = { url: string; method: string; body: unknown };

function serve(first = tab(1, "Mes notes", 0, "<p>Commander du BRF</p>")) {
  let tabs = [first, tab(2, "Academy", 1, "<p>Le cours de greffe</p>"), tab(3, "Terranova", 2, "<p>Le chantier</p>")];
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : null;
      calls.push({ url, method, body });
      const json = (data: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(data), { status }));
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
      const one = url.match(/\/my\/notes\/tabs\/(\d+)$/);
      if (one && method === "DELETE") {
        tabs = tabs.filter((t) => t.id !== Number(one[1])).map((t, position) => ({ ...t, position }));
        return json({ tabs });
      }
      if (one && method === "PATCH") {
        tabs = tabs.map((t) => (t.id === Number(one[1]) ? { ...t, title: body.title } : t));
        return json({ note: tabs.find((t) => t.id === Number(one[1])) });
      }
      return json({}, 404);
    }),
  );
  return calls;
}

const writes = (calls: Call[]) => calls.filter((c) => c.method !== "GET").map(({ url, method, body }) => ({ url, method, body }));

function renderPanel() {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <NotesPanel />
    </QueryClientProvider>,
  );
}

describe("Notes panel of the My Bar", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    window.localStorage.clear();
  });

  it("opens the remembered note, and each other note is a tab that loads its own text", async () => {
    window.localStorage.setItem("my-notes-tab", "2");
    serve();
    renderPanel();
    const academy = await screen.findByRole("tab", { name: "Academy" });
    expect(academy).toHaveAttribute("aria-selected", "true");
    expect(screen.getByRole("tablist", { name: "Mes notes, par onglet" })).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Academy" })).toHaveTextContent("Le cours de greffe");

    const active = screen.getByTestId("notes-tab-active");
    expect(within(active).getByRole("button", { name: "Renommer l'onglet" })).toBeInTheDocument();
    expect(within(active).getByRole("button", { name: "Supprimer l'onglet" })).toBeInTheDocument();
    expect(screen.getAllByRole("button", { name: "Renommer l'onglet" })).toHaveLength(1);

    fireEvent.click(screen.getByRole("tab", { name: "Terranova" }));
    expect(await screen.findByRole("textbox", { name: "Terranova" })).toHaveTextContent("Le chantier");
    expect(screen.getByRole("tab", { name: "Terranova" })).toHaveAttribute("aria-selected", "true");
    expect(window.localStorage.getItem("my-notes-tab")).toBe("3");
  });

  it("arrows move between tabs", async () => {
    serve();
    renderPanel();
    const first = await screen.findByRole("tab", { name: "Mes notes" });
    first.focus();
    fireEvent.keyDown(first, { key: "ArrowRight" });
    const second = screen.getByRole("tab", { name: "Academy" });
    await waitFor(() => expect(second).toHaveFocus());
    expect(second).toHaveAttribute("aria-selected", "true");
    expect(screen.getByRole("textbox", { name: "Academy" })).toHaveTextContent("Le cours de greffe");
  });

  it("typing saves after a pause, and leaving the tab sends what was still due", async () => {
    const calls = serve();
    renderPanel();
    const editor = await screen.findByRole("textbox", { name: "Mes notes" });
    editor.innerHTML = "<p>Commander du BRF et des piquets</p>";
    fireEvent.input(editor);
    await waitFor(
      () => expect(writes(calls)).toEqual([{ url: "/api/v1/my/notes", method: "PUT", body: { id: 1, body: "<p>Commander du BRF et des piquets</p>" } }]),
      { timeout: 3000 },
    );

    const again = screen.getByRole("textbox", { name: "Mes notes" });
    again.innerHTML = "<p>Tout de suite</p>";
    fireEvent.input(again);
    fireEvent.click(screen.getByRole("tab", { name: "Academy" }));
    await waitFor(() => expect(writes(calls).at(-1)).toEqual({ url: "/api/v1/my/notes", method: "PUT", body: { id: 1, body: "<p>Tout de suite</p>" } }));
    fireEvent.click(screen.getByRole("tab", { name: "Mes notes" }));
    expect(await screen.findByRole("textbox", { name: "Mes notes" })).toHaveTextContent("Tout de suite");
  });

  it("a new tab opens ready to be named; a blank name is refused, then the name is saved", async () => {
    const calls = serve();
    renderPanel();
    fireEvent.click(await screen.findByRole("button", { name: "Nouvel onglet" }));
    const name = await screen.findByRole("textbox", { name: "Nom de l'onglet" });
    await waitFor(() => expect(name).toHaveFocus());
    expect(screen.getByRole("tab", { name: "Nouvelle note" })).toHaveAttribute("aria-selected", "true");

    fireEvent.change(name, { target: { value: "   " } });
    fireEvent.blur(name);
    expect(await screen.findByRole("alert")).toHaveTextContent("Donne un nom à l'onglet.");
    expect(name).toHaveAttribute("aria-invalid", "true");

    fireEvent.change(name, { target: { value: "Idées de haies" } });
    fireEvent.blur(name);
    const renamed = await screen.findByRole("tab", { name: "Idées de haies" });
    await waitFor(() => expect(renamed).toHaveFocus());
    await waitFor(() => expect(screen.getByTestId("notes-status")).toHaveTextContent("Onglet renommé « Idées de haies »."));
    expect(writes(calls)).toEqual([
      { url: "/api/v1/my/notes/tabs", method: "POST", body: {} },
      { url: "/api/v1/my/notes/tabs/9", method: "PATCH", body: { title: "Idées de haies" } },
    ]);
  });

  it("delete asks first; cancel keeps the tab, confirm removes it and opens the neighbour", async () => {
    const calls = serve();
    renderPanel();
    fireEvent.click(await screen.findByRole("tab", { name: "Academy" }));
    fireEvent.click(screen.getByRole("button", { name: "Supprimer l'onglet" }));
    const question = "Supprimer l'onglet « Academy » et tout son contenu ? Cette action est définitive.";
    const confirm = screen.getByRole("group", { name: question });
    fireEvent.click(within(confirm).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Supprimer l'onglet" })).toHaveFocus());
    expect(writes(calls)).toEqual([]);

    fireEvent.click(screen.getByRole("button", { name: "Supprimer l'onglet" }));
    fireEvent.click(within(screen.getByRole("group", { name: question })).getByRole("button", { name: "Supprimer" }));
    const left = await screen.findByRole("tab", { name: "Mes notes" });
    await waitFor(() => expect(left).toHaveFocus());
    expect(screen.queryByRole("tab", { name: "Academy" })).toBeNull();
    await waitFor(() => expect(screen.getByTestId("notes-status")).toHaveTextContent("Onglet « Academy » supprimé."));
    expect(writes(calls)).toEqual([{ url: "/api/v1/my/notes/tabs/2", method: "DELETE", body: null }]);
  });

  it("a note the editor cannot keep is shown read-only and is never saved", async () => {
    const html = '<p>Avant l\'hiver</p><ul><li role="checkbox" aria-checked="true">Pailler</li></ul>';
    const calls = serve(tab(1, "Mes notes", 0, html, false));
    renderPanel();
    const body = await screen.findByTestId("notes-readonly-body");
    expect(body).toHaveTextContent("☑ Pailler");
    expect(screen.queryByRole("textbox")).toBeNull();
    fireEvent.click(screen.getByRole("tab", { name: "Academy" }));
    await screen.findByRole("textbox", { name: "Academy" });
    expect(writes(calls)).toEqual([]);
  });
});
