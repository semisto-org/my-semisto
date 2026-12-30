import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ActivityCard, MyActivities } from "../../api/memberActivities";
import { waitFocus } from "../../test/waitFor";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { probeRetry, stubRetainedFailure } from "../../test/followUpFailure";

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

const card = (id: number, name: string, extra: Partial<ActivityCard> = {}): ActivityCard => ({
  id,
  name,
  type: null,
  status: { key: "confirmed", label: "Confirmée", color: "#2D6A4F" },
  dates: "8 nov. 2026",
  sessions: null,
  documents: null,
  album: false,
  href: `/app/member/activities/${id}`,
  ...extra,
});

const ACTIVITIES: MyActivities = {
  trainer_space: null,
  whatsapp_url: "https://wa.me/0?text=Bonjour",
  sections: [
    {
      key: "ongoing",
      label: "En cours",
      color: "#EF9B0D",
      activities: [
        card(3, "Taille des petits fruits", { type: "Atelier", dates: "3 nov. – 5 nov. 2026", sessions: "2 sessions", documents: "3 docs", album: true }),
      ],
    },
    { key: "upcoming", label: "À venir", color: "#2D6A4F", activities: [card(5, "Welcome Day"), card(6, "Récolte des noix")] },
    {
      key: "past",
      label: "Passées",
      color: "#5B5781",
      activities: [card(1, "Greffer ses fruitiers", { status: { key: "done", label: "Terminée", color: "#5B5781" } })],
    },
  ],
};

function stub(answer: MyActivities | number) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (typeof answer === "number")
        return Promise.resolve(new Response(JSON.stringify({ error: { code: answer === 403 ? "not_a_member" : "no_member" } }), { status: answer }));
      return Promise.resolve(new Response(JSON.stringify({ member_activities: structuredClone(answer) }), { status: 200 }));
    }),
  );
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/member/activities"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Mes activités", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les trois sections dans l'ordre, et chaque carte mène à sa fiche ; le titre prend le focus", async () => {
    stub(ACTIVITIES);
    renderPage();
    await waitFocus("heading", { level: 1, name: "Mes activités" });
    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["En cours(1)", "À venir(2)", "Passées(1)"]);
    // La couleur d'une section reste sur sa pastille ; « En cours » pulse (sauf mouvement réduit).
    const inProgressTitle = screen.getByRole("heading", { level: 2, name: "En cours(1)" });
    expect(inProgressTitle.querySelector(".motion-safe\\:animate-ping")).not.toBeNull();
    expect(screen.getByRole("heading", { level: 2, name: "À venir(2)" }).querySelector(".motion-safe\\:animate-ping")).toBeNull();
    expect(within(inProgressTitle).getByText("En cours").getAttribute("style")).toBeNull();

    const inProgress = within(screen.getByTestId("activites-section-ongoing")).getByTestId("activite-carte");
    expect(inProgress.getAttribute("href")).toBe("/member/activities/3");
    expect(inProgress.textContent).toBe("Taille des petits fruitsAtelierConfirmée3 nov. – 5 nov. 20262 sessions3 docsPhotos");
    expect(
      within(screen.getByTestId("activites-section-upcoming"))
        .getAllByRole("heading", { level: 3 })
        .map((h) => h.textContent),
    ).toEqual(["Welcome Day", "Récolte des noix"]);
    expect(within(screen.getByTestId("activites-section-past")).getByText("Terminée")).toBeTruthy();

    expect(screen.getByTestId("activites-herbier").getAttribute("href")).toBe("/member/herbarium");
    const whatsapp = screen.getByTestId("activites-whatsapp");
    expect(whatsapp.getAttribute("href")).toBe("https://wa.me/0?text=Bonjour");
    expect(whatsapp.getAttribute("target")).toBe("_blank");
    // Côté membre on dit « activité », jamais « formation ».
    expect(document.body.textContent).not.toMatch(/formation/i);
  });

  it("aucune activité", async () => {
    stub({ trainer_space: null, whatsapp_url: "https://wa.me/0", sections: [] });
    renderPage();
    expect((await screen.findByTestId("activites-vide")).textContent).toBe("Aucune activité pour le momentTes activités Academy apparaîtront ici.");
  });

  it("le formateur sans inscription part sur son Espace formateur, comme en v1, sans garder la page dans l'historique", async () => {
    stub({ trainer_space: "/app/member/trainer", whatsapp_url: "https://wa.me/0", sections: [] });
    const router = renderPage();
    await waitFor(() => expect(router.state.location.pathname).toBe("/member/trainer"));
    expect(router.state.historyAction).toBe("REPLACE");
  });

  it("réservé aux membres de l'association", async () => {
    stub(403);
    renderPage();
    const restricted = await screen.findByTestId("activites-reserve");
    expect(restricted.textContent).toContain("Les activités sont réservées aux membres de l'association.");
    expect(within(restricted).getByRole("link", { name: "Voir mes designs" }).className).toContain("min-h-11");
  });

  it("un échec garde « Réessayer » monté pendant le nouvel essai, et le focus dessus", async () => {
    const { relacher } = stubRetainedFailure(ME);
    renderPage();
    await probeRetry({ alerte: "Impossible de charger tes activités.", chargement: "Chargement de tes activités…", relacher });
  });
});
