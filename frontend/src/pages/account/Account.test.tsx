import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { writings, leaRatio, stub } from "../../test/account";


describe("Compte et réglages", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("arrivée directe sur /account : le titre prend le focus, jamais BODY", async () => {
    stub();
    renderPage("/account");
    await waitFocus("heading", { level: 1, name: /Compte et réglages/ });
    expect(document.activeElement).not.toBe(document.body);
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
  });

  it("Profil : prénom, nom, fuseau et anniversaire partent par PATCH /account et s'annoncent", async () => {
    const { calls } = stub();
    renderPage("/account");
    const firstName = await screen.findByLabelText("Prénom");
    // Le titre nomme la section ouverte (dit au lecteur d'écran en changeant de section).
    expect(screen.getByRole("heading", { level: 1, name: /^Compte et réglages\s*:\s*Profil$/ })).toBeInTheDocument();
    expect(screen.getByTestId("compte-onglet-profile")).toHaveAttribute("aria-current", "page");
    expect(screen.getByTestId("compte-onglet-password")).toHaveAttribute("href", "/account/password");
    expect(screen.getByLabelText("Adresse principale")).toHaveValue("lea@exemple.org");
    fireEvent.change(firstName, { target: { value: "Léonie" } });
    const timezone = screen.getByRole("combobox", { name: "Fuseau horaire" });
    expect(timezone).toHaveValue("(GMT+01:00) Brussels");
    fireEvent.change(timezone, { target: { value: "par" } });
    fireEvent.click(screen.getByRole("option", { name: "(GMT+01:00) Paris" }));
    fireEvent.change(screen.getByRole("combobox", { name: "Jour" }), { target: { value: "14" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Mois" }), { target: { value: "2" } });
    fireEvent.click(screen.getByTestId("compte-profil-enregistrer"));
    const profile = screen.getByTestId("compte-profil");
    await waitFor(() => expect(within(profile).getByRole("status")).toHaveTextContent("Profil enregistré."));
    expect(writings(calls)).toEqual([
      { url: "/api/v1/account", method: "PATCH", body: { first_name: "Léonie", last_name: "Martin", timezone: "Paris", birthday_day: 14, birthday_month: 2 } },
    ]);
  });

  it("Profil : un refus du serveur cite ses messages dans une alerte qui prend le focus", async () => {
    stub({ "PATCH /api/v1/account": [{ error: { code: "invalid", messages: ["Anniversaire invalide"] } }, 422] });
    renderPage("/account");
    await screen.findByLabelText("Prénom");
    fireEvent.click(screen.getByTestId("compte-profil-enregistrer"));
    const alert = await within(screen.getByTestId("compte-profil")).findByRole("alert");
    expect(alert).toHaveTextContent("Anniversaire invalide");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("Profil : la part facturée de l'année se lit, avec ses trois volumes, sa valorisation et le lien vers « Mes heures »", async () => {
    stub();
    renderPage("/account");
    const block = await screen.findByRole("region", { name: "Facturé vs bénévole" });
    expect(within(block).getByText("Tes heures depuis le 1er janvier 2026.")).toBeInTheDocument();
    expect(within(block).getByTestId("ratio-part")).toHaveTextContent("75 % facturé");
    expect(within(block).getByText("sur 8 h")).toBeInTheDocument();
    const volumes = within(block).getAllByRole("definition").map((d) => d.textContent);
    expect(volumes).toEqual(["5 h", "1 h", "2 h"]);
    expect(within(block).getByTestId("ratio-valeur")).toHaveTextContent("250,00 €");
    expect(within(block).getByText("Valorisation de 5 h tarifées")).toBeInTheDocument();
    expect(within(block).getByRole("link", { name: "Voir mes heures sur une autre période" })).toHaveAttribute("href", "/my/timesheets");
    expect(within(block).getByRole("heading", { level: 3, name: "Facturé vs bénévole" })).toBeInTheDocument();
  });

  it("comme le menu « Mon compte » de la v1, la page mène à mon activité, sans Signets", async () => {
    stub();
    renderPage("/account/preferences");
    const shortcuts = await screen.findByRole("navigation", { name: "Mes raccourcis" });
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Compte et réglages" })).toHaveAttribute("href", "/account");
    expect(within(ariane).getByText("Préférences")).toHaveAttribute("aria-current", "page");
    expect(within(shortcuts).queryByRole("link", { name: "Signets" })).toBeNull();
    expect(within(shortcuts).getByRole("link", { name: "Mon activité" })).toHaveAttribute("href", "/my/activity");
  });

  it("Profil : une année sans heure le dit, sans « 0 % » ni montant", async () => {
    stub({}, { ratio: { ...leaRatio, share: null, total_hours: 0, within_package_hours: 0, beyond_package_hours: 0, volunteer_hours: 0, billable_hours: 0, value_cents: null, valued_hours: null } });
    renderPage("/account");
    const block = await screen.findByRole("region", { name: "Facturé vs bénévole" });
    expect(within(block).getByText("Aucune heure sur cette période.")).toBeInTheDocument();
    expect(within(block).queryByText(/%/)).toBeNull();
    expect(within(block).queryByText(/€/)).toBeNull();
  });

  it("Profil : hors d'un hub, pas de bloc", async () => {
    stub({}, { ratio: null });
    renderPage("/account");
    await screen.findByLabelText("Adresse principale");
    expect(screen.queryByTestId("compte-ratio")).toBeNull();
  });

  it("Avatar : le retirer rend les initiales et pose le focus sur le lien de dépôt", async () => {
    const { calls } = stub();
    renderPage("/account");
    expect(await screen.findByTestId("compte-avatar-image")).toHaveAttribute("alt", "Ton avatar");
    fireEvent.click(screen.getByTestId("compte-avatar-retirer"));
    expect(await screen.findByRole("img", { name: "Tes initiales : LM" })).toBeInTheDocument();
    expect(screen.queryByTestId("compte-avatar-retirer")).toBeNull();
    await waitFor(() => expect(screen.getByTestId("compte-avatar-fichier")).toHaveFocus());
    expect(writings(calls)).toEqual([{ url: "/api/v1/account/avatar", method: "DELETE", body: undefined }]);
  });

  it("Langue : la langue choisie sur Préférences part par PATCH /account/language", async () => {
    const { calls } = stub();
    renderPage("/account/preferences");
    const language = await screen.findByLabelText("Langue de l'interface");
    fireEvent.change(language, { target: { value: "en" } });
    fireEvent.click(screen.getByTestId("compte-langue-enregistrer"));
    await waitFor(() =>
      expect(within(screen.getByTestId("compte-langue")).getByRole("status")).toHaveTextContent("Langue enregistrée : English."),
    );
    expect(writings(calls)).toEqual([{ url: "/api/v1/account/language", method: "PATCH", body: { locale: "en" } }]);
  });

  it("Préférences#absence (« Signaler une absence » de la fiche) : le titre du bloc Absence prend le focus", async () => {
    stub();
    renderPage("/account/preferences#absence");
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: "Absence" })).toHaveFocus());
  });

  it("Préférences : l'aperçu suit le format choisi ; l'absence s'enregistre puis s'efface", async () => {
    const { calls } = stub();
    renderPage("/account/preferences");
    const twelve = await screen.findByLabelText("12 heures (2:30 PM)");
    expect(screen.getByTestId("compte-format-apercu")).toHaveTextContent("Aperçu : 14:30");
    fireEvent.click(twelve);
    expect(screen.getByTestId("compte-format-apercu")).toHaveTextContent("Aperçu : 2:30 PM");
    fireEvent.click(screen.getByTestId("compte-format-enregistrer"));
    await waitFor(() => expect(within(screen.getByTestId("compte-format-heure")).getByRole("status")).toHaveTextContent("Format de l'heure enregistré"));

    expect(screen.queryByTestId("compte-absence-retour")).toBeNull();
    fireEvent.change(screen.getByLabelText("Du"), { target: { value: "2027-02-01" } });
    fireEvent.change(screen.getByLabelText("Au"), { target: { value: "2027-02-05" } });
    fireEvent.click(screen.getByTestId("compte-absence-enregistrer"));
    expect(await screen.findByTestId("compte-absence-actuelle")).toHaveTextContent("Absence prévue du 1 février 2027 au 5 février 2027.");
    fireEvent.click(screen.getByTestId("compte-absence-retour"));
    await waitFor(() => expect(screen.queryByTestId("compte-absence-actuelle")).toBeNull());
    await waitFor(() => expect(screen.getByLabelText("Du")).toHaveFocus());
    expect(screen.getByLabelText("Du")).toHaveValue("");
    expect(writings(calls)).toEqual([
      { url: "/api/v1/account/preferences", method: "PATCH", body: { time_format: "12h" } },
      { url: "/api/v1/account/away", method: "PATCH", body: { away_from: "2027-02-01", away_until: "2027-02-05", away_message: "" } },
      { url: "/api/v1/account/away", method: "DELETE", body: undefined },
    ]);
  });

  it("Notifications : le silence bascule sur le même bouton ; le formulaire envoie tous les réglages", async () => {
    const { calls } = stub();
    renderPage("/account/notifications");
    const button = await screen.findByRole("button", { name: "Silencer les notifications" });
    fireEvent.click(button);
    await waitFor(() => expect(button).toHaveTextContent("Réactiver les notifications"));
    expect(screen.getByTestId("compte-silence-etat")).toHaveTextContent("Les notifications sont coupées");

    // Les types sourdinés sont décochés ; les détails des heures n'apparaissent qu'au choix.
    expect(screen.getByLabelText("Demandes de check-in")).not.toBeChecked();
    expect(screen.queryByTestId("compte-quand-details")).toBeNull();
    fireEvent.click(screen.getByLabelText("Quand on me mentionne"));
    fireEvent.click(screen.getByLabelText("Seulement les messages directs et les @mentions"));
    fireEvent.click(screen.getByLabelText("Seulement pendant mes heures de travail"));
    fireEvent.change(screen.getByLabelText("De"), { target: { value: "08:30" } });
    fireEvent.change(screen.getByLabelText("À"), { target: { value: "18:00" } });
    fireEvent.click(screen.getByLabelText("Sam"));
    fireEvent.click(screen.getByTestId("compte-notifications-enregistrer"));
    await waitFor(() => expect(within(screen.getByTestId("compte-notifications")).getByRole("status")).toHaveTextContent("Préférences de notification enregistrées."));
    expect(writings(calls)).toEqual([
      { url: "/api/v1/notifications/silence", method: "POST", body: undefined },
      {
        url: "/api/v1/account/notifications",
        method: "PATCH",
        body: {
          notification_scope: "mentions_only",
          notify_kinds: ["comment"],
          boost_notifications: true,
          event_reminders: true,
          deadline_reminders: false,
          web_push_enabled: true,
          daily_digest_enabled: false,
          quiet_hours_enabled: true,
          quiet_hours_start: "08:30",
          quiet_hours_end: "18:00",
          quiet_hours_days: [1, 2, 3, 4, 5, 6],
        },
      },
    ]);
  });

  it("Absence : les dates incohérentes sont dites sur le bon champ, focalisé, sans envoi ; toucher au champ efface", async () => {
    const { calls } = stub();
    renderPage("/account/preferences");
    const from = await screen.findByLabelText("Du");
    const to = screen.getByLabelText("Au");
    fireEvent.change(to, { target: { value: "2027-02-05" } });
    fireEvent.click(screen.getByTestId("compte-absence-enregistrer"));
    await waitFor(() => expect(from).toHaveFocus());
    expect(from).toHaveAttribute("aria-invalid", "true");
    expect(from).toHaveAccessibleDescription("Choisis aussi le premier jour d'absence.");
    // Le message est une alerte, remontée à chaque erreur : dite même si le focus était déjà dans le champ.
    const first = screen.getByRole("alert");
    fireEvent.click(screen.getByTestId("compte-absence-enregistrer"));
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(first));
    expect(screen.getByRole("alert")).toHaveTextContent("Choisis aussi le premier jour d'absence.");

    fireEvent.change(from, { target: { value: "2027-02-08" } });
    expect(from).not.toHaveAttribute("aria-invalid");
    fireEvent.click(screen.getByTestId("compte-absence-enregistrer"));
    await waitFor(() => expect(to).toHaveFocus());
    expect(to).toHaveAccessibleDescription("Le dernier jour ne peut pas précéder le premier.");

    fireEvent.change(to, { target: { value: "" } });
    fireEvent.click(screen.getByTestId("compte-absence-enregistrer"));
    await waitFor(() => expect(to).toHaveAccessibleDescription("Choisis aussi le dernier jour d'absence."));
    expect(to).toHaveFocus();
    expect(writings(calls)).toEqual([]);
  });

  it("Notifications : les heures de travail demandent un début et une fin, dits sur le champ", async () => {
    const { calls } = stub();
    renderPage("/account/notifications");
    fireEvent.click(await screen.findByLabelText("Seulement pendant mes heures de travail"));
    fireEvent.click(screen.getByTestId("compte-notifications-enregistrer"));
    const de = screen.getByLabelText("De");
    await waitFor(() => expect(de).toHaveFocus());
    expect(de).toHaveAccessibleDescription("Choisis l'heure où commence ta journée de travail.");
    fireEvent.change(de, { target: { value: "08:30" } });
    fireEvent.click(screen.getByTestId("compte-notifications-enregistrer"));
    const a = screen.getByLabelText("À");
    await waitFor(() => expect(a).toHaveFocus());
    expect(a).toHaveAccessibleDescription("Choisis l'heure où finit ta journée de travail.");
    expect(writings(calls)).toEqual([]);
  });
});
