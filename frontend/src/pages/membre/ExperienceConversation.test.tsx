import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FilExperience } from "../../api/memberExperience";
import { repondreSommaireVide } from "../../test/sommaireVide";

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

const FIL: FilExperience = {
  id: 5,
  activity_id: 7,
  title: "Messages avec Lou INSCRITE",
  subtitle: "Greffer ses fruitiers · Samedi 13 mars 2027",
  back: { label: "Retour à la session", href: "/app/member/experience/7" },
  empty: "Aucun message échangé pour l'instant.",
  messages: [
    {
      id: 1,
      direction: "to_trainer",
      author: "Lou INSCRITE",
      date: "08 oct. 10h00",
      subject: "Question",
      body: "Faut-il des gants ?",
      attachments: "1 pièce jointe transmise par email",
    },
  ],
  form: {
    title: "Nouveau message",
    hint: "Ton message part à Lou INSCRITE par la messagerie Semisto.",
    subject_label: "Objet (facultatif)",
    body_label: "Message",
    send_label: "Envoyer",
    no_email: null,
  },
};

type Appel = { url: string; method: string; body: unknown };

function stubFetch(fil: FilExperience | number, ecrire?: { status: number; json: unknown }) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET") {
        appels.push({ url, method: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        return Promise.resolve(new Response(JSON.stringify(ecrire?.json ?? {}), { status: ecrire?.status ?? 200 }));
      }
      if (typeof fil === "number") return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: fil }));
      return Promise.resolve(new Response(JSON.stringify({ experience_conversation: fil }), { status: 200 }));
    }),
  );
  return appels;
}

function renderAt(chemin: string) {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: [chemin] })} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Le fil relais avec un inscrit", () => {
  it("les messages reçus et envoyés, le retour à la session", async () => {
    stubFetch(FIL);
    renderAt("/member/experience/7/messages/5");
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Messages avec Lou INSCRITE"));
    expect(screen.getByRole("link", { name: "← Retour à la session" }).getAttribute("href")).toBe("/member/experience/7");
    const m = screen.getByTestId("experience-message");
    expect(m.getAttribute("data-direction")).toBe("to_trainer");
    expect(m.textContent).toContain("Faut-il des gants ?");
    expect(m.textContent).toContain("1 pièce jointe transmise par email");
  });

  it("écrire : le message est exigé, puis l'envoi, l'annonce et le fil relu", async () => {
    const relu = {
      ...FIL,
      messages: [
        ...FIL.messages,
        { id: 2, direction: "to_participant" as const, author: "Toi", date: "08 oct. 10h05", subject: null, body: "Oui.", attachments: null },
      ],
    };
    const appels = stubFetch(FIL, { status: 201, json: { experience_conversation: relu, notice: "Message envoyé à Lou INSCRITE." } });
    renderAt("/member/experience/7/messages/5");
    const bloc = await screen.findByTestId("experience-ecrire");
    const message = within(bloc).getByLabelText("Message");
    fireEvent.click(within(bloc).getByRole("button", { name: "Envoyer" }));
    expect((await within(bloc).findByRole("alert")).textContent).toBe("Écris un message.");
    expect(document.activeElement).toBe(message);
    expect(message.getAttribute("aria-invalid")).toBe("true");
    expect(appels).toHaveLength(0);

    fireEvent.change(message, { target: { value: "Oui." } });
    fireEvent.click(within(bloc).getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(screen.getByTestId("experience-fil-annonce").textContent).toBe("Message envoyé à Lou INSCRITE."));
    expect(appels).toEqual([{ url: expect.stringMatching(/\/my\/experience\/7\/messages\/5$/), method: "POST", body: { subject: "", body: "Oui." } }]);
    expect(screen.getAllByTestId("experience-message")).toHaveLength(2);
    expect((message as HTMLTextAreaElement).value).toBe("");
  });

  it("un inscrit sans e-mail : la phrase, pas de formulaire ; un fil qui n'est pas le mien est introuvable", async () => {
    stubFetch({ ...FIL, messages: [], form: { ...FIL.form, no_email: "Cet inscrit n'a pas d'adresse email." } });
    renderAt("/member/experience/7/messages/5");
    expect((await screen.findByTestId("experience-sans-email")).textContent).toBe("Cet inscrit n'a pas d'adresse email.");
    expect(screen.queryByRole("button", { name: "Envoyer" })).toBeNull();
    expect(screen.getByText("Aucun message échangé pour l'instant.")).toBeTruthy();
    cleanup();
    vi.unstubAllGlobals();

    stubFetch(404);
    renderAt("/member/experience/7/messages/99");
    expect(await screen.findByRole("heading", { level: 1, name: /introuvable/i })).toBeTruthy();
  });
});
