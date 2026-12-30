import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ListingForm } from "../../api/myMarketplaceListing";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

vi.mock("../../api/directUpload", async (original) => ({
  ...(await original<typeof import("../../api/directUpload")>()),
  sendFile: vi.fn((file: File, { progres: progress }: { progres?: (f: number) => void }) => {
    progress?.(0.5);
    // A file named « lost… » never arrives: the upload fails.
    return new Promise((ok, ko) => setTimeout(() => (file.name.startsWith("lost") ? ko(new Error("network")) : ok(`signed-${file.name}`)), 5));
  }),
}));

// Fictitious people.
const ME = {
  me: {
    id: 1, name: "Léa Exemple", first_name: "Léa", last_name: "Exemple", email: "lea.exemple@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const FORM: ListingForm = {
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  default_hub_id: 2,
  kinds: [
    { value: "product", label: "Produit" },
    { value: "service", label: "Service" },
    { value: "rental", label: "Location" },
  ],
  max_photos: 5,
  max_photo_bytes: 10 * 1024 * 1024,
  photo_types: ["image/jpeg", "image/png", "image/webp", "image/heic", "image/heif"],
  listing: null,
};

const EDIT: ListingForm = {
  ...FORM,
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  default_hub_id: 1,
  listing: {
    id: 5, hub_id: 1, kind: "product", title: "Confiture de cornouilles", status: "published",
    description_html: "<div>Du pot.</div>", price_semos: "0,5", donation_euros: "", unit: "le pot",
    unlimited: false, stock: 5, location_kind: "pickup", location: "Yvoir", validated: true, mine: true, author_name: "Léa Exemple",
    photos: [{ id: 31, url: "/rails/active_storage/a.jpg" }, { id: 32, url: "/rails/active_storage/b.jpg" }],
  },
};

type Reply = { status: number; body: unknown };
const CREATED: Reply = { status: 201, body: { marketplace_listing: { id: 8, message: "C'est en ligne. La modération relira ton annonce bientôt." } } };

function stub({ form = FORM, save = CREATED as Reply | Reply[] } = {}) {
  const sent: { url: string; method: string; body: Record<string, unknown> }[] = [];
  const folded = Array.isArray(save) ? [...save] : null;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const reply = (r: Reply) => Promise.resolve(new Response(JSON.stringify(r.body), { status: r.status }));
      if (url.endsWith("/me")) return reply({ status: 200, body: ME });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.match(/\/my\/marketplace\/listings(\/\d+)?$/) && (method === "POST" || method === "PATCH")) {
        sent.push({ url, method, body: JSON.parse(String(init.body)) });
        return reply(folded ? (folded.shift() ?? CREATED) : (save as Reply));
      }
      if (url.endsWith("/listings/new") || url.endsWith("/listings/5/edit")) return reply({ status: 200, body: { marketplace_listing_form: structuredClone(form) } });
      if (url.match(/\/my\/marketplace\/listings\/\d+$/))
        return reply({ status: 200, body: { marketplace_listing_page: { ...structuredClone(EDIT.listing), id: 8, hub: null, kind_label: "Produit", price: { semos: "1 Semos", donation: null }, location: "Retrait à Namur", online: false, stock: "10 disponibles", author: { id: 1, name: "Léa Exemple", initials: "LE", avatar_url: null, directory_url: "/my/directory/1" }, mine: true, withdrawal_reason: null, reward: null, moderator: false, can_edit: true, can_request: false, title: "Greffons de pommier" } } });
      return reply({ status: 404, body: { error: { code: "not_found" } } });
    }),
  );
  return sent;
}

function renderPage(entry = "/marketplace/new") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const form = () => screen.getByTestId("marketplace-form");
const text = (name: string | RegExp) => within(form()).getByRole("textbox", { name });
const type = (name: string | RegExp, value: string) => fireEvent.change(text(name), { target: { value } });
const submit = (name = "Publier") => fireEvent.click(within(form()).getByRole("button", { name }));

describe("Marketplace listing form", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("publish: the v1 fields, the wallet hub first, then the listing page with the v1 message", async () => {
    const sent = stub();
    const router = renderPage();
    await screen.findByTestId("marketplace-form");
    await waitFocus("heading", { level: 1, name: "Publier une annonce" });
    expect(within(form()).getByRole("combobox", { name: "Pour" })).toHaveValue("2");
    expect(within(form()).getByRole("group", { name: "Type" })).toBeInTheDocument();
    expect(within(form()).getByRole("radio", { name: "Produit" })).toBeChecked();
    type("Titre", "Greffons de pommier");
    type("En Semos", "1");
    type("Par", "le greffon");
    fireEvent.change(within(form()).getByRole("spinbutton", { name: "En stock" }), { target: { value: "10" } });
    type("Commune", "Namur");
    fireEvent.click(within(form()).getByRole("checkbox", { name: "Mon annonce est en lien avec le jardin-forêt" }));
    submit();
    await waitFor(() => expect(router.state.location.pathname).toBe("/marketplace/8"));
    expect(sent).toEqual([
      {
        url: "/api/v1/my/marketplace/listings",
        method: "POST",
        body: {
          hub_id: 2, kind: "product", title: "Greffons de pommier", description: "", price_semos: "1", donation_euros: "", unit: "le greffon",
          unlimited: false, stock: "10", location_kind: "pickup", location: "Namur", forest_garden_pledge: true, photos: [], remove_photo_ids: [],
        },
      },
    ]);
    await waitFor(() => expect(screen.getByTestId("message-navigation")).toHaveTextContent("C'est en ligne."));
  });

  it("the kind of the address (v1 /marketplace/new?kind=) is the starting kind; an unknown one is ignored", async () => {
    stub();
    renderPage("/marketplace/new?kind=rental");
    await screen.findByTestId("marketplace-form");
    expect(within(form()).getByRole("radio", { name: "Location" })).toBeChecked();
    cleanup();
    renderPage("/marketplace/new?kind=nope");
    await screen.findByTestId("marketplace-form");
    expect(within(form()).getByRole("radio", { name: "Location" })).not.toBeChecked();
  });

  it("a rental has no unit, unlimited has no stock, online has no place, as in v1", async () => {
    const sent = stub();
    renderPage();
    await screen.findByTestId("marketplace-form");
    type("Par", "le pot");
    fireEvent.click(within(form()).getByRole("radio", { name: "Location" }));
    expect(within(form()).queryByRole("textbox", { name: "Par" })).not.toBeInTheDocument();
    fireEvent.click(within(form()).getByRole("checkbox", { name: /Quantité illimitée/ }));
    expect(within(form()).queryByRole("spinbutton", { name: "En stock" })).not.toBeInTheDocument();
    fireEvent.click(within(form()).getByRole("radio", { name: "En visio" }));
    expect(within(form()).queryByRole("textbox", { name: "Commune" })).not.toBeInTheDocument();
    submit();
    await waitFor(() => expect(sent).toHaveLength(1));
    expect(sent[0]!.body).toMatchObject({ kind: "rental", unit: "", unlimited: true, stock: "", location_kind: "online", location: "" });
  });

  it("the server names the fields at fault: each says it, the first takes the focus", async () => {
    stub({
      save: {
        status: 422,
        body: {
          error: {
            code: "invalid",
            message: "…",
            fields: {
              title: ["Titre doit être rempli(e)"],
              base: ["Indique un prix en Semos ou un don à Semisto"],
              forest_garden_pledge: ["Le lien avec le jardin-forêt doit être coché"],
            },
          },
        },
      },
    });
    renderPage();
    await screen.findByTestId("marketplace-form");
    submit();
    await waitFor(() => expect(text("Titre")).toHaveFocus());
    expect(text("Titre")).toHaveAttribute("aria-invalid", "true");
    expect(text("Titre")).toHaveAccessibleDescription("Titre doit être rempli(e)");
    expect(within(form()).getByRole("group", { name: "Le prix" })).toHaveAccessibleDescription(/Indique un prix en Semos ou un don à Semisto/);
    expect(within(form()).getByRole("checkbox", { name: "Mon annonce est en lien avec le jardin-forêt" })).toHaveAttribute("aria-invalid", "true");
    // Each field error is said (a keyed alert), and no general alert is added.
    expect(within(form()).getAllByRole("alert").map((a) => a.textContent)).toEqual([
      "Titre doit être rempli(e)",
      "Indique un prix en Semos ou un don à Semisto",
      "Le lien avec le jardin-forêt doit être coché",
    ]);
  });

  it("the same refusal again, the focus already on its field: the error is said again (a new alert)", async () => {
    const refused = { status: 422, body: { error: { code: "invalid", message: "…", fields: { base: ["Indique un prix en Semos ou un don à Semisto"] } } } };
    stub({ save: [refused, refused] });
    renderPage();
    await screen.findByTestId("marketplace-form");
    submit();
    const first = await within(form()).findByRole("alert");
    await waitFor(() => expect(first).toHaveFocus());
    fireEvent.submit(form());
    await waitFor(() => expect(within(form()).getByRole("alert")).not.toBe(first));
    expect(within(form()).getByRole("alert")).toHaveTextContent("Indique un prix en Semos ou un don à Semisto");
    await waitFor(() => expect(within(form()).getByRole("alert")).toHaveFocus());
  });

  it("a photo problem keeps the other fields' errors; a failed upload is said without taking the focus", async () => {
    stub({ save: { status: 422, body: { error: { code: "invalid", message: "…", fields: { title: ["Titre doit être rempli(e)"] } } } } });
    renderPage();
    await screen.findByTestId("marketplace-form");
    submit();
    await waitFor(() => expect(text("Titre")).toHaveFocus());
    const input = screen.getByTestId("marketplace-photos");
    const pdf = new File(["x"], "notes.pdf", { type: "application/pdf" });
    fireEvent.change(input, { target: { files: [pdf] } });
    const titleError = screen.getByText("Titre doit être rempli(e)");
    const wrong = await screen.findByText("notes.pdf n'est pas une photo (JPEG, PNG, WebP ou HEIC).");
    expect(wrong).toHaveAttribute("role", "alert");
    expect(text("Titre")).toHaveAccessibleDescription("Titre doit être rempli(e)");
    // The title's error is not remounted, so it is not said again.
    expect(screen.getByText("Titre doit être rempli(e)")).toBe(titleError);
    // The same wrong file again, the focus already on the field: a new alert.
    fireEvent.change(input, { target: { files: [pdf] } });
    await waitFor(() => expect(screen.getByText("notes.pdf n'est pas une photo (JPEG, PNG, WebP ou HEIC).")).not.toBe(wrong));

    text("Titre").focus();
    fireEvent.change(input, { target: { files: [new File(["x"], "lost.png", { type: "image/png" })] } });
    const failed = await screen.findByText("lost.png n'a pas pu être envoyée. Réessaie.");
    expect(failed).toHaveAttribute("role", "alert");
    expect(text("Titre")).toHaveFocus();
    expect(text("Titre")).toHaveAccessibleDescription("Titre doit être rempli(e)");
  });

  it("the same failure twice: a new alert each time, and it takes the focus", async () => {
    stub({ save: { status: 500, body: {} } });
    renderPage();
    await screen.findByTestId("marketplace-form");
    submit();
    const first = await within(form()).findByRole("alert");
    expect(first).toHaveTextContent("L'annonce n'a pas pu être enregistrée.");
    await waitFor(() => expect(first).toHaveFocus());
    submit();
    await waitFor(() => expect(within(form()).getByRole("alert")).not.toBe(first));
    await waitFor(() => expect(within(form()).getByRole("alert")).toHaveFocus());
  });

  it("photos leave when picked; a file that is not a photo, or too many, is refused before sending", async () => {
    const sent = stub();
    renderPage();
    await screen.findByTestId("marketplace-form");
    const input = screen.getByTestId("marketplace-photos");
    const png = (name: string) => new File(["x"], name, { type: "image/png" });
    fireEvent.change(input, { target: { files: [png("a.png"), new File(["x"], "notes.pdf", { type: "application/pdf" })] } });
    await waitFor(() => expect(screen.getByTestId("marketplace-form-announce")).toHaveTextContent("a.png est prête."));
    expect(screen.getByText("notes.pdf n'est pas une photo (JPEG, PNG, WebP ou HEIC).")).toBeInTheDocument();
    await waitFor(() => expect(input).toHaveFocus());
    fireEvent.change(input, { target: { files: [png("b.png"), png("c.png"), png("d.png"), png("e.png"), png("f.png")] } });
    expect(await screen.findByText("5 photos au plus : f.png n'est pas ajoutée.")).toBeInTheDocument();
    await waitFor(() => expect(within(screen.getByTestId("marketplace-new-photos")).getAllByText("Prête")).toHaveLength(5));

    fireEvent.click(within(screen.getByTestId("marketplace-new-photos")).getByRole("button", { name: "Retirer c.png" }));
    expect(input).toHaveFocus();
    await waitFor(() => expect(screen.getByTestId("marketplace-form-announce")).toHaveTextContent("c.png est retirée."));
    submit();
    await waitFor(() => expect(sent).toHaveLength(1));
    expect(sent[0]!.body.photos).toEqual(["signed-a.png", "signed-b.png", "signed-d.png", "signed-e.png"]);
  });

  it("an admin on someone else's listing: whose it is, no pledge asked, saved the same way", async () => {
    const sent = stub({
      form: { ...EDIT, listing: { ...EDIT.listing!, mine: false, author_name: "Camille Fictive" } },
      save: { status: 200, body: { marketplace_listing: { id: 5, message: "L'annonce est à jour." } } },
    });
    renderPage("/marketplace/5/edit");
    expect(await screen.findByTestId("marketplace-form-admin")).toHaveTextContent("Proposée par Camille Fictive. Tu la modifies en tant qu'admin.");
    expect(within(form()).queryByRole("checkbox", { name: /Mon annonce est en lien/ })).not.toBeInTheDocument();
    type("Titre", "Confiture de cornouilles sauvages");
    submit("Enregistrer");
    await waitFor(() => expect(sent).toHaveLength(1));
    expect(sent[0]).toMatchObject({ method: "PATCH", body: { title: "Confiture de cornouilles sauvages" } });
  });

  it("edit: my values, photos to remove, Enregistrer; the pledge starts unticked as in v1", async () => {
    const sent = stub({ form: EDIT, save: { status: 200, body: { marketplace_listing: { id: 5, message: "Ton annonce est à jour." } } } });
    const router = renderPage("/marketplace/5/edit");
    await screen.findByTestId("marketplace-form");
    expect(screen.getByRole("heading", { level: 1, name: "Modifier l'annonce" })).toBeInTheDocument();
    expect(within(form()).queryByRole("combobox", { name: "Pour" })).not.toBeInTheDocument();
    expect(text("Titre")).toHaveValue("Confiture de cornouilles");
    expect(text("En Semos")).toHaveValue("0,5");
    expect(within(form()).getByRole("checkbox", { name: "Mon annonce est en lien avec le jardin-forêt" })).not.toBeChecked();
    fireEvent.click(within(screen.getByTestId("marketplace-existing-photos")).getByRole("checkbox", { name: "Retirer la photo 2" }));
    type("En Semos", "1");
    submit("Enregistrer");
    await waitFor(() => expect(router.state.location.pathname).toBe("/marketplace/5"));
    expect(sent[0]!).toMatchObject({ url: "/api/v1/my/marketplace/listings/5", method: "PATCH" });
    expect(sent[0]!.body).toMatchObject({ title: "Confiture de cornouilles", price_semos: "1", description: "<div>Du pot.</div>", remove_photo_ids: [32] });
    expect(sent[0]!.body).not.toHaveProperty("hub_id");
  });
});
