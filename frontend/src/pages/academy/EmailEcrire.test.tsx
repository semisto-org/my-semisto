import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FormulaireMessage, PageMessage } from "../../api/academyEmails";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url, compte: null, solde_cents: null });
const ENTETE: FormulaireMessage["entete"] = {
  session: {
    projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" }, type: null,
    du: "2027-01-09", au: "2027-01-10", lieu: "Les 4 Sources", animateurs: [], annulee: false, jour_j: null,
  },
  onglets: [onglet("inscrits", "Inscrit·es", "/app/academy/sessions/4"), onglet("emails", "E-mails", "/app/academy/sessions/4/emails")],
  reglages: "/app/academy/sessions/4/reglages",
};

const FORM: FormulaireMessage = {
  id: 4, entete: ENTETE, emails_url: "/app/academy/sessions/4/emails",
  channel: "Part de l'app au nom de formations@semisto.org, avec formations@ en copie.",
  candidates: [
    { registration_id: 101, name: "Ada EXEMPLE", email: "ada@exemple.org", checked: true },
    { registration_id: 102, name: "Bruno EXEMPLE", email: "bruno@exemple.org", checked: true },
    { registration_id: 103, name: "Sans ADRESSE", email: null, checked: false },
  ],
  recipients_hint: "Les inscriptions en cours (confirmées et inscrites).",
  modes: [
    { value: "bcc", label: "En Cci", hint: "Chacun·e ne voit que formations@." },
    { value: "visible", label: "Adresses visibles", hint: "Tout le monde voit les adresses des autres." },
  ],
  facilitators: [{ name: "Fanny FORMATRICE", email: "fanny@exemple.org" }],
  subject_placeholder: "Concevoir sa forêt comestible : infos pratiques",
  body_placeholder: "Bonjour à toutes et à tous,",
  footer_hint: "Ajouté en bas de l'email : le lien vers la page de l'activité.",
  max_bytes: 18 * 1024 * 1024,
  files_hint: "18 Mo au total au plus.",
  documents: [{ id: 300, name: "Plan d'accès", size: 2048, size_label: "2 Ko" }],
  reusable: [{ id: 60, label: "Infos de l'an passé, Session de printemps (3 mars 2026)" }],
  source: null,
};

const SOURCE: FormulaireMessage = {
  ...FORM,
  reusable: [{ id: 61, label: "Infos d'automne, Session d'automne (3 oct. 2026)" }],
  source: {
    id: 60, subject: "Infos de l'an passé", body_html: "<p>Rendez-vous à la ferme.</p>", recipients_mode: "visible",
    reused_from: "Repris de « Infos de l'an passé » (Session de printemps, 3 mars 2026). Relis les dates et les lieux avant d'envoyer.",
    files: [{ id: 900, name: "carte.pdf", size: 4096, size_label: "4 Ko" }],
  },
};

const MESSAGE: PageMessage = {
  id: 71, entete: ENTETE, emails_url: "/app/academy/sessions/4/emails", can_retry: false,
  subject: "Infos pratiques", status: "sending", status_label: "En cours d'envoi", by: "Écrit par Léa Martin", error: null,
  from: "Semisto Academy <formations@>", mode: "En Cci", cc: [], files: [], body_html: "<p>Bottes.</p>", delivered: [], excluded: [],
};

type Ecriture = { url: string; corps: Record<string, unknown> };

function stub({ form = FORM, envoi = [{ message: { id: 71 } }, 201] as [unknown, number], statutForm = 200 } = {}) {
  const ecritures: Ecriture[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const chemin = url.replace(/^\/api\/v1/, "");
      if (init?.method === "POST") {
        ecritures.push({ url: chemin, corps: JSON.parse(String(init.body)) });
        return ok(envoi[0], envoi[1]);
      }
      if (chemin === "/my/academy/sessions/4/messages/new") return statutForm === 200 ? ok({ academy_session_message_form: form }) : ok({ error: { code: "read_only_project" } }, statutForm);
      if (chemin === "/my/academy/sessions/4/messages/new?from=60") return ok({ academy_session_message_form: SOURCE });
      if (chemin === "/my/academy/sessions/4/messages/71") return ok({ academy_session_message: MESSAGE });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { ecritures };
}

function renderPage(entree = "/academy/sessions/4/messages/new") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const ecrireCorps = (html: string) => {
  const champ = screen.getByRole("textbox", { name: "Message" });
  champ.innerHTML = html;
  fireEvent.input(champ);
};

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Academy, écrire aux participant·es", () => {
  it("live registrations are checked, no address cannot be; a search narrows the list and unchecks only what it shows", async () => {
    stub();
    renderPage();
    const dest = await screen.findByTestId("message-recipients");
    expect(screen.getByRole("group", { name: "Destinataires · 2 personnes" })).toBeInTheDocument();
    expect(within(dest).getByRole("checkbox", { name: /Ada EXEMPLE/ })).toBeChecked();
    expect(within(dest).getByRole("checkbox", { name: /Sans ADRESSE/ })).toBeDisabled();
    expect(within(dest).getByText("pas d'adresse e-mail")).toBeInTheDocument();

    fireEvent.change(within(dest).getByRole("searchbox", { name: "Chercher une personne" }), { target: { value: "bruno" } });
    expect(within(dest).getAllByTestId("message-recipient")).toHaveLength(1);
    fireEvent.click(within(dest).getByRole("button", { name: "Décocher celles-ci" }));
    expect(screen.getByTestId("ecrire-annonce")).toHaveTextContent("1 personne décochée.");
    fireEvent.change(within(dest).getByRole("searchbox", { name: "Chercher une personne" }), { target: { value: "" } });
    expect(within(dest).getByRole("checkbox", { name: /Bruno EXEMPLE/ })).not.toBeChecked();
    expect(within(dest).getByRole("checkbox", { name: /Ada EXEMPLE/ })).toBeChecked();
    expect(screen.getByRole("group", { name: "Destinataires · 1 personne" })).toBeInTheDocument();
  });

  it("sends what was chosen, then opens the email as it leaves, title focused and the sending said", async () => {
    const { ecritures } = stub();
    const router = renderPage();
    await screen.findByTestId("message-form");
    fireEvent.click(screen.getByRole("radio", { name: /Adresses visibles/ }));
    fireEvent.click(screen.getByRole("checkbox", { name: /Les animateur·rices de la session/ }));
    fireEvent.click(screen.getByRole("checkbox", { name: /Plan d'accès/ }));
    fireEvent.change(screen.getByRole("textbox", { name: "Objet" }), { target: { value: "  Infos pratiques " } });
    ecrireCorps("<p>Prends tes bottes.</p>");
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));

    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/sessions/4/messages/71"));
    expect(ecritures).toEqual([
      {
        url: "/participant_lists/4/messages",
        corps: {
          subject: "Infos pratiques", body: "<p>Prends tes bottes.</p>", recipients_mode: "visible", participant_ids: [101, 102],
          cc_facilitators: false, files: [], document_ids: [300], carried_file_ids: [],
        },
      },
    ]);
    await waitFor(() => expect(screen.getByRole("heading", { name: "Infos pratiques" })).toHaveFocus());
    expect(screen.getByTestId("message-annonce")).toHaveTextContent("C'est parti : l'e-mail s'envoie.");
  });

  it("refuses before sending: nobody checked, no subject, an empty body; each alert takes the focus where to fix it", async () => {
    const { ecritures } = stub();
    renderPage();
    await screen.findByTestId("message-form");
    fireEvent.click(screen.getByRole("button", { name: "Tout décocher" }));
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Coche au moins une personne à qui écrire.");
    await waitFor(() => expect(screen.getByRole("checkbox", { name: /Ada EXEMPLE/ })).toHaveFocus());
    const groupe = screen.getByRole("group", { name: /^Destinataires/ });
    expect(groupe).toHaveAttribute("aria-invalid", "true");
    expect(groupe).toHaveAccessibleDescription(/Coche au moins une personne/);

    fireEvent.click(screen.getByRole("button", { name: "Tout cocher" }));
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("L'objet manque."));
    await waitFor(() => expect(screen.getByRole("textbox", { name: "Objet" })).toHaveFocus());
    expect(screen.getByRole("textbox", { name: "Objet" })).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByRole("textbox", { name: "Objet" })).toHaveAccessibleDescription("L'objet manque.");

    fireEvent.change(screen.getByRole("textbox", { name: "Objet" }), { target: { value: "Infos" } });
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Le message est vide."));
    await waitFor(() => expect(screen.getByRole("textbox", { name: "Message" })).toHaveFocus());
    expect(screen.getByRole("textbox", { name: "Message" })).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByRole("textbox", { name: "Message" })).toHaveAccessibleDescription(/Le message est vide\./);
    expect(screen.getByRole("textbox", { name: "Objet" })).not.toHaveAttribute("aria-invalid");
    expect(ecritures).toEqual([]);
  });

  it("with nobody checked, the focus goes to the first checkable person, never a row without an address", async () => {
    stub({ form: { ...FORM, candidates: [FORM.candidates[2]!, ...FORM.candidates.slice(0, 2)] } });
    renderPage();
    await screen.findByTestId("message-form");
    fireEvent.click(screen.getByRole("button", { name: "Tout décocher" }));
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(screen.getByRole("checkbox", { name: /Ada EXEMPLE/ })).toHaveFocus());
  });

  it("starting from another email prefills it, and carries its files unless unchecked", async () => {
    const { ecritures } = stub();
    const router = renderPage();
    await screen.findByTestId("message-form");
    const choix = screen.getByRole("combobox", { name: "Repartir d'un e-mail déjà envoyé" });
    fireEvent.focus(choix);
    fireEvent.click(choix);
    fireEvent.click(await screen.findByRole("option", { name: /Infos de l'an passé/ }));
    await waitFor(() => expect(router.state.location.search).toBe("?from=60"));
    expect(await screen.findByTestId("message-reused-from")).toHaveTextContent("Repris de « Infos de l'an passé »");
    await waitFor(() => expect(screen.getByTestId("message-reused-from")).toHaveFocus());
    await waitFor(() => expect(screen.getByRole("textbox", { name: "Objet" })).toHaveValue("Infos de l'an passé"));
    expect(screen.getByRole("radio", { name: /Adresses visibles/ })).toBeChecked();
    expect(screen.getByRole("checkbox", { name: /carte\.pdf/ })).toBeChecked();

    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(ecritures).toHaveLength(1));
    expect(ecritures[0]!.corps).toMatchObject({ source_message_id: 60, carried_file_ids: [900], body: "<p>Rendez-vous à la ferme.</p>" });
  });

  it("the reuse list shows the email reused, and « Aucun » goes back to a blank page", async () => {
    stub({ form: { ...FORM } });
    const router = renderPage("/academy/sessions/4/messages/new?from=60");
    await screen.findByTestId("message-reused-from");
    const choix = screen.getByRole("combobox", { name: "Repartir d'un e-mail déjà envoyé" });
    expect(choix).toHaveValue("Infos de l'an passé");
    fireEvent.click(choix);
    fireEvent.click(await screen.findByRole("option", { name: "Aucun, partir d'une page blanche" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    await waitFor(() => expect(screen.getByRole("textbox", { name: "Objet" })).toHaveValue(""));
    await waitFor(() => expect(screen.getByRole("heading", { name: "Écrire aux participant·es" })).toHaveFocus());
  });

  it("a refusal from the server is said in an alert that takes the focus; the button can be pressed again", async () => {
    stub({ envoi: [{ error: { code: "invalid", messages: ["Pièces jointes trop lourdes."] } }, 422] });
    renderPage();
    await screen.findByTestId("message-form");
    fireEvent.change(screen.getByRole("textbox", { name: "Objet" }), { target: { value: "Infos" } });
    ecrireCorps("<p>Bottes.</p>");
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("L'e-mail n'est pas parti : Pièces jointes trop lourdes."));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveFocus());
    expect(screen.getByRole("button", { name: "Envoyer" })).not.toHaveAttribute("aria-disabled");
  });

  it("who only reads the session gets no form", async () => {
    stub({ statutForm: 403 });
    renderPage();
    expect(await screen.findByText("Tu ne fais que lire cette session : tu ne peux pas y écrire aux participant·es.")).toBeInTheDocument();
    expect(screen.queryByTestId("message-form")).not.toBeInTheDocument();
  });
});
