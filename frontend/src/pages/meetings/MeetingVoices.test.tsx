import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { counter, timestamp } from "./MeetingVoices";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const ATTRIBUTION = {
  transcript: {
    id: 5, audio_attached: true, voices_total: 2, voices_attributed: 0,
    speakers: [
      { id: 11, label: "speaker_0", voice_label: "Voix A", user_id: null, contact_id: null, display_name: "Voix A", attributed: false, recognized: false },
      { id: 12, label: "speaker_1", voice_label: "Voix B", user_id: null, contact_id: null, display_name: "Voix B", attributed: false, recognized: true },
    ],
    lines: [
      { speaker: "speaker_0", speaker_name: "Voix A", text: "On commence par le budget.", start: 12 },
      { speaker: "speaker_1", speaker_name: "Voix B", text: "Le devis est arrivé.", start: 3725 },
    ],
  },
  people: [
    { value: "user:1", label: "Léa Martin", attended: true },
    { value: "user:2", label: "Tom Exemple", attended: false },
  ],
  contacts: [{ value: "contact:9", label: "Coralie Exemple" }],
  excerpts: { "11": [{ text: "On commence par le budget.", start: 12, rank: 0 }], "12": [{ text: "Le devis est arrivé.", start: 3725, rank: 1 }] },
};

type Call = { method: string; path: string; body: unknown };

function serve(refuse: Record<string, [number, string]> = {}, canWrite = true) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const path = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      if (method !== "GET") calls.push({ method, path, body: init.body ? JSON.parse(String(init.body)) : undefined });
      const refusal = refuse[`${method} ${path}`];
      if (refusal) return ok({ error: { code: refusal[1] } }, refusal[0]);
      if (path === "/recordings/40/transcript/attribution") return ok({ attribution: ATTRIBUTION });
      if (path === "/my/meetings/40") return ok({ meeting: { id: 40, title: "Réunion d'équipe", can_write: canWrite } });
      if (method === "PATCH" && path === "/recordings/40/transcript/voices") return ok({ transcript: ATTRIBUTION.transcript });
      if (method === "POST" && path === "/recordings/40/transcript/contact") return ok({ contact: { id: 77, display_name: "Jean Exemple" }, transcript: ATTRIBUTION.transcript });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return calls;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40/voices"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Attribuer les voix", () => {
  it("formats the timestamps and the counter", () => {
    expect(timestamp(83)).toBe("1:23");
    expect(timestamp(3725)).toBe("1:02:05");
    expect(counter(1, 3)).toBe("1 voix sur 3 attribuée");
    expect(counter(2, 3)).toBe("2 voix sur 3 attribuées");
  });

  it("names a voice from a searchable list, at once, and renames its lines", async () => {
    const calls = serve();
    renderPage();
    expect(await screen.findByRole("heading", { name: "Attribuer les voix", level: 1 })).toBeInTheDocument();
    expect(screen.getByTestId("voices-counter")).toHaveTextContent("0 voix sur 2 attribuée");
    expect(screen.getByTestId("voices-player")).toBeInTheDocument();
    const rows = screen.getAllByTestId("voices-row") as [HTMLElement, HTMLElement];
    const field = within(rows[0]).getByRole("combobox", { name: /Voix A/ });
    fireEvent.click(field);
    fireEvent.change(field, { target: { value: "tom" } });
    const options = within(rows[0]).getAllByRole("option");
    expect(options).toHaveLength(1);
    fireEvent.click(options[0]!);
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]).toEqual({ method: "PATCH", path: "/recordings/40/transcript/voices", body: { voices: { "11": "user:2" } } });
    expect(screen.getByTestId("voices-counter")).toHaveTextContent("1 voix sur 2 attribuée");
    expect(screen.getAllByTestId("voices-line-speaker")[0]).toHaveTextContent("Tom Exemple");
    await waitFor(() => expect(within(rows[0]).getByTestId("voices-state")).toHaveTextContent("enregistré"));
  });

  it("puts the previous choice back when the server refuses", async () => {
    serve({ "PATCH /recordings/40/transcript/voices": [422, "not_a_participant"] });
    renderPage();
    const rows = (await screen.findAllByTestId("voices-row")) as [HTMLElement, HTMLElement];
    const field = within(rows[0]).getByRole("combobox", { name: /Voix A/ });
    fireEvent.click(field);
    fireEvent.click(within(rows[0]).getByRole("option", { name: /Léa Martin/ }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Cette personne ne fait pas partie du hub.");
    expect(screen.getByTestId("voices-counter")).toHaveTextContent("0 voix sur 2 attribuée");
  });

  it("adds a person without an account with labelled fields and gives her the voice", async () => {
    const calls = serve();
    renderPage();
    const rows = (await screen.findAllByTestId("voices-row")) as [HTMLElement, HTMLElement];
    const form = within(within(rows[1] as HTMLElement).getByTestId("voices-add-person"));
    fireEvent.click(form.getByRole("button", { name: "Ajouter et attribuer" }));
    const name = form.getByLabelText("Nom et prénom");
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(name).toHaveFocus();
    expect(calls).toHaveLength(0);
    fireEvent.change(name, { target: { value: "Jean Exemple" } });
    fireEvent.change(form.getByLabelText("E-mail (facultatif)"), { target: { value: "jean@exemple.org" } });
    fireEvent.click(form.getByRole("button", { name: "Ajouter et attribuer" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]).toEqual({ method: "POST", path: "/recordings/40/transcript/contact", body: { speaker_id: 12, full_name: "Jean Exemple", email: "jean@exemple.org" } });
    await waitFor(() => expect(screen.getByTestId("voices-counter")).toHaveTextContent("1 voix sur 2 attribuée"));
    expect(screen.getAllByTestId("voices-line-speaker")[1]).toHaveTextContent("Jean Exemple");
  });

  it("attaches a refused e-mail to the e-mail field", async () => {
    serve({ "POST /recordings/40/transcript/contact": [422, "invalid"] });
    renderPage();
    const rows = (await screen.findAllByTestId("voices-row")) as [HTMLElement, HTMLElement];
    const form = within(rows[1]!.querySelector<HTMLElement>("[data-testid=voices-add-person]")!);
    fireEvent.change(form.getByLabelText("Nom et prénom"), { target: { value: "Jean Exemple" } });
    const email = form.getByLabelText("E-mail (facultatif)");
    fireEvent.change(email, { target: { value: "pas-une-adresse" } });
    fireEvent.click(form.getByRole("button", { name: "Ajouter et attribuer" }));
    await waitFor(() => expect(email).toHaveAttribute("aria-invalid", "true"));
    expect(email).toHaveFocus();
    expect(email.getAttribute("aria-describedby")).toBe(form.getByRole("alert").id);
    expect(form.getByLabelText("Nom et prénom")).not.toHaveAttribute("aria-invalid");
  });

  it("only reads and listens when the reader does not write in the project", async () => {
    serve({}, false);
    renderPage();
    const rows = (await screen.findAllByTestId("voices-row")) as [HTMLElement, HTMLElement];
    expect(screen.getByTestId("voices-player")).toBeInTheDocument();
    expect(screen.queryByRole("combobox")).toBeNull();
    expect(screen.queryByTestId("voices-add-person")).toBeNull();
    expect(within(rows[0]).getByTestId("voices-readonly")).toHaveTextContent("pas encore attribuée");
  });
});
