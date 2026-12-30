import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderPage } from "../../test/hubSettings";
import { writings, stub } from "../../test/account";

vi.mock("../../api/directUpload", () => ({ sendFile: vi.fn().mockResolvedValue("signe-avatar") }));

describe("Compte et réglages : les portes d'accès", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("Adresses : la principale se modifie, une secondaire s'ajoute, se retire après confirmation", async () => {
    const { calls } = stub();
    renderPage("/account");
    const main = await screen.findByLabelText("Adresse principale");
    fireEvent.change(main, { target: { value: "lea.neuve@exemple.org" } });
    fireEvent.change(screen.getByLabelText("Mot de passe actuel"), { target: { value: "password" } });
    fireEvent.click(screen.getByTestId("compte-email-enregistrer"));
    const block = screen.getByTestId("compte-adresses");
    await waitFor(() => expect(within(block).getByRole("status")).toHaveTextContent("Adresse principale enregistrée : lea.neuve@exemple.org."));

    fireEvent.change(screen.getByLabelText("Ajouter une adresse"), { target: { value: "lea.perso@exemple.org" } });
    fireEvent.click(screen.getByTestId("compte-email-ajouter"));
    await waitFor(() => expect(within(block).getByRole("status")).toHaveTextContent("Lien de confirmation envoyé à lea.perso@exemple.org."));
    expect(screen.getByLabelText("Ajouter une adresse")).toHaveValue("");

    const row = screen.getByText("lea.perso@exemple.org").closest("li") as HTMLElement;
    fireEvent.click(within(row).getByRole("button", { name: "Retirer" }));
    const question = await within(row).findByRole("group", { name: "Retirer lea.perso@exemple.org ? Elle ne permettra plus de se connecter." });
    // Annuler rend le focus au bouton d'origine.
    fireEvent.click(within(question).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(row).getByRole("button", { name: "Retirer" })).toHaveFocus());
    fireEvent.click(within(row).getByRole("button", { name: "Retirer" }));
    fireEvent.click(within(await within(row).findByRole("group")).getByRole("button", { name: "Retirer" }));
    await waitFor(() => expect(screen.queryByText("lea.perso@exemple.org")).toBeNull());
    await waitFor(() => expect(screen.getByLabelText("Ajouter une adresse")).toHaveFocus());

    expect(writings(calls)).toEqual([
      { url: "/api/v1/account/email", method: "PATCH", body: { email_address: "lea.neuve@exemple.org", current_password: "password" } },
      { url: "/api/v1/account/emails", method: "POST", body: { email: "lea.perso@exemple.org" } },
      { url: "/api/v1/account/emails/9", method: "DELETE", body: undefined },
    ]);
  });

  it("Adresses : une erreur va sur son champ (marqué, décrit, focalisé), avant l'envoi comme après un refus", async () => {
    const { calls } = stub({
      "PATCH /api/v1/account/email": [{ error: { code: "current_password_invalid", field: "current_password", messages: ["Mot de passe actuel n'est pas valide"] } }, 422],
      "POST /api/v1/account/emails": [{ error: { code: "invalid", field: "email", messages: ["Adresse e-mail n'est pas valide"] } }, 422],
    });
    renderPage("/account");
    const main = await screen.findByLabelText("Adresse principale");
    const password = screen.getByLabelText("Mot de passe actuel");
    fireEvent.change(main, { target: { value: "lea.neuve@exemple.org" } });
    fireEvent.click(screen.getByTestId("compte-email-enregistrer"));
    expect(await screen.findByRole("alert")).toHaveTextContent("Écris ton mot de passe actuel pour changer d'adresse.");
    await waitFor(() => expect(password).toHaveFocus());
    expect(password).toHaveAttribute("aria-invalid", "true");
    expect(password).toHaveAccessibleDescription(/Écris ton mot de passe actuel pour changer d'adresse\./);
    expect(writings(calls)).toEqual([]);

    fireEvent.change(password, { target: { value: "faux" } });
    expect(password).not.toHaveAttribute("aria-invalid");
    fireEvent.click(screen.getByTestId("compte-email-enregistrer"));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Mot de passe actuel n'est pas valide"));
    await waitFor(() => expect(password).toHaveFocus());
    expect(password).toHaveAttribute("aria-invalid", "true");

    const addition = screen.getByLabelText("Ajouter une adresse");
    fireEvent.click(screen.getByTestId("compte-email-ajouter"));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Écris l'adresse à ajouter."));
    await waitFor(() => expect(addition).toHaveFocus());
    fireEvent.change(addition, { target: { value: "pas-une-adresse" } });
    fireEvent.click(screen.getByTestId("compte-email-ajouter"));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Adresse e-mail n'est pas valide"));
    expect(addition).toHaveAttribute("aria-invalid", "true");
    expect(addition).toHaveAccessibleDescription(/Adresse e-mail n'est pas valide/);
    await waitFor(() => expect(addition).toHaveFocus());
  });

  it("Avatar : une image part en envoi direct puis par son signed_id ; un autre type est refusé sans envoi", async () => {
    const { calls } = stub();
    renderPage("/account");
    const file = await screen.findByLabelText("Mettre à jour l'avatar");
    fireEvent.change(file, { target: { files: [new File(["x"], "notes.pdf", { type: "application/pdf" })] } });
    const block = screen.getByTestId("compte-avatar");
    expect(await within(block).findByRole("alert")).toHaveTextContent("Choisis une image PNG, JPEG, WebP ou GIF.");
    expect(writings(calls)).toEqual([]);

    fireEvent.change(file, { target: { files: [new File(["x"], "moi.png", { type: "image/png" })] } });
    await waitFor(() => expect(within(block).getByRole("status")).toHaveTextContent("Avatar mis à jour."));
    expect(writings(calls)).toEqual([{ url: "/api/v1/account/avatar", method: "POST", body: { avatar: "signe-avatar" } }]);
  });

  it("Mot de passe : un refus du serveur va sur son champ, qui garde le focus et le décrit", async () => {
    const { calls } = stub({
      "PATCH /api/v1/account/password": [
        { error: { code: "current_password_invalid", field: "current_password", messages: ["Mot de passe actuel ne correspond pas à ton mot de passe actuel"] } },
        422,
      ],
    });
    renderPage("/account/password");
    const current = await screen.findByLabelText("Mot de passe actuel");
    expect(screen.getByTestId("compte-onglet-password")).toHaveAttribute("aria-current", "page");
    expect(current).toHaveAttribute("autocomplete", "current-password");
    fireEvent.change(current, { target: { value: "faux" } });
    fireEvent.change(screen.getByLabelText("Nouveau mot de passe"), { target: { value: "une phrase longue" } });
    fireEvent.change(screen.getByLabelText("Confirme le nouveau mot de passe"), { target: { value: "une phrase longue" } });
    fireEvent.click(screen.getByTestId("compte-mot-de-passe-enregistrer"));
    expect(await screen.findByRole("alert")).toHaveTextContent("ne correspond pas à ton mot de passe actuel");
    await waitFor(() => expect(current).toHaveFocus());
    expect(current).toHaveAttribute("aria-invalid", "true");
    expect(current).toHaveAccessibleDescription(/ne correspond pas à ton mot de passe actuel/);
    expect(writings(calls)).toEqual([
      { url: "/api/v1/account/password", method: "PATCH", body: { current_password: "faux", password: "une phrase longue", password_confirmation: "une phrase longue" } },
    ]);
  });

  it("Mot de passe : une confirmation qui diffère est dite sur son champ, sans envoi", async () => {
    const { calls } = stub();
    renderPage("/account/password");
    fireEvent.change(await screen.findByLabelText("Mot de passe actuel"), { target: { value: "password" } });
    fireEvent.change(screen.getByLabelText("Nouveau mot de passe"), { target: { value: "une phrase longue" } });
    const confirmation = screen.getByLabelText("Confirme le nouveau mot de passe");
    fireEvent.change(confirmation, { target: { value: "une autre phrase" } });
    fireEvent.click(screen.getByTestId("compte-mot-de-passe-enregistrer"));
    expect(await screen.findByRole("alert")).toHaveTextContent("La confirmation ne correspond pas au nouveau mot de passe.");
    await waitFor(() => expect(confirmation).toHaveFocus());
    expect(confirmation).toHaveAttribute("aria-invalid", "true");
    expect(writings(calls)).toEqual([]);
  });

  it("Mot de passe : changé, le formulaire se vide et le succès s'annonce", async () => {
    stub();
    renderPage("/account/password");
    const current = await screen.findByLabelText("Mot de passe actuel");
    fireEvent.change(current, { target: { value: "password" } });
    fireEvent.change(screen.getByLabelText("Nouveau mot de passe"), { target: { value: "une phrase longue" } });
    fireEvent.change(screen.getByLabelText("Confirme le nouveau mot de passe"), { target: { value: "une phrase longue" } });
    fireEvent.click(screen.getByTestId("compte-mot-de-passe-enregistrer"));
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Ton mot de passe a été modifié."));
    expect(current).toHaveValue("");
  });

  it("Jetons : sans aucun accès coché, l'erreur va sur le groupe des accès et le focus sur la première case, sans envoi", async () => {
    const { calls } = stub();
    renderPage("/account/api_tokens");
    fireEvent.change(await screen.findByLabelText("À quoi sert-il ?"), { target: { value: "terranova-cli" } });
    const projecto = screen.getByLabelText("projecto");
    fireEvent.click(projecto);
    fireEvent.click(screen.getByTestId("compte-jeton-creer-bouton"));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis au moins un accès pour ce jeton.");
    const group = screen.getByRole("group", { name: "Ce que ce jeton pourra atteindre" });
    expect(group).toHaveAttribute("aria-invalid", "true");
    expect(group).toHaveAccessibleDescription(/Choisis au moins un accès pour ce jeton\./);
    await waitFor(() => expect(projecto).toHaveFocus());
    expect(writings(calls)).toEqual([]);
    fireEvent.click(projecto);
    expect(group).not.toHaveAttribute("aria-invalid");
  });

  it("Jetons : le secret s'affiche une fois, focalisé ; il disparaît quand on l'a copié ; révoquer demande confirmation", async () => {
    const { calls } = stub();
    renderPage("/account/api_tokens");
    expect(await screen.findByText("Agenda partagé")).toBeInTheDocument();
    expect(screen.getByText(/Hors de ta portée pour l'instant : administratio/)).toBeInTheDocument();
    expect(screen.getByLabelText("projecto")).toBeChecked();

    fireEvent.click(screen.getByTestId("compte-jeton-creer-bouton"));
    expect(await screen.findByRole("alert")).toHaveTextContent("Dis à quoi sert ce jeton.");
    const name = screen.getByLabelText("À quoi sert-il ?");
    await waitFor(() => expect(name).toHaveFocus());
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(name).toHaveAccessibleDescription("Dis à quoi sert ce jeton.");
    expect(writings(calls)).toEqual([]);

    fireEvent.change(screen.getByLabelText("À quoi sert-il ?"), { target: { value: "terranova-cli" } });
    fireEvent.click(screen.getByLabelText("academio"));
    fireEvent.click(screen.getByTestId("compte-jeton-creer-bouton"));
    const value = await screen.findByTestId("compte-jeton-valeur");
    expect(value).toHaveValue("jeton1");
    await waitFor(() => expect(value).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "J'ai copié mon jeton" }));
    expect(screen.queryByTestId("compte-jeton-valeur")).toBeNull();
    await waitFor(() => expect(screen.getByLabelText("À quoi sert-il ?")).toHaveFocus());

    fireEvent.click(screen.getByRole("button", { name: "Révoquer « Agenda partagé »" }));
    const question = await screen.findByRole("group", { name: "Révoquer « Agenda partagé » ? Ce qui s'en sert perdra l'accès tout de suite." });
    fireEvent.click(within(question).getByRole("button", { name: "Révoquer" }));
    await waitFor(() => expect(within(screen.getByTestId("compte-jeton-21")).getByText("révoqué")).toBeInTheDocument());
    expect(screen.queryByRole("button", { name: "Révoquer « Agenda partagé »" })).toBeNull();
    expect(writings(calls)).toEqual([
      { url: "/api/v1/account/api_tokens", method: "POST", body: { name: "terranova-cli", scopes: ["projecto", "academio"] } },
      { url: "/api/v1/account/api_tokens/21", method: "DELETE", body: undefined },
    ]);
  });
});
