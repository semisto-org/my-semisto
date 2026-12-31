import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Mission } from "../../api/memberMissions";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const BASE: Mission = {
  id: 7,
  title: "Tenir la grainothèque",
  admin: false,
  hub_id: 1,
  can_complete: false,
  member_visible: true,
  status: { key: "open", label: "À pourvoir" },
  category: { key: "nursery_school", label: "Pépinière-école" },
  first_step: true,
  v1_href: "/my/missions/7",
  accomplished: null,
  assignment: null,
  photos: [{ url: "/rails/photo.webp", caption: "La grainothèque", alt: "La grainothèque" }],
  description_html: "<h1>Le contexte</h1><p>Accueillir les <strong>graines</strong>.</p>",
  outcomes: [
    { title: "Un inventaire par mois", achieved: true },
    { title: "Un atelier", achieved: false },
  ],
  indicators: [{ name: "Sachets", value: "12 sur 50", unit: "sachets", percent: 24 }],
  updates: { can_post: false, post_href: "/my/missions/7#nouvelles", can_act: true, prompt: "Raconte le mois.", photo_types: ["image/jpeg"], photo_max_bytes: 10485760, items: [] },
  details: { duration: "Rôle au long cours", location: "Sur place : Jardins d'ici", remote: false, places: "2 places", envelope: "4 h par mois" },
  referent: { id: 2, name: "Léa Martin", initials: "LM", avatar_url: null, href: "/my/directory/2" },
  proposal: null,
  crest_url: null,
  crest: null,
  team: null,
  sown: null,
  interest: { open: true, can_act: true, mine: null, items: [{ id: 3, name: "Noé Dubois", initials: "ND", avatar_url: null, note: "Libre le samedi" }] },
};

function stub(mission: Mission, { refusGeste: actionRefusal = false, statut: status = 200 } = {}) {
  const calls: { url: string; method: string; body?: unknown }[] = [];
  let current = mission;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(init.body as string) : undefined });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url === "/api/v1/my/missions/7" && method === "GET") return status === 200 ? ok({ member_mission: current }) : ok({ error: { code: status === 403 ? "not_a_member" : "not_found" } }, status);
      if (url === "/api/v1/my/missions/7/interest") {
        if (actionRefusal) return ok({ error: { code: "mission_closed", message: "Cette mission n'est plus à pourvoir." } }, 422);
        if (method === "POST") {
          const note = (JSON.parse(init!.body as string) as { note: string }).note;
          current = { ...current, interest: { ...current.interest!, mine: { note } } };
          return ok({ member_mission: current, notice: "C'est noté ! L'équipe du hub te recontacte." });
        }
        current = { ...current, interest: { ...current.interest!, mine: null } };
        return ok({ member_mission: current, notice: "Ton intérêt est retiré." });
      }
      return ok({});
    }),
  );
  return { calls };
}

describe("Une mission de l'Espace Membre", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la mission : titre, photos, description, résultats, indicateurs, en bref, référent, mains levées", async () => {
    stub(BASE);
    renderPage("/member/missions/7");
    await waitFocus("heading", { level: 1, name: "Tenir la grainothèque" });
    expect(screen.getByRole("link", { name: "Missions" })).toHaveAttribute("href", "/member/missions");
    expect(screen.getByRole("img", { name: "La grainothèque" })).toBeInTheDocument();
    // Un titre écrit dans la description ne casse pas le plan de la page.
    expect(within(screen.getByTestId("mission-description")).getByRole("heading", { level: 2 })).toHaveTextContent("Le contexte");
    expect(screen.getAllByTestId("mission-outcome")[0]).toHaveTextContent("Atteint");
    expect(screen.getByRole("progressbar", { name: "Sachets" })).toHaveAttribute("aria-valuenow", "24");
    expect(screen.getByTestId("mission-envelope")).toHaveTextContent("4 h par mois");
    expect(within(screen.getByTestId("mission-referent")).getByRole("link", { name: "Léa Martin" })).toHaveAttribute("href", "/my/directory/2");
    expect(screen.getByTestId("mission-interest-item")).toHaveTextContent("Libre le samedi");
    expect(screen.queryByTestId("mission-gerer")).toBeNull();
  });

  it("« Ça m'intéresse » avec un mot, puis le retirer après confirmation ; l'annonce le dit", async () => {
    const { calls } = stub(BASE);
    renderPage("/member/missions/7");
    const field = await screen.findByRole("textbox", { name: "Ton petit mot (facultatif)" });
    fireEvent.change(field, { target: { value: "Je viens le samedi" } });
    fireEvent.click(screen.getByRole("button", { name: "Ça m'intéresse" }));
    await waitFor(() => expect(calls).toContainEqual({ url: "/api/v1/my/missions/7/interest", method: "POST", body: { note: "Je viens le samedi" } }));
    await waitFor(() => expect(screen.getByTestId("mission-interest-annonce")).toHaveTextContent("C'est noté"));
    expect(screen.getByTestId("mission-interest-yours")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Mettre à jour mon mot" })).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Je retire mon intérêt" }));
    fireEvent.click(within(await screen.findByTestId("mission-interest-withdraw-confirm")).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("mission-interest-withdraw")));
    fireEvent.click(screen.getByRole("button", { name: "Je retire mon intérêt" }));
    const confirmation = await screen.findByTestId("mission-interest-withdraw-confirm");
    expect(confirmation).toHaveTextContent("Retirer ton intérêt pour cette mission ?");
    fireEvent.click(within(confirmation).getByRole("button", { name: "Je retire mon intérêt" }));
    await waitFor(() => expect(calls).toContainEqual({ url: "/api/v1/my/missions/7/interest", method: "DELETE", body: undefined }));
    await waitFor(() => expect(screen.getByTestId("mission-interest-annonce")).toHaveTextContent("Ton intérêt est retiré."));
    expect(document.activeElement).toBe(screen.getByRole("textbox", { name: "Ton petit mot (facultatif)" }));
  });

  it("un mot trop long est refusé sur place, le champ le dit ; un refus du serveur se dit dans une alerte", async () => {
    const { calls } = stub(BASE, { refusGeste: true });
    renderPage("/member/missions/7");
    const field = await screen.findByRole("textbox", { name: "Ton petit mot (facultatif)" });
    fireEvent.change(field, { target: { value: "x".repeat(501) } });
    expect(field).toHaveAttribute("aria-invalid", "true");
    fireEvent.click(screen.getByRole("button", { name: "Ça m'intéresse" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ton mot dépasse 500 caractères.");
    expect(calls.some((c) => c.method === "POST")).toBe(false);

    fireEvent.change(field, { target: { value: "court" } });
    fireEvent.click(screen.getByRole("button", { name: "Ça m'intéresse" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Cette mission n'est plus à pourvoir."));
  });

  it("ma mission à accepter mène à mon engagement ; pas de « Ça m'intéresse »", async () => {
    stub({
      ...BASE,
      interest: null,
      assignment: { state: "pending", commitment_href: "/my/missions/7/engagement", manage_href: "/my/missions/7#kit", welcome: "", project: null, referent: "", mentor: null, renewal_due: false, paused_until: null, active: false, paused: false, can_act: true, pause_min: "2026-12-10", pause_max: "2027-03-09", pause_default: "2027-01-09" },
    });
    renderPage("/member/missions/7");
    expect(await screen.findByRole("link", { name: "Voir mon engagement" })).toHaveAttribute("href", "/member/missions/7/engagement");
    expect(screen.queryByTestId("mission-interest")).toBeNull();
  });

  it("en prise d'identité, on lit les mains levées sans pouvoir lever la main", async () => {
    stub({ ...BASE, interest: { ...BASE.interest!, can_act: false } });
    renderPage("/member/missions/7");
    expect(await screen.findByTestId("mission-interest-impersonation")).toBeInTheDocument();
    expect(screen.queryByRole("textbox")).toBeNull();
    expect(screen.getByTestId("mission-interest-item")).toBeInTheDocument();
  });

  it("l'admin modifie et gère la mission ici, sans renvoi vers le portail ; une mission introuvable l'est", async () => {
    stub({ ...BASE, admin: true });
    renderPage("/member/missions/7");
    expect(await screen.findByRole("link", { name: "Modifier la mission" })).toHaveAttribute("href", "/member/missions/7/edit");
    expect(screen.getByRole("link", { name: "Gérer l'équipe et les heures" })).toHaveAttribute("href", "/member/missions/7/manage");
    expect(screen.queryByRole("link", { name: "Autres gestes dans le portail" })).toBeNull();
    cleanup();
    stub(BASE, { statut: 404 });
    renderPage("/member/missions/7");
    expect(await screen.findByRole("heading", { level: 1 })).not.toHaveTextContent("Tenir la grainothèque");
  });

  it("l'écusson : l'admin le génère (la page annonce le lancement), sans clé la page le dit et rien ne part", async () => {
    const admin: Mission = { ...BASE, admin: true, crest: { status: null, error: null, configured: true, attached: false } };
    const { calls } = stub(admin);
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) => {
        const method = init?.method ?? "GET";
        calls.push({ url, method });
        const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
        if (url.endsWith("/me")) {
          return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
        }
        const tableOfContents = answerEmptyTableOfContents(url);
        if (tableOfContents) return tableOfContents;
        if (url === "/api/v1/my/missions/7/crest") {
          return ok({ member_mission: { ...admin, crest: { status: "pending", error: null, configured: true, attached: false } }, notice: "L'écusson est en cours de création : il apparaît d'ici une minute." });
        }
        return ok({ member_mission: admin });
      }),
    );
    renderPage("/member/missions/7");
    const button = await screen.findByRole("button", { name: "Générer l'écusson" });
    fireEvent.click(button);
    await waitFor(() => expect(calls).toContainEqual({ url: "/api/v1/my/missions/7/crest", method: "POST" }));
    expect(await screen.findByTestId("mission-crest-pending")).toHaveTextContent("Écusson en cours de création");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("mission-crest-pending")));
    expect(screen.queryByRole("button", { name: "Générer l'écusson" })).toBeNull();
    cleanup();

    stub({ ...admin, crest: { status: null, error: null, configured: false, attached: false } });
    renderPage("/member/missions/7");
    expect(await screen.findByTestId("mission-crest-no-key")).toHaveTextContent("MAGNIFIC_API_KEY");
    expect(screen.queryByRole("button", { name: "Générer l'écusson" })).toBeNull();
  });

  it("l'écusson arrive pendant l'attente : le focus passe au bouton (pas à BODY) et la page annonce qu'il est prêt", async () => {
    const admin: Mission = { ...BASE, admin: true, crest: { status: null, error: null, configured: true, attached: false } };
    const inProgress: Mission = { ...admin, crest: { status: "pending", error: null, configured: true, attached: false } };
    const ready: Mission = { ...admin, crest_url: "/rails/ecusson.webp", crest: { status: null, error: null, configured: true, attached: true } };
    let state: Mission = admin;
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) => {
        const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
        if (url.endsWith("/me")) {
          return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
        }
        const tableOfContents = answerEmptyTableOfContents(url);
        if (tableOfContents) return tableOfContents;
        if (url === "/api/v1/my/missions/7/crest" && init?.method === "POST") {
          state = inProgress;
          return ok({ member_mission: inProgress, notice: "L'écusson est en cours de création : il apparaît d'ici une minute." });
        }
        return ok({ member_mission: state });
      }),
    );
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      renderPage("/member/missions/7");
      fireEvent.click(await screen.findByRole("button", { name: "Générer l'écusson" }));
      const waiting = await screen.findByTestId("mission-crest-pending");
      await waitFor(() => expect(document.activeElement).toBe(waiting));

      state = ready;
      await vi.advanceTimersByTimeAsync(10_500);

      const button = await screen.findByRole("button", { name: "Refaire l'écusson" });
      await waitFor(() => expect(document.activeElement).toBe(button));
      expect(document.activeElement).not.toBe(document.body);
      expect(screen.queryByTestId("mission-crest-pending")).toBeNull();
      expect(screen.getByTestId("vie-annonce")).toHaveTextContent("L'écusson est prêt.");
    } finally {
      vi.useRealTimers();
    }
  });

  it("l'écusson échoue pendant l'attente : la page annonce l'échec, pas « prêt », et le focus ne tombe pas sur BODY", async () => {
    const admin: Mission = { ...BASE, admin: true, crest: { status: null, error: null, configured: true, attached: false } };
    const inProgress: Mission = { ...admin, crest: { status: "pending", error: null, configured: true, attached: false } };
    const failed: Mission = { ...admin, crest: { status: "failed", error: "Magnific n'a pas répondu à temps.", configured: true, attached: false } };
    let state: Mission = admin;
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) => {
        const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
        if (url.endsWith("/me")) {
          return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
        }
        const tableOfContents = answerEmptyTableOfContents(url);
        if (tableOfContents) return tableOfContents;
        if (url === "/api/v1/my/missions/7/crest" && init?.method === "POST") {
          state = inProgress;
          return ok({ member_mission: inProgress, notice: "L'écusson est en cours de création : il apparaît d'ici une minute." });
        }
        return ok({ member_mission: state });
      }),
    );
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      renderPage("/member/missions/7");
      fireEvent.click(await screen.findByRole("button", { name: "Générer l'écusson" }));
      const waiting = await screen.findByTestId("mission-crest-pending");
      await waitFor(() => expect(document.activeElement).toBe(waiting));

      state = failed;
      await vi.advanceTimersByTimeAsync(10_500);

      await screen.findByTestId("mission-crest-error");
      await waitFor(() => expect(screen.getByTestId("vie-annonce")).toHaveTextContent("Magnific n'a pas répondu à temps."));
      expect(screen.getByTestId("vie-annonce")).not.toHaveTextContent("prêt");
      await waitFor(() => expect(document.activeElement).not.toBe(document.body));
      expect(document.activeElement?.id).toBe("mission-crest-generer");
    } finally {
      vi.useRealTimers();
    }
  });

  it("un écusson refusé (crest_failed, 422) relit la mission : la carte montre l'échec", async () => {
    const admin: Mission = { ...BASE, admin: true, crest: { status: null, error: null, configured: true, attached: false } };
    const failure: Mission = { ...admin, crest: { status: "failed", error: "L'écusson n'a pas pu être créé (quota atteint).", configured: true, attached: false } };
    let state: Mission = admin;
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) => {
        const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
        if (url.endsWith("/me")) {
          return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
        }
        const tableOfContents = answerEmptyTableOfContents(url);
        if (tableOfContents) return tableOfContents;
        if (url === "/api/v1/my/missions/7/crest" && init?.method === "POST") {
          state = failure;
          return ok({ error: { code: "crest_failed", message: "L'écusson n'a pas pu être créé (quota atteint)." } }, 422);
        }
        return ok({ member_mission: state });
      }),
    );
    renderPage("/member/missions/7");
    fireEvent.click(await screen.findByRole("button", { name: "Générer l'écusson" }));
    expect(await screen.findByTestId("mission-crest-error")).toHaveTextContent("quota atteint");
  });

  it("l'écusson d'une mission accomplie se voit sans geste pour un membre ; un échec dit pourquoi", async () => {
    stub({ ...BASE, crest_url: "/rails/ecusson.webp" });
    renderPage("/member/missions/7");
    expect(await screen.findByRole("img", { name: "Écusson de la mission Tenir la grainothèque" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /écusson/i })).toBeNull();
    cleanup();

    stub({ ...BASE, admin: true, crest: { status: "failed", error: "L'écusson n'a pas pu être créé (quota atteint).", configured: true, attached: true } });
    renderPage("/member/missions/7");
    expect(await screen.findByTestId("mission-crest-error")).toHaveTextContent("quota atteint");
    expect(screen.getByRole("button", { name: "Refaire l'écusson" })).toBeInTheDocument();
  });

  it("hors de l'association, la mission le dit et mène aux designs, sans « Réessayer »", async () => {
    stub(BASE, { statut: 403 });
    renderPage("/member/missions/7");
    expect(await screen.findByTestId("missions-hors-asbl")).toHaveTextContent("réservées aux membres de l'association");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Mission" })));
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
  });
});
