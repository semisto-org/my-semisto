import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Mission } from "../../api/memberMissions";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// La vie d'une mission côté membre : nouvelles, « Je continue », pause, relais,
// « Mission accomplie », retirer un Hero, les mercis.

const ASSIGNMENT: NonNullable<Mission["assignment"]> = {
  state: "active",
  commitment_href: "/my/missions/7/engagement",
  manage_href: "/my/missions/7#kit",
  welcome: "Bienvenue Léa",
  project: null,
  referent: "Ton référent est Noé Dubois.",
  mentor: null,
  renewal_due: true,
  paused_until: null,
  active: true,
  paused: false,
  can_act: true,
  pause_min: "2026-12-10",
  pause_max: "2027-03-09",
  pause_default: "2027-01-09",
};

const HERO = { id: 3, name: "Noé Dubois", initials: "ND", avatar_url: null, assignment_id: 11, can_thank: true, can_remove: false, active: true, status: "Hero depuis le 1 janvier", mentor: null, thank_href: "x", thank_label: "Dire merci à Noé" };

const BASE: Mission = {
  id: 7,
  title: "Tenir la grainothèque",
  admin: false,
  hub_id: 1,
  can_complete: false,
  member_visible: true,
  status: { key: "filled", label: "Pourvue" },
  category: null,
  first_step: false,
  v1_href: "/my/missions/7",
  accomplished: null,
  assignment: ASSIGNMENT,
  photos: [],
  description_html: "",
  outcomes: [],
  indicators: [],
  updates: {
    can_post: true,
    post_href: "/my/missions/7#nouvelles",
    can_act: true,
    prompt: "Raconte le mois de décembre : un mot et une photo suffisent.",
    photo_types: ["image/jpeg", "image/png"],
    photo_max_bytes: 10485760,
    items: [{ id: 5, can_delete: true, author: { name: "Léa Martin", initials: "LM", avatar_url: null }, date: "1 décembre 2026", body_html: "<p>Première récolte</p>", photo_url: null }],
  },
  details: { duration: "Rôle", location: "Sur place", remote: false, places: "2 places", envelope: null },
  referent: null,
  proposal: null,
  crest_url: null,
  crest: null,
  team: { places: "1 sur 2 places", manage_href: null, heroes: [HERO], thanks_count: 0, thanks: [], past: [] },
  sown: null,
  interest: null,
};

type Answer = { status: number; body: unknown };

function stub(departure: Mission, answers: Record<string, (body: any) => { mission?: Mission; notice?: string } | Answer> = {}) {
  const calls: { url: string; method: string; body?: any }[] = [];
  let current = departure;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(init.body as string) : undefined;
      calls.push({ url, method, body });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url === "/api/v1/my/missions/7" && method === "GET") return ok({ member_mission: current });
      const key = `${method} ${url.replace("/api/v1", "")}`;
      const perform = answers[key];
      if (!perform) return ok({});
      const r = perform(body);
      if ("status" in r) return ok(r.body, r.status);
      if (r.mission) current = r.mission;
      return ok({ member_mission: current, notice: r.notice });
    }),
  );
  return { calls };
}

describe("La vie d'une mission", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("« Je continue » : le geste part, la phrase de la v1 est annoncée, le focus reste sur la page", async () => {
    const { calls } = stub(BASE, {
      "POST /my/missions/7/renew": () => ({ mission: { ...BASE, assignment: { ...ASSIGNMENT, renewal_due: false } }, notice: "Merci ! On continue ensemble." }),
    });
    renderPage("/member/missions/7");
    fireEvent.click(await screen.findByRole("button", { name: "Je continue" }));
    expect(await screen.findByText("Merci ! On continue ensemble.")).toBeInTheDocument();
    expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/renew"))).toBe(true);
    expect(screen.queryByTestId("mission-renewal")).toBeNull();
    expect(document.activeElement).not.toBe(document.body);
  });

  it("la pause : date bornée, geste, puis « Je reprends » rend la pause", async () => {
    const inPause = { ...BASE, assignment: { ...ASSIGNMENT, renewal_due: false, paused: true, paused_until: "Tu es en pause jusqu'au 9 janvier 2027." } };
    const { calls } = stub({ ...BASE, assignment: { ...ASSIGNMENT, renewal_due: false } }, {
      "POST /my/missions/7/pause": () => ({ mission: inPause, notice: "Bonne pause !" }),
      "DELETE /my/missions/7/pause": () => ({ mission: { ...BASE, assignment: { ...ASSIGNMENT, renewal_due: false } }, notice: "Content de te retrouver !" }),
    });
    renderPage("/member/missions/7");
    const day = (await screen.findByTestId("mission-pause-until")) as HTMLInputElement;
    expect(day).toHaveAttribute("min", "2026-12-10");
    expect(day).toHaveAttribute("max", "2027-03-09");
    expect(day.value).toBe("2027-01-09");
    fireEvent.click(screen.getByTestId("mission-pause-submit"));
    expect(await screen.findByTestId("mission-paused")).toHaveTextContent("Tu es en pause jusqu'au 9 janvier 2027.");
    expect(calls.find((c) => c.url.endsWith("/pause"))?.body).toEqual({ until: "2027-01-09" });
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Je reprends" })));
    fireEvent.click(screen.getByRole("button", { name: "Je reprends" }));
    await waitFor(() => expect(screen.queryByTestId("mission-paused")).toBeNull());
    expect(screen.getByTestId("mission-pause")).toBeInTheDocument();
  });

  it("une pause refusée : l'alerte nomme le motif et le champ date reprend le focus", async () => {
    stub({ ...BASE, assignment: { ...ASSIGNMENT, renewal_due: false } }, {
      "POST /my/missions/7/pause": () => ({ status: 422, body: { error: { code: "invalid", field: "until", message: "Choisis une date de retour dans les trois prochains mois." } } }),
    });
    renderPage("/member/missions/7");
    fireEvent.click(await screen.findByTestId("mission-pause-submit"));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis une date de retour dans les trois prochains mois.");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("mission-pause-until")));
    expect(screen.getByTestId("mission-pause-until")).toHaveAttribute("aria-invalid", "true");
  });

  it("passer le relais : confirmation dans la page, le mot part, la mission n'est plus la mienne", async () => {
    const { calls } = stub(BASE, {
      "POST /my/missions/7/handover": () => ({ mission: { ...BASE, assignment: null }, notice: "Merci pour tout ce que tu as semé : ta place est rouverte." }),
    });
    renderPage("/member/missions/7");
    fireEvent.click(await screen.findByText("Passer le relais"));
    fireEvent.change(screen.getByTestId("mission-handover-note"), { target: { value: "Les clés sont chez Anne" } });
    fireEvent.click(screen.getByTestId("mission-handover-submit"));
    const confirmation = await screen.findByTestId("mission-handover-confirm");
    expect(calls.some((c) => c.url.endsWith("/handover"))).toBe(false);
    fireEvent.click(within(confirmation).getByRole("button", { name: "Je passe le relais" }));
    expect(await screen.findByText(/ta place est rouverte/)).toBeInTheDocument();
    expect(calls.find((c) => c.url.endsWith("/handover"))?.body).toEqual({ handover_note: "Les clés sont chez Anne" });
    expect(screen.queryByTestId("mission-kit")).toBeNull();
    await waitFocus("heading", { level: 1, name: "Tenir la grainothèque" });
  });

  it("en prise d'identité, les gestes du Hero sont désactivés et le disent", async () => {
    stub({ ...BASE, assignment: { ...ASSIGNMENT, can_act: false }, updates: { ...BASE.updates, can_post: false } });
    renderPage("/member/missions/7");
    expect(await screen.findByTestId("mission-vie-impersonation")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Je continue" })).toBeDisabled();
    expect(screen.getByTestId("mission-handover-submit")).toBeDisabled();
  });

  it("en prise d'identité, écrire une nouvelle est désactivé, dit pourquoi et n'envoie rien", async () => {
    const { calls } = stub({ ...BASE, updates: { ...BASE.updates, can_act: false } });
    renderPage("/member/missions/7");
    const form = await screen.findByTestId("mission-update-form");
    expect(within(form).getByTestId("mission-update-impersonation")).toBeInTheDocument();
    expect(within(form).getByTestId("mission-update-photo")).toBeDisabled();
    expect(within(form).getByTestId("mission-update-submit")).toBeDisabled();
    fireEvent.submit(form);
    expect(calls.some((c) => c.method === "POST" || c.url.includes("direct_uploads"))).toBe(false);
  });

  it("un geste refusé (403 screen_only) dit pourquoi, sans perdre la page", async () => {
    stub(BASE, { "POST /my/missions/7/renew": () => ({ status: 403, body: { error: { code: "screen_only" } } }) });
    renderPage("/member/missions/7");
    fireEvent.click(await screen.findByRole("button", { name: "Je continue" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ce geste se fait depuis l'écran de My Semisto");
    expect(screen.getByTestId("mission-renewal")).toBeInTheDocument();
  });

  it("écrire une nouvelle : texte obligatoire (focus sur l'éditeur), puis publication", async () => {
    const first = BASE.updates.items[0]!;
    const after = { ...BASE, updates: { ...BASE.updates, items: [{ ...first, id: 6, body_html: "<p>Les semis sont levés</p>" }, first] } };
    const { calls } = stub(BASE, { "POST /my/missions/7/updates": () => ({ mission: after, notice: "Merci pour ces nouvelles !" }) });
    renderPage("/member/missions/7");
    const form = await screen.findByTestId("mission-update-form");
    expect(within(form).getByText("Raconte le mois de décembre : un mot et une photo suffisent.")).toBeInTheDocument();
    fireEvent.click(within(form).getByTestId("mission-update-submit"));
    expect(await within(form).findByRole("alert")).toHaveTextContent("Écris un mot avant de publier.");
    expect(calls.some((c) => c.method === "POST")).toBe(false);
    const zone = within(form).getByRole("textbox");
    zone.focus();
    zone.textContent = "Les semis sont levés";
    fireEvent.input(zone);
    fireEvent.click(within(form).getByTestId("mission-update-submit"));
    expect(await screen.findByText("Merci pour ces nouvelles !")).toBeInTheDocument();
    const sending = calls.find((c) => c.url.endsWith("/updates"))!;
    expect(sending.body.body).toContain("Les semis sont levés");
    expect(sending.body.photo).toBeUndefined();
    expect(await screen.findAllByTestId("mission-update")).toHaveLength(2);
  });

  it("une photo qui n'est pas une image est refusée avant tout envoi, au champ", async () => {
    const { calls } = stub(BASE);
    renderPage("/member/missions/7");
    const field = (await screen.findByTestId("mission-update-photo")) as HTMLInputElement;
    fireEvent.change(field, { target: { files: [new File(["x"], "a.pdf", { type: "application/pdf" })] } });
    expect(await screen.findByText(/n'est pas une image reconnue/)).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("mission-update-photo")));
    expect(calls.some((c) => c.url.includes("direct_uploads"))).toBe(false);
  });

  it("supprimer sa nouvelle : confirmation puis suppression", async () => {
    const { calls } = stub(BASE, { "DELETE /my/missions/7/updates/5": () => ({ mission: { ...BASE, updates: { ...BASE.updates, items: [] } }, notice: "La nouvelle est supprimée." }) });
    renderPage("/member/missions/7");
    fireEvent.click(await screen.findByTestId("mission-update-delete"));
    fireEvent.click(within(await screen.findByTestId("mission-update-delete-confirm")).getByRole("button", { name: "Supprimer la nouvelle" }));
    expect(await screen.findByText("La nouvelle est supprimée.")).toBeInTheDocument();
    expect(calls.some((c) => c.method === "DELETE" && c.url.endsWith("/updates/5"))).toBe(true);
    expect(screen.queryByTestId("mission-update")).toBeNull();
  });

  it("remercier un Hero : le mot part avec son identifiant", async () => {
    const { calls } = stub({ ...BASE, assignment: null }, {
      "POST /my/missions/7/thanks": () => ({ mission: { ...BASE, assignment: null }, notice: "Ton merci est parti vers Noé." }),
    });
    renderPage("/member/missions/7");
    fireEvent.click(await screen.findByText("Dire merci à Noé"));
    fireEvent.change(screen.getByTestId("mission-thank-note"), { target: { value: "Merci pour samedi" } });
    fireEvent.click(screen.getByTestId("mission-thank-submit"));
    expect(await screen.findByText("Ton merci est parti vers Noé.")).toBeInTheDocument();
    expect(calls.find((c) => c.url.endsWith("/thanks"))?.body).toEqual({ to_member_id: 3, note: "Merci pour samedi" });
  });

  it("le mot du merci est borné à 280, son compteur décrit le champ, et le panneau se referme après le merci", async () => {
    stub({ ...BASE, assignment: null }, { "POST /my/missions/7/thanks": () => ({ mission: { ...BASE, assignment: null }, notice: "Ton merci est parti vers Noé." }) });
    renderPage("/member/missions/7");
    fireEvent.click(await screen.findByText("Dire merci à Noé"));
    const note = screen.getByTestId("mission-thank-note");
    expect(note).toHaveAttribute("maxlength", "280");
    const account = document.getElementById(note.getAttribute("aria-describedby")!.split(" ")[0]!)!;
    expect(account).toHaveTextContent("0 / 280");
    fireEvent.change(note, { target: { value: "Merci" } });
    fireEvent.click(screen.getByTestId("mission-thank-submit"));
    expect(await screen.findByText("Ton merci est parti vers Noé.")).toBeInTheDocument();
    await waitFor(() => expect(screen.getByTestId("mission-thank")).not.toHaveAttribute("open"));
    expect(screen.getByTestId("mission-thank-note")).toHaveValue("");
  });

  it("un merci de plus de 280 caractères n'est pas envoyé : le champ est signalé", async () => {
    const { calls } = stub({ ...BASE, assignment: null });
    renderPage("/member/missions/7");
    fireEvent.click(await screen.findByText("Dire merci à Noé"));
    fireEvent.change(screen.getByTestId("mission-thank-note"), { target: { value: "x".repeat(281) } });
    fireEvent.click(screen.getByTestId("mission-thank-submit"));
    expect(screen.getByTestId("mission-thank-note")).toHaveAttribute("aria-invalid", "true");
    expect(calls.some((c) => c.method === "POST")).toBe(false);
  });

  it("l'admin déclare la mission accomplie (confirmation) et retire un Hero avec un motif privé", async () => {
    const admin = { ...BASE, admin: true, can_complete: true, assignment: null, team: { ...BASE.team!, heroes: [{ ...HERO, can_remove: true, can_thank: false }] } };
    const { calls } = stub(admin, {
      "POST /my/missions/7/assignments/11/remove": () => ({ mission: { ...admin, team: { ...admin.team, heroes: [] } }, notice: "Noé Dubois est retiré·e de la mission ; sa place est rouverte." }),
      "POST /my/missions/7/complete": () => ({ mission: { ...admin, can_complete: false, status: { key: "completed", label: "Accomplie" } }, notice: "Mission accomplie ! Merci à toute l'équipe." }),
    });
    renderPage("/member/missions/7");
    fireEvent.click(await screen.findByText("Retirer de la mission"));
    fireEvent.change(screen.getByTestId("mission-remove-reason"), { target: { value: "Plus disponible" } });
    fireEvent.click(screen.getByTestId("mission-remove-submit"));
    fireEvent.click(within(await screen.findByTestId("mission-remove-confirm")).getByRole("button", { name: "Retirer" }));
    expect(await screen.findByText(/est retiré·e de la mission/)).toBeInTheDocument();
    expect(calls.find((c) => c.url.endsWith("/remove"))?.body).toEqual({ reason: "Plus disponible" });

    fireEvent.click(screen.getByTestId("mission-complete"));
    fireEvent.click(within(await screen.findByTestId("mission-complete-confirm")).getByRole("button", { name: "Mission accomplie" }));
    expect(await screen.findByText("Mission accomplie ! Merci à toute l'équipe.")).toBeInTheDocument();
    await waitFor(() => expect(screen.queryByTestId("mission-complete")).toBeNull());
  });
});
