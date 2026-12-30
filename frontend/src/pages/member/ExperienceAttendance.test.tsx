import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ExperienceAttendanceData } from "../../api/memberExperience";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const ATTENDANCES: ExperienceAttendanceData = {
  activity_id: 7,
  title: "Présences",
  subtitle: "Greffer ses fruitiers",
  back: { label: "Retour à la session", href: "/app/member/experience/7" },
  empty: null,
  not_yet: null,
  people_label: "Inscrits",
  entries: [
    { id: 11, label: "13 mars", long_label: "samedi 13 mars", open: true },
    { id: 12, label: "14 mars", long_label: "dimanche 14 mars", open: false },
  ],
  participants: [
    { id: 21, name: "Lou Inscrite", present: [11] },
    { id: 22, name: "Zoé Inscrite", present: [] },
  ],
  count: "1 présence cochée sur 2.",
  save_label: "Enregistrer les présences",
};

type Call = { url: string; method: string; body: unknown };

function stubFetch(p: ExperienceAttendanceData | number, write?: { status: number; json: unknown }) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET") {
        calls.push({ url, method: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        return Promise.resolve(new Response(JSON.stringify(write?.json ?? {}), { status: write?.status ?? 200 }));
      }
      if (typeof p === "number") return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: p }));
      return Promise.resolve(new Response(JSON.stringify({ experience_attendance: p }), { status: 200 }));
    }),
  );
  return calls;
}

function renderAt(path: string) {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: [path] })} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Les présences d'une session", () => {
  it("une case par inscrit et par séance, nommée des deux ; la séance à venir ne se coche pas encore", async () => {
    stubFetch(ATTENDANCES);
    renderAt("/member/experience/7/attendance");
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Présences"));
    expect(screen.getByRole("link", { name: "Retour à la session" }).getAttribute("href")).toBe("/member/experience/7");
    const zone = screen.getByRole("region", { name: "Tableau des présences, défilable" });
    expect(zone.getAttribute("tabindex")).toBe("0");
    const lou = screen.getByRole("checkbox", { name: "Lou Inscrite, samedi 13 mars" }) as HTMLInputElement;
    expect(lou.checked).toBe(true);
    expect((screen.getByRole("checkbox", { name: "Zoé Inscrite, samedi 13 mars" }) as HTMLInputElement).checked).toBe(false);
    expect((screen.getByRole("checkbox", { name: "Lou Inscrite, dimanche 14 mars" }) as HTMLInputElement).disabled).toBe(true);
    expect(
      within(zone)
        .getAllByRole("rowheader")
        .map((c) => c.textContent),
    ).toEqual(["Lou Inscrite", "Zoé Inscrite"]);
    expect(screen.getByText("1 présence cochée sur 2.")).toBeTruthy();
  });

  it("enregistrer envoie les cases cochées, annonce et relit ; un échec ou un refus se dit sur le bouton", async () => {
    const reread = {
      ...ATTENDANCES,
      participants: [
        { id: 21, name: "Lou Inscrite", present: [] },
        { id: 22, name: "Zoé Inscrite", present: [11] },
      ],
      count: "1 présence cochée sur 2.",
    };
    const calls = stubFetch(ATTENDANCES, { status: 200, json: { experience_attendance: reread, notice: "Présences enregistrées." } });
    renderAt("/member/experience/7/attendance");
    fireEvent.click(await screen.findByRole("checkbox", { name: "Lou Inscrite, samedi 13 mars" }));
    fireEvent.click(screen.getByRole("checkbox", { name: "Zoé Inscrite, samedi 13 mars" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer les présences" }));
    await waitFor(() => expect(screen.getByTestId("experience-presences-annonce").textContent).toBe("Présences enregistrées."));
    expect(calls).toEqual([{ url: expect.stringMatching(/\/my\/experience\/7\/attendance$/), method: "PUT", body: { present: ["11-22"] } }]);
    expect((screen.getByRole("checkbox", { name: "Zoé Inscrite, samedi 13 mars" }) as HTMLInputElement).checked).toBe(true);
    cleanup();
    vi.unstubAllGlobals();

    stubFetch(ATTENDANCES, { status: 500, json: {} });
    renderAt("/member/experience/7/attendance");
    const button = await screen.findByRole("button", { name: "Enregistrer les présences" });
    fireEvent.click(button);
    expect((await screen.findByRole("alert")).textContent).toBe("Les présences ne sont pas enregistrées : réessaie dans un instant.");
    expect(document.activeElement).toBe(button);
    cleanup();
    vi.unstubAllGlobals();

    const refusal = "Tu regardes My Semisto à la place d'un membre : agis en ton nom propre.";
    stubFetch(ATTENDANCES, { status: 403, json: { error: { code: "impersonation_refused", message: refusal } } });
    renderAt("/member/experience/7/attendance");
    const button2 = await screen.findByRole("button", { name: "Enregistrer les présences" });
    fireEvent.click(button2);
    expect((await screen.findByRole("alert")).textContent).toBe(refusal);
    expect(document.activeElement).toBe(button2);
  });

  it("avant le jour : la phrase et pas de bouton ; sans inscrit : la phrase seule ; une session qui n'est pas la mienne est introuvable", async () => {
    const before = {
      ...ATTENDANCES,
      not_yet: "Les présences se cochent à partir du jour de l'activité.",
      count: null,
      entries: [{ id: 12, label: "14 mars", long_label: "dimanche 14 mars", open: false }],
    };
    stubFetch(before);
    renderAt("/member/experience/7/attendance");
    expect((await screen.findByTestId("presences-pas-encore")).textContent).toBe("Les présences se cochent à partir du jour de l'activité.");
    expect(screen.queryByRole("button", { name: "Enregistrer les présences" })).toBeNull();
    cleanup();
    vi.unstubAllGlobals();

    stubFetch({ ...ATTENDANCES, empty: "Pas encore d'inscrit ou de séance.", participants: [] });
    renderAt("/member/experience/7/attendance");
    expect(await screen.findByText("Pas encore d'inscrit ou de séance.")).toBeTruthy();
    expect(screen.queryByRole("table")).toBeNull();
    cleanup();
    vi.unstubAllGlobals();

    stubFetch(404);
    renderAt("/member/experience/99/attendance");
    expect(await screen.findByRole("heading", { level: 1, name: /introuvable/i })).toBeTruthy();
  });
});
