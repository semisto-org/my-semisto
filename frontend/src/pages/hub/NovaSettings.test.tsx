import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderPage, skill, stub } from "../../test/hubSettings";
import { attendreFocus } from "../../test/attentes";
import { envoyerFichier } from "../../api/envoiDirect";

// L'envoi direct : les octets ne partent pas en test. « attente… » ne finit jamais (un fichier encore en route).
vi.mock("../../api/envoiDirect", async (original) => ({
  ...(await original<typeof import("../../api/envoiDirect")>()),
  envoyerFichier: vi.fn((file: File) => (file.name.startsWith("attente") ? new Promise<string>(() => {}) : Promise.resolve(`signed-${file.name}`))),
}));

const announcement = () => screen.getByTestId("settings-announcement");
const writes = <T extends { method: string }>(calls: T[]) => calls.filter((a) => a.method !== "GET");

describe("Réglages du hub : Nova", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les propositions, les savoirs, ceux du réseau et les dépôts ; jamais le jeton d'un dépôt", async () => {
    stub();
    renderPage("/hub/settings/nova");
    const proposals = await screen.findByTestId("nova-proposals");
    expect(within(proposals).getByText("Proposé le 2 novembre 2026, en parlant avec Tom Dupont")).toBeInTheDocument();
    expect(within(proposals).getByText("Tarif des stages : le détail")).toBeInTheDocument();
    const skills = screen.getByTestId("nova-skills");
    expect(within(skills).getByText("(coupé)")).toBeInTheDocument();
    expect(within(skills).getByRole("button", { name: "Modifier « Ancien tarif »" })).toBeInTheDocument();
    expect(document.querySelector('a[href*="nova_skills"]')).toBeNull();
    expect(screen.getByTestId("nova-network-skills")).toHaveTextContent("Semisto en bref");
    expect(screen.getByText("Aucun gabarit : Nova rédige alors au plan par défaut (L'essentiel, Décisions, Par sujet).")).toBeInTheDocument();
    expect(screen.getByTestId("nova-repos")).toHaveTextContent("(avec jeton)");
  });

  it("valider la dernière proposition : un appel, annoncé même quand la ligne disparaît ; le focus va à « Savoirs de ce hub »", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/nova");
    fireEvent.click(await screen.findByRole("button", { name: "Valider « Tarif des stages »" }));
    await waitFor(() => expect(announcement()).toHaveTextContent("Savoir « Tarif des stages » validé"));
    await waitFor(() => expect(screen.queryByTestId("nova-proposals")).toBeNull());
    await attendreFocus("heading", { name: /^Savoirs de ce hub/ });
    expect(document.activeElement).not.toBe(document.body);
    expect(writes(calls)).toEqual([{ url: "/api/v1/hub_settings/nova_skills/1/approve", method: "PATCH", body: undefined }]);
  });

  it("valider une proposition parmi d'autres : le focus va à « Proposés par Nova », qui reste", async () => {
    const { state } = stub();
    state.nova.proposals = [...state.nova.proposals, skill(5, "Accès au verger", { pending: true, enabled: false })];
    renderPage("/hub/settings/nova");
    fireEvent.click(await screen.findByRole("button", { name: "Valider « Accès au verger »" }));
    await waitFor(() => expect(announcement()).toHaveTextContent("Savoir « Accès au verger » validé"));
    await waitFor(() => expect(screen.queryByRole("button", { name: "Valider « Accès au verger »" })).toBeNull());
    await attendreFocus("heading", { name: /^Proposés par Nova/ });
  });

  it("refuser une proposition se confirme dans la page ; Échap annule et rend le focus", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/nova");
    const reject = await screen.findByRole("button", { name: "Refuser « Tarif des stages »" });
    fireEvent.click(reject);
    const question = await screen.findByText("Refuser « Tarif des stages » ? Il sera supprimé.");
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.keyDown(question, { key: "Escape" });
    await attendreFocus("button", { name: "Refuser « Tarif des stages »" });
    expect(writes(calls)).toHaveLength(0);

    fireEvent.click(screen.getByRole("button", { name: "Refuser « Tarif des stages »" }));
    fireEvent.click(await screen.findByTestId("nova-reject-yes"));
    await waitFor(() => expect(announcement()).toHaveTextContent("Savoir « Tarif des stages » refusé."));
    expect(writes(calls)).toEqual([{ url: "/api/v1/hub_settings/nova_skills/1", method: "DELETE", body: undefined }]);
  });

  it("ajouter un savoir : le formulaire prend le focus, un titre manquant est refusé, puis un seul appel ; Annuler rend le focus", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/nova");
    fireEvent.click(await screen.findByTestId("nova-add-skill"));
    const heading = await screen.findByRole("heading", { name: "Nouveau savoir" });
    await waitFor(() => expect(heading).toHaveFocus());
    expect(screen.queryByLabelText("Type de réunion")).toBeNull();
    fireEvent.click(screen.getByTestId("nova-save"));
    const title = screen.getByLabelText("Titre");
    await waitFor(() => expect(title).toHaveFocus());
    expect(title).toHaveAttribute("aria-invalid", "true");
    expect(title).toHaveAccessibleDescription("Donne un titre.");
    expect(screen.queryByTestId("nova-error")).toBeNull();
    expect(writes(calls)).toHaveLength(0);

    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Accès au site" } });
    fireEvent.change(screen.getByLabelText("Quand l'utiliser (facultatif)"), { target: { value: "Pour venir" } });
    fireEvent.click(screen.getByTestId("nova-save"));
    await waitFor(() => expect(announcement()).toHaveTextContent("Savoir « Accès au site » ajouté."));
    expect(writes(calls)).toEqual([
      {
        url: "/api/v1/hub_settings/nova_skills",
        method: "POST",
        body: { nova_skill: { title: "Accès au site", usage: "Pour venir", kind: "savoir", meeting_type_id: null, body: "", enabled: true } },
      },
    ]);
    await waitFor(() => expect(screen.getByTestId("nova-add-skill")).toHaveFocus());
  });

  it("un fichier se joint au savoir du hub (envoi direct dans le hub de la session) ; encore en route, rien ne part", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/nova");
    fireEvent.click(await screen.findByTestId("nova-add-skill"));
    await screen.findByRole("heading", { name: "Nouveau savoir" });
    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Plan du site" } });
    fireEvent.change(screen.getByTestId("joindre-fichier"), { target: { files: [new File(["x"], "plan.png", { type: "image/png" })] } });
    await waitFor(() => expect(envoyerFichier).toHaveBeenCalledWith(expect.objectContaining({ name: "plan.png" }), { hubId: null }));

    fireEvent.change(screen.getByTestId("joindre-fichier"), { target: { files: [new File(["x"], "attente.png", { type: "image/png" })] } });
    fireEvent.click(screen.getByTestId("nova-save"));
    expect(await screen.findByTestId("nova-error")).toHaveTextContent("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    expect(writes(calls)).toHaveLength(0);
  });

  it("un gabarit vise un type de réunion ; modifier une proposition ne l'active pas", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/nova");
    fireEvent.click(await screen.findByTestId("nova-add-template"));
    await screen.findByRole("heading", { name: "Nouveau gabarit de compte rendu" });
    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Compte rendu Semisto Day" } });
    fireEvent.change(screen.getByLabelText("Type de réunion"), { target: { value: "11" } });
    fireEvent.click(screen.getByTestId("nova-save"));
    await waitFor(() => expect(announcement()).toHaveTextContent("Gabarit « Compte rendu Semisto Day » ajouté."));
    await waitFor(() => expect(screen.getByTestId("nova-add-template")).toHaveFocus());
    expect((writes(calls)[0]!.body as { nova_skill: { kind: string; meeting_type_id: number } }).nova_skill).toMatchObject({ kind: "minutes_template", meeting_type_id: 11 });

    fireEvent.click(within(screen.getByTestId("nova-proposals")).getByRole("button", { name: "Modifier « Tarif des stages »" }));
    await screen.findByRole("heading", { name: "Modifier « Tarif des stages »" });
    expect(screen.queryByLabelText("Actif")).toBeNull();
    fireEvent.click(screen.getByTestId("nova-save"));
    await waitFor(() => expect(writes(calls)).toHaveLength(2));
    const body = (writes(calls)[1]!.body as { nova_skill: Record<string, unknown> }).nova_skill;
    expect(writes(calls)[1]!.url).toBe("/api/v1/hub_settings/nova_skills/1");
    expect(body).not.toHaveProperty("enabled");
    expect(body.body).toBe("<p>Tarif des stages : le détail</p>");
  });

  it("un corps que l'éditeur ne garde pas se lit tel quel et ne se réécrit pas : le geste n'envoie pas `body`", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/nova");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Ancien tarif »" }));
    await screen.findByRole("heading", { name: "Modifier « Ancien tarif »" });
    expect(screen.getByTestId("nova-body-readonly")).toHaveTextContent("Une vidéo.");
    fireEvent.click(screen.getByTestId("nova-save"));
    await waitFor(() => expect(writes(calls)).toHaveLength(1));
    expect(writes(calls)[0]!.url).toBe("/api/v1/hub_settings/nova_skills/3");
    expect((writes(calls)[0]!.body as { nova_skill: Record<string, unknown> }).nova_skill).not.toHaveProperty("body");
  });

  it("un dépôt sans adresse https est refusé sans appel ; sinon il part avec son jeton", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/nova");
    fireEvent.change(await screen.findByLabelText("Adresse du dépôt"), { target: { value: "github.com/x" } });
    fireEvent.click(screen.getByTestId("repo-add"));
    const url = screen.getByLabelText("Adresse du dépôt");
    await waitFor(() => expect(url).toHaveFocus());
    expect(url).toHaveAttribute("aria-invalid", "true");
    expect(url).toHaveAccessibleDescription("Indique l'adresse GitHub du dépôt, sous la forme https://github.com/organisation/depot.");
    expect(screen.queryByTestId("settings-refusal")).toBeNull();
    expect(writes(calls)).toHaveLength(0);
    fireEvent.change(screen.getByLabelText("Adresse du dépôt"), { target: { value: "https://github.com/exemple/savoirs" } });
    fireEvent.change(screen.getByLabelText("Jeton (dépôt privé)"), { target: { value: "jeton-essai" } });
    fireEvent.click(screen.getByTestId("repo-add"));
    await waitFor(() => expect(announcement()).toHaveTextContent("Dépôt ajouté."));
    expect(writes(calls)).toEqual([
      { url: "/api/v1/hub_settings/nova_skill_repos", method: "POST", body: { nova_skill_repo: { repo_url: "https://github.com/exemple/savoirs", access_token: "jeton-essai" } } },
    ]);
  });

  it("une adresse hors GitHub est refusée sans appel ; un 422 du serveur se lit sur le champ", async () => {
    const { calls } = stub({
      responses: { "POST /api/v1/hub_settings/nova_skill_repos": [{ error: { code: "repo_already_registered", message: "Ce dépôt est déjà enregistré." } }, 422] },
    });
    renderPage("/hub/settings/nova");
    const url = await screen.findByLabelText("Adresse du dépôt");
    fireEvent.change(url, { target: { value: "https://exemple.org/semisto/nova" } });
    fireEvent.click(screen.getByTestId("repo-add"));
    await waitFor(() => expect(url).toHaveAttribute("aria-invalid", "true"));
    expect(writes(calls)).toHaveLength(0);

    fireEvent.change(url, { target: { value: "https://github.com/exemple/savoirs" } });
    fireEvent.click(screen.getByTestId("repo-add"));
    await waitFor(() => expect(url).toHaveAccessibleDescription("Ce dépôt est déjà enregistré."));
    expect(url).toHaveAttribute("aria-invalid", "true");
    expect(url).toHaveFocus();
  });

  it("retirer un dépôt : la ligne disparaît, le retrait est annoncé et le focus va à « Dépôts de savoirs »", async () => {
    stub();
    renderPage("/hub/settings/nova");
    fireEvent.click(await screen.findByRole("button", { name: "Retirer le dépôt https://github.com/exemple/nova-skills" }));
    fireEvent.click(await screen.findByTestId("repo-delete-yes"));
    await waitFor(() => expect(announcement()).toHaveTextContent("Dépôt retiré."));
    await waitFor(() => expect(screen.queryByTestId("nova-repos")).toBeNull());
    await attendreFocus("heading", { name: "Dépôts de savoirs" });
  });

  it("modifier puis retirer un savoir : Annuler et Échap rendent le focus à « Retirer » ; retiré, le focus va à « Ajouter un savoir »", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/nova");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Horaires de la pépinière »" }));
    await screen.findByRole("heading", { name: "Modifier « Horaires de la pépinière »" });
    fireEvent.click(screen.getByTestId("nova-delete-open"));
    fireEvent.click(await screen.findByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(screen.getByTestId("nova-delete-open")).toHaveFocus());
    fireEvent.click(screen.getByTestId("nova-delete-open"));
    const question = await screen.findByText("Retirer « Horaires de la pépinière » ? Nova ne le saura plus.");
    fireEvent.keyDown(question, { key: "Escape" });
    await waitFor(() => expect(screen.getByTestId("nova-delete-open")).toHaveFocus());
    expect(writes(calls)).toHaveLength(0);

    fireEvent.click(screen.getByTestId("nova-delete-open"));
    fireEvent.click(await screen.findByTestId("nova-delete-yes"));
    await waitFor(() => expect(announcement()).toHaveTextContent("« Horaires de la pépinière » retiré."));
    await waitFor(() => expect(screen.getByTestId("nova-add-skill")).toHaveFocus());
    expect(screen.queryByRole("button", { name: "Modifier « Horaires de la pépinière »" })).toBeNull();
  });

  it("enregistrer un savoir modifié rend le focus à son « Modifier »", async () => {
    stub();
    renderPage("/hub/settings/nova");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Horaires de la pépinière »" }));
    await screen.findByRole("heading", { name: "Modifier « Horaires de la pépinière »" });
    fireEvent.click(screen.getByTestId("nova-save"));
    await waitFor(() => expect(announcement()).toHaveTextContent("« Horaires de la pépinière » enregistré."));
    await attendreFocus("button", { name: "Modifier « Horaires de la pépinière »" });
  });
});
