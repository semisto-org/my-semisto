import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { sendFile } from "../../api/directUpload";
import type { TrainerActivity, TrainerSpace } from "../../api/trainerSpace";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

vi.mock("../../api/directUpload", async (original) => ({
  ...(await original<typeof import("../../api/directUpload")>()),
  sendFile: vi.fn(async (file: File) => `signed-${file.name}`),
}));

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

const status = { key: "confirmed", label: "Confirmée", color: "#2D6A4F" };

const SPACE: TrainerSpace = {
  resources: [
    {
      hub: "Semisto Wallonie",
      folders: [
        { title: null, items: [{ id: 1, name: "Modèle PowerPoint", kind: "file", href: "/rails/active_storage/blobs/1/modele.pptx" }] },
        {
          title: "Logos",
          items: [
            { id: 2, name: "Charte en ligne", kind: "link", href: "https://exemple.org/charte" },
            { id: 3, name: "Fichier perdu", kind: "file", href: null },
          ],
        },
        { title: "Vide", items: [{ id: 4, name: "Autre perdu", kind: "file", href: null }] },
      ],
    },
  ],
  several_hubs: false,
  sections: [
    {
      key: "upcoming",
      label: "À venir",
      count: "(1)",
      activities: [
        {
          id: 7,
          name: "Taille des petits fruits",
          type: "Formation courte",
          status: status,
          dates: "6 nov. 2026",
          sessions: "2 séances",
          place: "Ferme du Bois",
          confirmed: "3 participant·es confirmé·es",
          href: "/app/member/trainer/7",
        },
      ],
    },
  ],
};

const doc = (id: number, name: string) => ({ id, name, meta: "Texte · 1 Ko", date: "4 nov. 2026", download_url: `/rails/active_storage/blobs/${id}/x.txt` });

const ACTIVITY: TrainerActivity = {
  id: 7,
  name: "Taille des petits fruits",
  type: "Formation courte",
  status: status,
  experience_href: null,
  dates: null,
  sessions: [
    {
      id: 1,
      line: "vendredi 6 novembre 2026, 10h",
      title: "Les outils",
      cancelled: false,
      album_url: "https://photos.exemple.org/un",
      album_input: "https://photos.exemple.org/un",
    },
    { id: 2, line: "vendredi 13 novembre 2026, 10h", title: null, cancelled: true, album_url: null, album_input: "" },
  ],
  places: ["Ferme du Bois, Namur"],
  seats: { confirmed: "3 participant·es confirmé·es", hint: "Inscrit·es et acompte reçu", capacity: "sur 12", awaiting: null },
  general_documents: [doc(1, "Programme")],
  session_documents: [{ session_id: 1, label: "Les outils · 6 nov. 2026", documents: [doc(2, "Fiche outils")] }],
  documents_empty: false,
  trainer_tools: { max_bytes: 200 * 1024 * 1024, sessions: [{ id: 1, label: "Les outils · 6 nov. 2026" }] },
  cannot_upload: null,
};

type Call = { url: string; method: string; body: unknown };

function stubFetch(read: (url: string) => { status: number; json: unknown }, write?: { status: number; json: unknown }) {
  const calls: Call[] = [];
  const readings: string[] = [];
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
      readings.push(url);
      const r = read(url);
      return Promise.resolve(new Response(JSON.stringify(r.json), { status: r.status }));
    }),
  );
  return { calls, readings };
}

function renderAt(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("L'Espace formateur", () => {
  it("les ressources par dossier, puis les activités que j'anime ; une carte ouvre l'activité", async () => {
    stubFetch(() => ({ status: 200, json: { trainer_space: SPACE } }));
    const router = renderAt("/member/trainer");
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Espace formateur"));
    const header = screen.getByTestId("formateur-entete");
    expect(header.tagName).toBe("HEADER");
    const eyebrow = within(header).getByText("Semisto Academy");
    expect(eyebrow.tagName).toBe("P");
    expect(eyebrow).toHaveClass("text-pole-academy-texte");
    expect(within(header).getByRole("heading", { level: 1, name: "Espace formateur" })).toBeTruthy();
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    expect(header.querySelector(".mp-hero")).toBeNull();
    expect(within(header).queryByRole("img")).toBeNull();
    const resources = await screen.findAllByTestId("formateur-ressource");
    expect(resources.map((r) => r.getAttribute("href"))).toEqual(["/rails/active_storage/blobs/1/modele.pptx", "https://exemple.org/charte"]);
    expect(resources[0]!.getAttribute("target")).toBeNull();
    expect(resources[1]!.getAttribute("target")).toBe("_blank");
    expect(resources[1]!.textContent).toContain("(nouvel onglet)");
    expect(screen.getByRole("heading", { level: 3, name: "Logos" })).toBeTruthy();
    // Sans lien, rien à ouvrir : ni ligne vide, ni dossier vide.
    expect(within(screen.getByTestId("formateur-ressources")).getAllByRole("listitem")).toHaveLength(2);
    expect(screen.queryByText("Fichier perdu")).toBeNull();
    expect(screen.queryByRole("heading", { name: "Vide" })).toBeNull();

    const section = screen.getByTestId("formateur-section-upcoming");
    expect(within(section).getByRole("heading", { level: 2 }).textContent).toBe("À venir(1)");
    const card = within(section).getByTestId("formateur-carte");
    expect(card.getAttribute("href")).toBe("/member/trainer/7");
    expect(within(card).getByTestId("formateur-confirmes").textContent).toBe("3 participant·es confirmé·es");
    fireEvent.click(card);
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/trainer/7"));
  });

  it("rien de partagé, aucune activité : chacun se dit", async () => {
    stubFetch(() => ({ status: 200, json: { trainer_space: { resources: [], several_hubs: false, sections: [] } } }));
    renderAt("/member/trainer");
    expect((await screen.findByTestId("formateur-ressources-vide")).textContent).toBe("L'équipe Academy n'a encore rien partagé ici.");
    expect(screen.getByTestId("formateur-vide").textContent).toBe("Aucune activité pour l'instant.");
  });

  it("qui n'anime rien est renvoyé·e vers « Mes activités » ; un compte hors association est refusé", async () => {
    stubFetch(() => ({ status: 404, json: { error: { code: "not_a_trainer" } } }));
    renderAt("/member/trainer");
    const no = await screen.findByTestId("formateur-aucune");
    expect(within(no).getByRole("link", { name: "Mes activités" }).getAttribute("href")).toBe("/member/activities");
    cleanup();

    stubFetch(() => ({ status: 403, json: { error: { code: "forbidden" } } }));
    renderAt("/member/trainer");
    expect((await screen.findByTestId("formateur-reserve")).textContent).toBe("L'Espace formateur est réservé aux membres de l'association.");
  });
});

describe("L'entrée « Espace formateur » du menu", () => {
  it("apparaît pour qui anime une activité Academy, comme le menu de la v1 ; sinon, rien", async () => {
    const withIt = (flag: boolean) => {
      vi.stubGlobal(
        "fetch",
        vi.fn().mockImplementation((url: string) => {
          if (url.endsWith("/me"))
            return Promise.resolve(new Response(JSON.stringify({ me: { ...ME.me, espace_membre: true, espace_formateur: flag } }), { status: 200 }));
          const tableOfContents = answerEmptyTableOfContents(url);
          if (tableOfContents) return tableOfContents;
          return Promise.resolve(new Response(JSON.stringify({ trainer_space: SPACE }), { status: 200 }));
        }),
      );
    };
    withIt(true);
    renderAt("/member/trainer");
    const entries = await screen.findAllByRole("link", { name: "Espace formateur" });
    expect(entries.map((e) => e.getAttribute("href"))).toContain("/member/trainer");
    cleanup();
    vi.unstubAllGlobals();

    withIt(false);
    renderAt("/member/trainer");
    await screen.findByRole("heading", { level: 1, name: "Espace formateur" });
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Espace formateur" })).toBeNull();
  });
});

describe("Une activité dans l'Espace formateur", () => {
  it("l'en-tête, les séances (l'annulée se dit), les lieux, les places, les documents", async () => {
    stubFetch(() => ({ status: 200, json: { trainer_activity: ACTIVITY } }));
    renderAt("/member/trainer/7");
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Taille des petits fruits"));
    const thread = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(thread).getByRole("link", { name: "Accueil" }).getAttribute("href")).toBe("/");
    expect(within(thread).getByRole("link", { name: "Espace formateur" }).getAttribute("href")).toBe("/member/trainer");
    expect(within(thread).getByText("Taille des petits fruits")).toHaveAttribute("aria-current", "page");

    const dates = screen.getByTestId("formateur-dates");
    const classSessions = within(dates).getAllByRole("listitem");
    expect(classSessions[0]!.textContent).toContain("vendredi 6 novembre 2026, 10h · Les outils");
    const [album] = within(classSessions[0]!).getAllByRole("link");
    expect(album!.textContent).toBe("Album photo de la séance du vendredi 6 novembre 2026, 10h (nouvel onglet)");
    expect(album!.getAttribute("href")).toBe("https://photos.exemple.org/un");
    expect(classSessions[1]!.textContent).toContain("Annulée : vendredi 13 novembre 2026, 10h");
    expect(screen.getByTestId("formateur-lieux").textContent).toBe("Ferme du Bois, Namur");
    expect(screen.getByTestId("formateur-confirmes").textContent).toBe("3 participant·es confirmé·es sur 12");

    expect(within(screen.getByTestId("formateur-documents-generaux")).getByText("Programme")).toBeTruthy();
    expect(screen.getByRole("heading", { level: 3, name: "Les outils · 6 nov. 2026" })).toBeTruthy();
    expect(screen.queryByTestId("formateur-sans-documents")).toBeNull();
    expect(screen.queryByTestId("formateur-experience")).toBeNull();
  });

  it("le dépôt passe par la fiche de l'activité, en document de formation, puis l'Espace relit l'activité", async () => {
    const { calls, readings } = stubFetch(() => ({ status: 200, json: { trainer_activity: ACTIVITY } }), {
      status: 201,
      json: { count: 1, notice: "1 document ajouté." },
    });
    renderAt("/member/trainer/7");
    const upload = await screen.findByTestId("formateur-depot");
    fireEvent.change(within(upload).getByLabelText("Fichier(s)"), { target: { files: [new File(["x"], "plan.pdf", { type: "application/pdf" })] } });
    fireEvent.click(within(upload).getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(screen.getByTestId("formateur-annonce").textContent).toBe("1 document ajouté."));
    expect(calls).toEqual([
      { url: expect.stringMatching(/\/my\/activities\/7\/documents$/), method: "POST", body: expect.objectContaining({ files: ["signed-plan.pdf"] }) },
    ]);
    expect(vi.mocked(sendFile).mock.calls.at(-1)?.[1]).toMatchObject({ usage: "training_document" });
    await waitFor(() => expect(readings.filter((u) => /\/my\/trainer\/7$/.test(u))).toHaveLength(2));
  });

  it("sans document ni droit de dépôt : la phrase du serveur, aucun formulaire", async () => {
    stubFetch(() => ({
      status: 200,
      json: {
        trainer_activity: {
          ...ACTIVITY,
          general_documents: [],
          session_documents: [],
          documents_empty: true,
          trainer_tools: null,
          cannot_upload: "Tu es aussi inscrit·e : dépose depuis l'équipe Academy.",
          experience_href: "/app/member/experience/7",
        },
      },
    }));
    renderAt("/member/trainer/7");
    expect((await screen.findByTestId("formateur-sans-documents")).textContent).toBe("Aucun document disponible pour le moment.");
    expect(screen.queryByTestId("formateur-depot")).toBeNull();
    expect(screen.getByTestId("formateur-sans-depot").textContent).toBe("Tu es aussi inscrit·e : dépose depuis l'équipe Academy.");
    expect(screen.getByTestId("formateur-experience").getAttribute("href")).toBe("/member/experience/7");
  });

  it("une activité que je n'anime pas est introuvable", async () => {
    stubFetch(() => ({ status: 404, json: { error: { code: "not_found" } } }));
    renderAt("/member/trainer/99");
    expect(await screen.findByRole("heading", { level: 1, name: /introuvable/i })).toBeTruthy();
  });
});
