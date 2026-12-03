import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Account, AccountChoices } from "../../api/account";
import { renderPage } from "../../test/hubSettings";
import { repondreSommaireVide } from "../../test/sommaireVide";

// Un compte fictif, ses choix, et un `fetch` qui répond à chaque geste par le
// compte modifié (comme l'API) en notant chaque appel.

const compte = (): Account => ({
  id: 1,
  name: "Léa Martin",
  first_name: "Léa",
  last_name: "Martin",
  email: "lea@exemple.org",
  timezone: "Brussels",
  locale: "fr",
  birthday: null,
  secondary_emails: [{ id: 3, email: "lea.martin@exemple.org", confirmed: false }],
  time_format: "24h",
  avatar: true,
  avatar_url: "/rails/active_storage/representations/avatar.png",
  away: { from: null, until: null, message: null, text: null },
  notifications_silenced: false,
  notifications: {
    boost_notifications: true,
    web_push_enabled: true,
    notification_scope: "all",
    event_reminders: true,
    deadline_reminders: false,
    daily_digest_enabled: false,
    quiet_hours_enabled: false,
    quiet_hours_start: null,
    quiet_hours_end: null,
    quiet_hours_days: [1, 2, 3, 4, 5],
    muted_kinds: ["checkin"],
    mutable_kinds: ["mention", "comment", "checkin"],
  },
});

const choix: AccountChoices = {
  locales: [
    { key: "fr", label: "Français" },
    { key: "en", label: "English" },
  ],
  time_formats: [
    { key: "24h", label: "24 heures (14:30)", preview: "14:30" },
    { key: "12h", label: "12 heures (2:30 PM)", preview: "2:30 PM" },
  ],
  timezones: [
    { key: "Brussels", label: "(GMT+01:00) Brussels" },
    { key: "Paris", label: "(GMT+01:00) Paris" },
  ],
  months: [
    { key: 1, label: "Janvier" },
    { key: 2, label: "Février" },
  ],
  notification_scopes: [
    { key: "all", label: "Me notifier pour tout" },
    { key: "mentions_only", label: "Seulement les messages directs et les @mentions" },
  ],
  notification_kinds: [
    { key: "mention", label: "Quand on me mentionne" },
    { key: "comment", label: "Nouveaux commentaires sur mes fils suivis" },
    { key: "checkin", label: "Demandes de check-in" },
  ],
  days: [1, 2, 3, 4, 5, 6, 0].map((d) => ({ key: d, label: ["Dim", "Lun", "Mar", "Mer", "Jeu", "Ven", "Sam"][d] ?? "" })),
};

type Call = { url: string; method: string; body?: unknown };

function stub(refus: Record<string, [unknown, number]> = {}) {
  const calls: Call[] = [];
  let a = compte();
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: a.name, first_name: "Léa", last_name: "Martin", email: a.email, kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = refus[`${method} ${url}`];
      if (r) return ok(r[0], r[1]);
      if (url === "/api/v1/account" && method === "GET") return ok({ account: a, choices: choix });
      if (url === "/api/v1/notifications/silence") return ok({ silenced: method === "POST" });
      if (url === "/api/v1/account" && method === "PATCH") a = { ...a, ...body, birthday: body.birthday_day ? { day: body.birthday_day, month: body.birthday_month } : null };
      if (url === "/api/v1/account/avatar") a = { ...a, avatar: false, avatar_url: null };
      if (url === "/api/v1/account/away" && method === "PATCH") a = { ...a, away: { from: body.away_from, until: body.away_until, message: body.away_message, text: "Absence prévue du 1 février 2027 au 5 février 2027." } };
      if (url === "/api/v1/account/away" && method === "DELETE") a = { ...a, away: { from: null, until: null, message: null, text: null } };
      return ok({ account: a });
    }),
  );
  return { calls };
}

const ecritures = (calls: Call[]) => calls.filter((c) => c.method !== "GET");

describe("Compte et réglages", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("Profil : prénom, nom, fuseau et anniversaire partent par PATCH /account et s'annoncent", async () => {
    const { calls } = stub();
    renderPage("/account");
    const prenom = await screen.findByLabelText("Prénom");
    // Le titre nomme la section ouverte (dit au lecteur d'écran en changeant de section).
    expect(screen.getByRole("heading", { level: 1, name: /^Compte et réglages\s*:\s*Profil$/ })).toBeInTheDocument();
    expect(screen.getByTestId("compte-onglet-profile")).toHaveAttribute("aria-current", "page");
    // Le mot de passe et les jetons restent en v1 : des liens ordinaires.
    expect(screen.getByTestId("compte-onglet-password")).toHaveAttribute("href", "/account/password");
    expect(screen.getByTestId("compte-email")).toHaveTextContent("lea@exemple.org");
    expect(screen.getByText(/lea\.martin@exemple\.org/)).toHaveTextContent("(pas encore confirmée)");
    fireEvent.change(prenom, { target: { value: "Léonie" } });
    const fuseau = screen.getByRole("combobox", { name: "Fuseau horaire" });
    expect(fuseau).toHaveValue("(GMT+01:00) Brussels");
    fireEvent.change(fuseau, { target: { value: "par" } });
    fireEvent.click(screen.getByRole("option", { name: "(GMT+01:00) Paris" }));
    fireEvent.change(screen.getByRole("combobox", { name: "Jour" }), { target: { value: "14" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Mois" }), { target: { value: "2" } });
    fireEvent.click(screen.getByTestId("compte-profil-enregistrer"));
    const profil = screen.getByTestId("compte-profil");
    await waitFor(() => expect(within(profil).getByRole("status")).toHaveTextContent("Profil enregistré."));
    expect(ecritures(calls)).toEqual([
      { url: "/api/v1/account", method: "PATCH", body: { first_name: "Léonie", last_name: "Martin", timezone: "Paris", birthday_day: 14, birthday_month: 2 } },
    ]);
  });

  it("Profil : un refus du serveur cite ses messages dans une alerte qui prend le focus", async () => {
    stub({ "PATCH /api/v1/account": [{ error: { code: "invalid", messages: ["Anniversaire invalide"] } }, 422] });
    renderPage("/account");
    await screen.findByLabelText("Prénom");
    fireEvent.click(screen.getByTestId("compte-profil-enregistrer"));
    const alerte = await within(screen.getByTestId("compte-profil")).findByRole("alert");
    expect(alerte).toHaveTextContent("Anniversaire invalide");
    await waitFor(() => expect(alerte).toHaveFocus());
  });

  it("Avatar : le retirer rend les initiales et pose le focus sur le lien de dépôt", async () => {
    const { calls } = stub();
    renderPage("/account");
    expect(await screen.findByTestId("compte-avatar-image")).toHaveAttribute("alt", "Ton avatar");
    fireEvent.click(screen.getByTestId("compte-avatar-retirer"));
    expect(await screen.findByRole("img", { name: "Tes initiales : LM" })).toBeInTheDocument();
    expect(screen.queryByTestId("compte-avatar-retirer")).toBeNull();
    await waitFor(() => expect(screen.getByTestId("compte-avatar-v1")).toHaveFocus());
    expect(ecritures(calls)).toEqual([{ url: "/api/v1/account/avatar", method: "DELETE", body: undefined }]);
  });

  it("Langue : la langue choisie part par PATCH /account/language", async () => {
    const { calls } = stub();
    renderPage("/account/language");
    const langue = await screen.findByLabelText("Langue de l'interface");
    fireEvent.change(langue, { target: { value: "en" } });
    fireEvent.click(screen.getByTestId("compte-langue-enregistrer"));
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Langue enregistrée : English."));
    expect(ecritures(calls)).toEqual([{ url: "/api/v1/account/language", method: "PATCH", body: { locale: "en" } }]);
  });

  it("Préférences : l'aperçu suit le format choisi ; l'absence s'enregistre puis s'efface", async () => {
    const { calls } = stub();
    renderPage("/account/preferences");
    const douze = await screen.findByLabelText("12 heures (2:30 PM)");
    expect(screen.getByTestId("compte-format-apercu")).toHaveTextContent("Aperçu : 14:30");
    fireEvent.click(douze);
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
    expect(ecritures(calls)).toEqual([
      { url: "/api/v1/account/preferences", method: "PATCH", body: { time_format: "12h" } },
      { url: "/api/v1/account/away", method: "PATCH", body: { away_from: "2027-02-01", away_until: "2027-02-05", away_message: "" } },
      { url: "/api/v1/account/away", method: "DELETE", body: undefined },
    ]);
  });

  it("Notifications : le silence bascule sur le même bouton ; le formulaire envoie tous les réglages", async () => {
    const { calls } = stub();
    renderPage("/account/notifications");
    const bouton = await screen.findByRole("button", { name: "Silencer les notifications" });
    fireEvent.click(bouton);
    await waitFor(() => expect(bouton).toHaveTextContent("Réactiver les notifications"));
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
    expect(ecritures(calls)).toEqual([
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
    const du = await screen.findByLabelText("Du");
    const au = screen.getByLabelText("Au");
    fireEvent.change(au, { target: { value: "2027-02-05" } });
    fireEvent.click(screen.getByTestId("compte-absence-enregistrer"));
    await waitFor(() => expect(du).toHaveFocus());
    expect(du).toHaveAttribute("aria-invalid", "true");
    expect(du).toHaveAccessibleDescription("Choisis aussi le premier jour d'absence.");
    // Le message est une alerte, remontée à chaque erreur : dite même si le focus était déjà dans le champ.
    const premiere = screen.getByRole("alert");
    fireEvent.click(screen.getByTestId("compte-absence-enregistrer"));
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(premiere));
    expect(screen.getByRole("alert")).toHaveTextContent("Choisis aussi le premier jour d'absence.");

    fireEvent.change(du, { target: { value: "2027-02-08" } });
    expect(du).not.toHaveAttribute("aria-invalid");
    fireEvent.click(screen.getByTestId("compte-absence-enregistrer"));
    await waitFor(() => expect(au).toHaveFocus());
    expect(au).toHaveAccessibleDescription("Le dernier jour ne peut pas précéder le premier.");

    fireEvent.change(au, { target: { value: "" } });
    fireEvent.click(screen.getByTestId("compte-absence-enregistrer"));
    await waitFor(() => expect(au).toHaveAccessibleDescription("Choisis aussi le dernier jour d'absence."));
    expect(au).toHaveFocus();
    expect(ecritures(calls)).toEqual([]);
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
    expect(ecritures(calls)).toEqual([]);
  });
});
