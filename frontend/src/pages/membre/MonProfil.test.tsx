import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { MemberProfile } from "../../api/memberProfile";
import { attendreFocus } from "../../test/attentes";
import { renderPage } from "../../test/hubSettings";
import { repondreSommaireVide } from "../../test/sommaireVide";

const BASE: MemberProfile = {
  id: 4,
  name: "Camille Essai",
  first_name: "Camille",
  last_name: "Essai",
  email: "camille@exemple.org",
  phone: null,
  city: "Namur",
  located: true,
  linkedin_url: null,
  bio_html: "<p>Je greffe.</p>",
  expertise: ["Greffe"],
  avatar: { url: null, initials: "CE", color: "#5B5781" },
  visible_in_directory: false,
  asbl_member: true,
  internship: null,
  heroes: { shown: true, status: "Ton prénom apparaît sur les missions où tu as donné du temps." },
};

type Appel = { url: string; method: string; body?: Record<string, unknown> };

function stub(
  profil: MemberProfile,
  { refus = null as null | { status: number; error: Record<string, unknown> }, chargement = 200, annuaireRefuse = false, badge = false } = {},
) {
  const calls: Appel[] = [];
  let courant = profil;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? (JSON.parse(init.body as string) as Record<string, unknown>) : undefined;
      calls.push({ url, method, body });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Camille Essai", first_name: "Camille", last_name: "Essai", email: "camille@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url === "/api/v1/my/profile" && method === "GET") {
        if (chargement === 403) return ok({ error: { code: "not_a_member" } }, 403);
        if (chargement !== 200) return ok({ error: { code: "oops" } }, chargement);
        return ok({ member_profile: courant });
      }
      if (url === "/api/v1/my/profile" && method === "PATCH") {
        if (refus) return ok({ error: refus.error }, refus.status);
        courant = { ...courant, ...(body as Partial<MemberProfile>), name: `${body?.first_name} ${body?.last_name}` };
        return ok({ member_profile: courant, notice: badge ? "Bravo, tu as gagné ton badge !" : "Ton profil a été mis à jour.", badge_won: badge });
      }
      if (url === "/api/v1/my/session" && method === "DELETE") return ok({ redirect: "/session/new" });
      if (url === "/api/v1/my/profile/visibility") {
        if (annuaireRefuse) return ok({ error: { code: "invalid", message: "L'annuaire est fermé pour l'instant." } }, 422);
        courant = { ...courant, visible_in_directory: body?.visible_in_directory as boolean };
        return ok({ member_profile: courant, notice: "Ton profil apparaît dans l'annuaire Semisto" });
      }
      if (url === "/api/v1/my/profile/avatar") {
        courant = { ...courant, avatar: { ...courant.avatar, url: null } };
        return ok({ member_profile: courant, notice: "Ton profil a été mis à jour." });
      }
      return ok({});
    }),
  );
  return { calls };
}

describe("Mon profil (Espace Membre v2)", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'en-tête et ses onglets, la fiche pré-remplie, « Qui a semé » pour un membre, pas de stage sans invitation", async () => {
    stub(BASE);
    renderPage("/member/profile");
    await attendreFocus("heading", { level: 1, name: "Mon Profil" });
    const onglets = screen.getByRole("navigation", { name: "Mon profil" });
    expect(within(onglets).getByRole("link", { name: "Profil" })).toHaveAttribute("aria-current", "page");
    expect(within(onglets).getByRole("link", { name: "Mon adhésion" })).toHaveAttribute("href", "/member/membership");
    expect(within(onglets).getByRole("link", { name: "Ma carte" })).toHaveAttribute("href", "/member/card");
    expect(screen.getByRole("textbox", { name: "Prénom" })).toHaveValue("Camille");
    expect(screen.getByRole("textbox", { name: "Adresse e-mail" })).toHaveValue("camille@exemple.org");
    expect(screen.getByTestId("geocode-saved")).toHaveTextContent("Position enregistrée");
    expect(screen.getByRole("switch", { name: "Mon prénom dans « Qui a semé »" })).toHaveAttribute("aria-checked", "true");
    expect(screen.queryByTestId("internship-card")).toBeNull();
    // La bio : gras et italique, rien d'autre.
    fireEvent.click(screen.getByRole("button", { name: "Mise en forme" }));
    const barre = await screen.findByRole("toolbar", { name: "Mise en forme" });
    expect(within(barre).getAllByRole("button").map((b) => b.getAttribute("aria-label"))).toEqual(["Gras", "Italique"]);
  });

  it("enregistrer envoie toute la fiche, compétences comprises ; l'annonce le dit", async () => {
    const { calls } = stub(BASE);
    renderPage("/member/profile");
    const prenom = await screen.findByRole("textbox", { name: "Prénom" });
    fireEvent.change(prenom, { target: { value: "Ada" } });
    const competence = screen.getByRole("textbox", { name: "Compétences" });
    fireEvent.change(competence, { target: { value: "Mares" } });
    fireEvent.keyDown(competence, { key: "Enter" });
    expect(within(screen.getByTestId("expertise-tags")).getByText("Mares")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Retirer Greffe" }));
    expect(document.activeElement).toBe(competence);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.find((c) => c.method === "PATCH")?.body).toMatchObject({ first_name: "Ada", last_name: "Essai", expertise: ["Mares"], city: "Namur" }));
    await waitFor(() => expect(screen.getByTestId("profile-annonce")).toHaveTextContent("Ton profil a été mis à jour."));
    expect(screen.getByRole("button", { name: "Enregistré !" })).toBeInTheDocument();
  });

  it("un refus au champ : le champ le dit, le décrit et prend le focus", async () => {
    stub(BASE, { refus: { status: 422, error: { code: "invalid", message: "x", fields: { email: ["Cette adresse e-mail est déjà utilisée par un autre membre."] } } } });
    renderPage("/member/profile");
    await screen.findByRole("textbox", { name: "Adresse e-mail" });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    const email = screen.getByRole("textbox", { name: "Adresse e-mail" });
    await waitFor(() => expect(email).toHaveAttribute("aria-invalid", "true"));
    expect(email).toHaveAccessibleDescription("Cette adresse e-mail est déjà utilisée par un autre membre.");
    await waitFor(() => expect(document.activeElement).toBe(email));
    expect(screen.getByRole("textbox", { name: "Prénom" })).not.toHaveAttribute("aria-describedby");
  });

  it("l'annuaire bascule d'un geste ; la photo se supprime après confirmation, et Annuler rend le focus", async () => {
    const { calls } = stub({ ...BASE, avatar: { ...BASE.avatar, url: "/rails/photo.png" } });
    renderPage("/member/profile");
    const interrupteur = await screen.findByRole("switch", { name: "Visible dans l'annuaire" });
    expect(interrupteur).toHaveAttribute("aria-checked", "false");
    fireEvent.click(interrupteur);
    await waitFor(() => expect(calls).toContainEqual({ url: "/api/v1/my/profile/visibility", method: "PATCH", body: { visible_in_directory: true } }));
    await waitFor(() => expect(interrupteur).toHaveAttribute("aria-checked", "true"));

    expect(screen.getByRole("img", { name: "Ta photo de profil" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
    const confirmation = await screen.findByTestId("profile-avatar-confirm");
    fireEvent.click(within(confirmation).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Supprimer" })));
    fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
    fireEvent.click(within(await screen.findByTestId("profile-avatar-confirm")).getByRole("button", { name: "Supprimer la photo" }));
    await waitFor(() => expect(calls.some((c) => c.url === "/api/v1/my/profile/avatar" && c.method === "DELETE")).toBe(true));
    await waitFor(() => expect(screen.queryByRole("img", { name: "Ta photo de profil" })).toBeNull());
    expect(document.activeElement).toBe(screen.getByTestId("profile-avatar-file"));
  });

  it("« Me déconnecter » ferme la session et mène à la connexion du portail", async () => {
    const { calls } = stub(BASE);
    const assign = vi.fn();
    vi.stubGlobal("location", { ...window.location, assign });
    renderPage("/member/profile");
    fireEvent.click(await screen.findByRole("button", { name: "Me déconnecter" }));
    await waitFor(() => expect(assign).toHaveBeenCalledWith("/session/new"));
    expect(calls).toContainEqual({ url: "/api/v1/my/session", method: "DELETE", body: undefined });
  });

  it("les avis se voient, comme le flash de la v1 : l'enregistrement, et le badge gagné", async () => {
    stub(BASE, { badge: true });
    renderPage("/member/profile");
    fireEvent.click(await screen.findByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByTestId("profile-annonce")).toHaveTextContent("Bravo, tu as gagné ton badge !"));
    expect(screen.getByTestId("profile-annonce")).not.toHaveClass("sr-only");
  });

  it("l'annuaire bascule tout de suite, dit « Enregistrement… », et revient sur un refus", async () => {
    stub(BASE, { annuaireRefuse: true });
    renderPage("/member/profile");
    const interrupteur = await screen.findByRole("switch", { name: "Visible dans l'annuaire" });
    fireEvent.click(interrupteur);
    expect(interrupteur).toHaveAttribute("aria-checked", "true");
    expect(screen.getByTestId("visibility-status")).toHaveTextContent("Enregistrement…");
    expect(await screen.findByRole("alert")).toHaveTextContent("L'annuaire est fermé pour l'instant.");
    expect(interrupteur).toHaveAttribute("aria-checked", "false");
  });

  it("le stage, pour une personne invitée : sa localisation manque, la page le dit", async () => {
    stub({ ...BASE, located: false, city: null, internship: { available: false, status: "Tu n'es pas disponible pour un stage pour l'instant.", location_missing: true } });
    renderPage("/member/profile");
    expect(await screen.findByRole("switch", { name: "Stage au Design Labs" })).toHaveAttribute("aria-checked", "false");
    expect(screen.getByTestId("internship-location-missing")).toBeInTheDocument();
  });

  it("hors du portail, la page le dit ; un échec garde « Réessayer » et le focus sur le titre", async () => {
    stub(BASE, { chargement: 403 });
    renderPage("/member/profile");
    expect(await screen.findByTestId("profile-reserve")).toHaveTextContent("réservé aux membres de l'association");
    cleanup();
    stub(BASE, { chargement: 500 });
    renderPage("/member/profile");
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible de charger ton profil.");
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Mon Profil" })));
  });
});
