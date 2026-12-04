import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { CarteActivite, MesActivites } from "../../api/memberActivities";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { eprouverReessayer, stubEchecRetenu } from "../../test/echecRelance";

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

const carte = (id: number, name: string, extra: Partial<CarteActivite> = {}): CarteActivite => ({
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

const ACTIVITES: MesActivites = {
  trainer_space: null,
  whatsapp_url: "https://wa.me/0?text=Bonjour",
  sections: [
    {
      key: "ongoing",
      label: "En cours",
      color: "#EF9B0D",
      activities: [
        carte(3, "Taille des petits fruits", { type: "Atelier", dates: "3 nov. – 5 nov. 2026", sessions: "2 sessions", documents: "3 docs", album: true }),
      ],
    },
    { key: "upcoming", label: "À venir", color: "#2D6A4F", activities: [carte(5, "Welcome Day"), carte(6, "Récolte des noix")] },
    {
      key: "past",
      label: "Passées",
      color: "#5B5781",
      activities: [carte(1, "Greffer ses fruitiers", { status: { key: "done", label: "Terminée", color: "#5B5781" } })],
    },
  ],
};

function stub(reponse: MesActivites | number) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (typeof reponse === "number")
        return Promise.resolve(new Response(JSON.stringify({ error: { code: reponse === 403 ? "not_a_member" : "no_member" } }), { status: reponse }));
      return Promise.resolve(new Response(JSON.stringify({ member_activities: structuredClone(reponse) }), { status: 200 }));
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
}

describe("Mes activités", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les trois sections dans l'ordre, et chaque carte mène à sa fiche ; le titre prend le focus", async () => {
    stub(ACTIVITES);
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Mes activités" });
    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["En cours(1)", "À venir(2)", "Passées(1)"]);
    // La couleur d'une section reste sur sa pastille ; « En cours » pulse (sauf mouvement réduit).
    const enCoursTitre = screen.getByRole("heading", { level: 2, name: "En cours(1)" });
    expect(enCoursTitre.querySelector(".motion-safe\\:animate-ping")).not.toBeNull();
    expect(screen.getByRole("heading", { level: 2, name: "À venir(2)" }).querySelector(".motion-safe\\:animate-ping")).toBeNull();
    expect(within(enCoursTitre).getByText("En cours").getAttribute("style")).toBeNull();

    const enCours = within(screen.getByTestId("activites-section-ongoing")).getByTestId("activite-carte");
    expect(enCours.getAttribute("href")).toBe("/member/activities/3");
    expect(enCours.textContent).toBe("Taille des petits fruitsAtelierConfirmée3 nov. – 5 nov. 20262 sessions3 docsPhotos");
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

  it("le formateur sans inscription part sur son Espace formateur, comme en v1", async () => {
    const remplace = vi.fn();
    vi.stubGlobal("location", { ...window.location, replace: remplace });
    stub({ trainer_space: "/my/trainer", whatsapp_url: "https://wa.me/0", sections: [] });
    renderPage();
    await waitFor(() => expect(remplace).toHaveBeenCalledWith("/my/trainer"));
    expect(screen.getByTestId("activites-formateur").textContent).toBe("Ouverture de ton Espace formateur…");
    expect(screen.queryByTestId("activites-herbier")).toBeNull();
  });

  it("réservé aux membres de l'association", async () => {
    stub(403);
    renderPage();
    const reserve = await screen.findByTestId("activites-reserve");
    expect(reserve.textContent).toContain("Les activités sont réservées aux membres de l'association.");
    expect(within(reserve).getByRole("link", { name: "Voir mes designs" }).className).toContain("min-h-11");
  });

  it("un échec garde « Réessayer » monté pendant le nouvel essai, et le focus dessus", async () => {
    const { relacher } = stubEchecRetenu(ME);
    renderPage();
    await eprouverReessayer({ alerte: "Impossible de charger tes activités.", chargement: "Chargement de tes activités…", relacher });
  });
});
