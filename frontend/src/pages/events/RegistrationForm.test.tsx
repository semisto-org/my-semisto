import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { FormEditor } from "../../api/registrationForm";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const KINDS = [
  { value: "short_text", label: "Texte court", choice: false },
  { value: "long_text", label: "Texte long", choice: false },
  { value: "single_choice", label: "Choix unique", choice: true },
  { value: "dropdown", label: "Liste déroulante", choice: true },
];

const BASE: FormEditor = {
  event: { id: 5, title: "Chantier participatif", url: "/schedule_entries/5", hub_id: 1, cancelled: false },
  persisted: true,
  preview_url: "http://localhost/events/jeton/register",
  title: "Plantons ensemble",
  description_html: "<p>Le programme</p>",
  phone_requirement: "optional",
  fields: [
    { id: "f_repas001", kind: "dropdown", label: "Repas", help: "", required: true, options: ["Végé", "Omni"] },
    { id: "f_mot00001", kind: "long_text", label: "Un mot", help: "Facultatif", required: false, options: [] },
  ],
  submit_label: "",
  thank_you_title: "",
  thank_you_message_html: "",
  practical_info_html: "<p>Des bottes</p>",
  enabled: true,
  kinds: KINDS,
  phone_requirements: [
    { value: "hidden", label: "Ne pas demander" },
    { value: "optional", label: "Facultatif" },
    { value: "required", label: "Obligatoire" },
  ],
  max_fields: 30,
  placeholders: { title: "Chantier participatif", submit_label: "Je m'inscris", thank_you_title: "Merci", thank_you_message: "Merci !", description: "Le programme…", practical_info: "Quoi apporter…" },
};

type Call = { url: string; method: string; body?: Record<string, unknown>; hub?: string };

function stub(data: FormEditor, writing?: (b: Record<string, unknown>) => { status: number; body: unknown }) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? (JSON.parse(init.body as string) as Record<string, unknown>) : undefined;
      calls.push({ url, method, body, hub: (init?.headers as Record<string, string> | undefined)?.["X-Hub-Id"] });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Camille Essai", first_name: "Camille", last_name: "Essai", email: "camille@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url === "/api/v1/my/events/5/registration_form/editor") {
        if (method === "PATCH" && writing) {
          const r = writing(body ?? {});
          return ok(r.body, r.status);
        }
        return ok({ registration_form: data });
      }
      return ok({});
    }),
  );
  return { calls };
}

const blocks = () => screen.getAllByTestId("form-builder-field");

describe("Éditeur du formulaire d'inscription (v2)", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'éditeur : le titre prend le focus, le formulaire tel qu'il sera lu, le hub de ?hub=", async () => {
    const { calls } = stub(BASE);
    renderPage("/events/5/registration-form?hub=1");
    await waitFocus("heading", { level: 1, name: "Formulaire d'inscription, Chantier participatif" });
    expect(calls.find((c) => c.url.endsWith("/registration_form/editor"))?.hub).toBe("1");
    expect(await screen.findByRole("textbox", { name: "Titre du formulaire" })).toHaveValue("Plantons ensemble");
    expect(screen.getByRole("link", { name: "Voir le formulaire public (nouvel onglet)" })).toHaveAttribute("href", "http://localhost/events/jeton/register");
    expect(screen.getByRole("combobox", { name: "Téléphone" })).toHaveValue("optional");
    expect(blocks()).toHaveLength(2);
    expect(within(blocks()[0]!).getByRole("textbox", { name: "Options, une par ligne" })).toHaveValue("Végé\nOmni");
    expect(within(blocks()[0]!).getByRole("checkbox", { name: "Obligatoire" })).toBeChecked();
    expect(within(blocks()[1]!).queryByRole("textbox", { name: "Options, une par ligne" })).toBeNull();
    expect(screen.getByRole("button", { name: "Monter « Repas »" })).toHaveAttribute("aria-disabled", "true");
  });

  it("ajouter un champ : le bloc arrive, sa question prend le focus", async () => {
    stub(BASE);
    renderPage("/events/5/registration-form");
    fireEvent.click(await screen.findByRole("button", { name: "Choix unique" }));
    expect(blocks()).toHaveLength(3);
    await waitFor(() => expect(document.activeElement).toBe(within(blocks()[2]!).getByRole("textbox", { name: "Question (Choix unique)" })));
    expect(within(blocks()[2]!).getByRole("textbox", { name: "Options, une par ligne" })).toBeInTheDocument();
  });

  it("déplacer garde le focus sur le geste et le dit ; retirer passe le focus au bloc voisin", async () => {
    stub(BASE);
    renderPage("/events/5/registration-form");
    fireEvent.click(await screen.findByRole("button", { name: "Descendre « Repas »" }));
    expect(within(blocks()[1]!).getByRole("textbox", { name: /Question/ })).toHaveValue("Repas");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Descendre « Repas »" })));
    await waitFor(() => expect(screen.getByTestId("form-builder-notice")).toHaveTextContent("Champ déplacé en position 2 sur 2."));
    fireEvent.click(screen.getByRole("button", { name: "Retirer « Un mot »" }));
    expect(blocks()).toHaveLength(1);
    await waitFor(() => expect(document.activeElement).toBe(within(blocks()[0]!).getByRole("textbox", { name: /Question/ })));
  });

  it("enregistrer : tout part dans l'ordre, ids gardés, l'avis le dit", async () => {
    const { calls } = stub(BASE, () => ({ status: 200, body: { registration_form: BASE, notice: "Formulaire d'inscription enregistré." } }));
    renderPage("/events/5/registration-form");
    fireEvent.change(await screen.findByRole("textbox", { name: "Titre du formulaire" }), { target: { value: "Plantons !" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Téléphone" }), { target: { value: "required" } });
    fireEvent.click(screen.getByRole("checkbox", { name: "Inscriptions ouvertes au public" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByTestId("form-builder-notice")).toHaveTextContent("Formulaire d'inscription enregistré."));
    const sending = calls.find((c) => c.method === "PATCH")!.body!;
    expect(sending).toMatchObject({ title: "Plantons !", phone_requirement: "required", enabled: false, description: "<p>Le programme</p>", practical_info: "<p>Des bottes</p>" });
    expect(sending.fields).toEqual([
      { id: "f_repas001", kind: "dropdown", label: "Repas", help: "", required: true, options: ["Végé", "Omni"] },
      { id: "f_mot00001", kind: "long_text", label: "Un mot", help: "Facultatif", required: false, options: [] },
    ]);
  });

  it("une question vide ou un choix sans option : refusé sur le bloc (aria-invalid, aria-describedby), le champ prend le focus, rien ne part", async () => {
    const { calls } = stub(BASE);
    renderPage("/events/5/registration-form");
    const options = within((await screen.findAllByTestId("form-builder-field"))[0]!).getByRole("textbox", { name: "Options, une par ligne" });
    fireEvent.change(options, { target: { value: "  " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(document.activeElement).toBe(options));
    expect(options).toHaveAttribute("aria-invalid", "true");
    expect(options).toHaveAccessibleDescription("Ajoute au moins une option, une par ligne.");
    await waitFor(() => expect(screen.getByTestId("form-builder-notice")).toHaveTextContent("1 champ à corriger : Ajoute au moins une option, une par ligne."));
    expect(calls.some((c) => c.method === "PATCH")).toBe(false);
  });

  it("le champ fautif a déjà le focus : le refus se dit quand même", async () => {
    stub(BASE);
    renderPage("/events/5/registration-form");
    const question = within((await screen.findAllByTestId("form-builder-field"))[1]!).getByRole("textbox", { name: /Question/ });
    fireEvent.change(question, { target: { value: "" } });
    question.focus();
    fireEvent.submit(screen.getByTestId("form-builder"));
    await waitFor(() => expect(screen.getByTestId("form-builder-notice")).toHaveTextContent("1 champ à corriger : Écris la question de ce champ."));
    expect(document.activeElement).toBe(question);
  });

  it("un refus du serveur sur le téléphone : porté par la liste, pas par une alerte", async () => {
    stub(BASE, () => ({ status: 422, body: { error: { code: "invalid", messages: ["x"], fields: [], form_fields: [{ attribute: "phone_requirement", message: "Téléphone n'est pas valide." }] } } }));
    renderPage("/events/5/registration-form");
    fireEvent.click(await screen.findByRole("button", { name: "Enregistrer" }));
    const phone = screen.getByRole("combobox", { name: "Téléphone" });
    await waitFor(() => expect(document.activeElement).toBe(phone));
    expect(phone).toHaveAttribute("aria-invalid", "true");
    expect(phone).toHaveAccessibleDescription("Téléphone n'est pas valide.");
    expect(screen.queryByRole("alert")).toBeNull();
  });

  it("un refus du serveur porté par un bloc ; un autre refus en alerte focalisée", async () => {
    let tour = 0;
    stub(BASE, () =>
      ++tour === 1
        ? { status: 422, body: { error: { code: "invalid", messages: ["x"], fields: [{ index: 1, attribute: "label", message: "Écris la question de ce champ." }] } } }
        : { status: 403, body: { error: { code: "impersonation_refused", message: "En prise d'identité, non." } } },
    );
    renderPage("/events/5/registration-form");
    fireEvent.click(await screen.findByRole("button", { name: "Enregistrer" }));
    const question = within(blocks()[1]!).getByRole("textbox", { name: /Question/ });
    await waitFor(() => expect(document.activeElement).toBe(question));
    expect(question).toHaveAttribute("aria-invalid", "true");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("En prise d'identité, non.");
    await waitFor(() => expect(document.activeElement).toBe(alert));
  });

  it("un échec de chargement propose « Réessayer »", async () => {
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      return Promise.resolve(new Response(JSON.stringify({ error: { code: "boom" } }), { status: 500 }));
    }));
    renderPage("/events/5/registration-form");
    expect(await screen.findByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });
});
