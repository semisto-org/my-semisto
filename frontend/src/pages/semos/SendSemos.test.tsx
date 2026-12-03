import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MesSemos } from "../../api/mySemos";
import { amountParam, type SemosTransferForm } from "../../api/mySemosTransfer";
import { repondreSommaireVide } from "../../test/sommaireVide";

// Personnes et montants fictifs.
const ME = {
  me: {
    id: 1, name: "Camille Essai", first_name: "Camille", last_name: "Essai", email: "camille.essai@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const FORM: SemosTransferForm = {
  status: "active",
  balance_cents: 123450,
  spendable_cents: 123950,
  memo_max: 140,
  recipients: [
    { id: 21, name: "Inès Exemple", city: null, initials: "IE", color: "#5B5781", avatar_url: null },
    { id: 22, name: "Noé Fictif", city: "Namur", initials: "NF", color: "#AFBD00", avatar_url: null },
  ],
};

const WALLET: MesSemos = {
  etat: "portefeuille", aujourdhui: "2026-10-20", activation: null,
  portefeuille: {
    status: "active", balance_cents: 123200, floor_cents: -500, pending_hours_cents: 0, held_hours_cents: 0,
    pending_client_share_cents: 0, next_demurrage: null, historique_reconnu: null, nouvelle_charte: null,
  },
};

type Reply = { status: number; body: unknown };
// The Idempotency-Key of each POST, in order.
let sentKeys: (string | null)[] = [];
const SENT: Reply = {
  status: 201,
  body: { my_semos_transfer: { entry_id: 9, amount_cents: 250, recipient_name: "Noé Fictif", message: "C'est envoyé : 2,5 Semos à Noé Fictif. Un email l'a prévenu·e." } },
};

function stub({ form = { status: 200, body: { my_semos_transfer: structuredClone(FORM) } } as Reply, send = SENT as Reply | Reply[] } = {}) {
  const posts: unknown[] = [];
  const replies = Array.isArray(send) ? [...send] : null;
  sentKeys = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const reply = (r: Reply) => Promise.resolve(new Response(JSON.stringify(r.body), { status: r.status }));
      if (url.endsWith("/me")) return reply({ status: 200, body: ME });
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/semos/transfers") && init.method === "POST") {
        posts.push(JSON.parse(String(init.body)));
        sentKeys.push((init.headers as Record<string, string>)["Idempotency-Key"] ?? null);
        return reply(replies ? (replies.shift() ?? SENT) : (send as Reply));
      }
      if (url.includes("/my/semos/transfer")) return reply(form);
      if (url.includes("/my/semos/wallet/entries")) return reply({ status: 200, body: { my_semos_entries: { lignes: [], total: 0, limit: 200, offset: 0 } } });
      if (url.includes("/my/semos/wallet")) return reply({ status: 200, body: { my_semos: structuredClone(WALLET) } });
      return reply({ status: 404, body: { error: { code: "not_found" } } });
    }),
  );
  return posts;
}

function renderPage(entry = "/semos/send") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const form = () => screen.getByTestId("semos-transfer-form");
const fill = ({ who, amount, memo, confirm = true }: { who?: string; amount?: string; memo?: string; confirm?: boolean }) => {
  if (who) fireEvent.click(within(form()).getByRole("radio", { name: new RegExp(who) }));
  if (amount !== undefined) fireEvent.change(within(form()).getByRole("textbox", { name: "Combien de Semos" }), { target: { value: amount } });
  if (memo !== undefined) fireEvent.change(within(form()).getByRole("textbox", { name: "Pour quoi" }), { target: { value: memo } });
  if (confirm) fireEvent.click(within(form()).getByRole("checkbox", { name: /Je confirme l'envoi/ }));
};
const submit = () => fireEvent.click(within(form()).getByRole("button", { name: "Envoyer" }));

describe("Envoyer des Semos", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("reads like v1: what can leave, the directory's members, the amount, the memo and the confirmation", async () => {
    stub();
    renderPage();
    await screen.findByTestId("semos-transfer-form");
    expect(screen.getByTestId("semos-transfer-spendable")).toHaveTextContent("Ton solde : 1 234,5 Semos. Avec le découvert, tu peux envoyer jusqu'à 1 239,5 Semos.");
    expect(within(form()).getByRole("group", { name: "À qui" })).toBeInTheDocument();
    expect(within(form()).getAllByRole("radio").map((r) => r.closest("label")?.textContent)).toEqual(["IEInès Exemple", "NFNoé FictifNamur"]);
    expect(within(form()).getByRole("textbox", { name: "Pour quoi" })).toHaveAttribute("maxLength", "140");
    expect(screen.getByRole("link", { name: "‹ Mes Semos" })).toHaveAttribute("href", "/semos");
  });

  it("sends the amount as the server reads it, then goes back to Mes Semos with the v1 message", async () => {
    const posts = stub();
    const router = renderPage();
    await screen.findByTestId("semos-transfer-form");
    fill({ who: "Noé Fictif", amount: " 2,5 ", memo: "  Greffe de pommiers " });
    expect(screen.getByTestId("semos-transfer-recap")).toHaveTextContent("Tu envoies 2,5 Semos à Noé Fictif.");
    submit();
    await waitFor(() => expect(router.state.location.pathname).toBe("/semos"));
    expect(posts).toEqual([{ recipient_id: 22, amount: "2.50", memo: "Greffe de pommiers", confirm: true }]);
    await waitFor(() => expect(screen.getByTestId("message-navigation")).toHaveTextContent("C'est envoyé : 2,5 Semos à Noé Fictif."));
    // Arriving on Mes Semos, the focus is on its title, never left on <body>.
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Mes Semos" })).toHaveFocus());
  });

  it("arriving on the page, the focus is on its title", async () => {
    stub();
    renderPage();
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Envoyer des Semos" })).toHaveFocus());
  });

  it("one key per filled form: a retry after a lost answer sends the same key, so it cannot pay twice", async () => {
    const posts = stub({ send: [{ status: 502, body: {} }, SENT] });
    const router = renderPage();
    await screen.findByTestId("semos-transfer-form");
    fill({ who: "Noé Fictif", amount: "2", memo: "Greffe" });
    submit();
    await within(form()).findByRole("alert");
    submit();
    await waitFor(() => expect(router.state.location.pathname).toBe("/semos"));
    expect(posts).toHaveLength(2);
    expect(sentKeys[0]).toMatch(/^[0-9a-f-]{36}$/);
    expect(sentKeys[1]).toBe(sentKeys[0]);
  });

  it("a field error already read is not read again after the server answers; sending has its own status", async () => {
    stub({ send: { status: 500, body: {} } });
    renderPage();
    await screen.findByTestId("semos-transfer-form");
    fill({ who: "Noé Fictif", amount: "2", confirm: false });
    submit();
    await waitFor(() => expect(screen.getByTestId("semos-transfer-announce")).toHaveTextContent("Dis pour quoi tu envoies ces Semos."));
    fill({ memo: "Greffe" });
    submit();
    await within(form()).findByRole("alert");
    expect(screen.getByTestId("semos-transfer-announce")).toHaveTextContent("");
    expect(screen.getByTestId("semos-transfer-pending")).toHaveTextContent("");
  });

  it("a server failure moves the focus to the alert, not left on the button", async () => {
    stub({ send: { status: 500, body: {} } });
    renderPage();
    await screen.findByTestId("semos-transfer-form");
    fill({ who: "Noé Fictif", amount: "2", memo: "Greffe" });
    submit();
    const alert = await within(form()).findByRole("alert");
    await waitFor(() => expect(alert).toHaveFocus());
    submit();
    // The same failure again: a new alert (new key), and the focus follows it.
    await waitFor(() => expect(within(form()).getByRole("alert")).not.toBe(alert));
    await waitFor(() => expect(within(form()).getByRole("alert")).toHaveFocus());
  });

  it("the first radio is described by the hint and by the error", async () => {
    stub();
    renderPage();
    await screen.findByTestId("semos-transfer-form");
    const first = within(form()).getAllByRole("radio")[0];
    expect(first).toHaveAttribute("aria-describedby", "semos-transfer-recipient-hint");
    submit();
    await waitFor(() => expect(first).toHaveAttribute("aria-describedby", "semos-transfer-recipient-hint semos-transfer-error-recipient"));
    expect(first).toHaveAccessibleDescription(/Choisis un membre dont le portefeuille est ouvert\./);
  });

  it("the amount travels as the server reads it, whatever was typed", () => {
    expect(amountParam(123450)).toBe("1234.50");
    expect(amountParam(5)).toBe("0.05");
    expect(amountParam(200)).toBe("2.00");
  });

  it("refuses before sending, in the form's order, and the focus goes to the field", async () => {
    const posts = stub();
    renderPage();
    await screen.findByTestId("semos-transfer-form");

    submit();
    expect(within(form()).getByText("Choisis un membre dont le portefeuille est ouvert.")).toBeInTheDocument();
    await waitFor(() => expect(within(form()).getAllByRole("radio")[0]).toHaveFocus());

    fill({ who: "Noé Fictif", confirm: false });
    for (const bad of ["", "0", "-2", "1,234", "abc"]) {
      fill({ amount: bad, confirm: false });
      submit();
      expect(within(form()).getByRole("textbox", { name: "Combien de Semos" })).toHaveAttribute("aria-invalid", "true");
      expect(within(form()).getByText("Indique un montant positif, au centième près (par exemple 2 ou 1,5).")).toBeInTheDocument();
    }
    fill({ amount: "1240", confirm: false });
    submit();
    expect(within(form()).getByText("Tu peux envoyer jusqu'à 1 239,5 Semos.")).toBeInTheDocument();

    fill({ amount: "1.239,5", confirm: false });
    submit();
    expect(within(form()).getByText("Dis pour quoi tu envoies ces Semos.")).toBeInTheDocument();
    await waitFor(() => expect(within(form()).getByRole("textbox", { name: "Pour quoi" })).toHaveFocus());

    fill({ memo: "Greffe", confirm: false });
    submit();
    expect(within(form()).getByText("Coche la case de confirmation avant d'envoyer.")).toBeInTheDocument();
    await waitFor(() => expect(within(form()).getByRole("checkbox")).toHaveFocus());
    expect(posts).toEqual([]);
  });

  it("the same refusal twice is announced twice", async () => {
    stub();
    renderPage();
    await screen.findByTestId("semos-transfer-form");
    const status = screen.getByTestId("semos-transfer-announce");
    const heard: string[] = [];
    new MutationObserver(() => {
      const t = status.textContent ?? "";
      if (heard[heard.length - 1] !== t) heard.push(t);
    }).observe(status, { childList: true, characterData: true, subtree: true });
    submit();
    await waitFor(() => expect(heard).toContain("Choisis un membre dont le portefeuille est ouvert."));
    submit();
    await waitFor(() => expect(heard).toEqual(["Choisis un membre dont le portefeuille est ouvert.", "", "Choisis un membre dont le portefeuille est ouvert."]));
  });

  it("the server's refusal is said in an alert that takes the focus; nothing navigates", async () => {
    const posts = stub({ send: { status: 422, body: { error: { code: "transfer_refused", message: "Ce membre n'utilise pas les Semos du même hub que toi" } } } });
    const router = renderPage();
    await screen.findByTestId("semos-transfer-form");
    fill({ who: "Inès Exemple", amount: "1", memo: "Boutures" });
    submit();
    const alert = await within(form()).findByRole("alert");
    expect(alert).toHaveTextContent("Ce membre n'utilise pas les Semos du même hub que toi");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(posts).toHaveLength(1);
    expect(router.state.location.pathname).toBe("/semos/send");
  });

  it("a lost answer says to check the history before trying again", async () => {
    stub({ send: { status: 502, body: {} } });
    renderPage();
    await screen.findByTestId("semos-transfer-form");
    fill({ who: "Inès Exemple", amount: "1", memo: "Boutures" });
    submit();
    expect(await within(form()).findByRole("alert")).toHaveTextContent("Regarde ton historique dans Mes Semos avant de réessayer.");
  });

  it("a member chosen from the directory is preselected", async () => {
    stub();
    renderPage("/semos/send?to=22");
    await screen.findByTestId("semos-transfer-form");
    expect(within(form()).getByRole("radio", { name: /Noé Fictif/ })).toBeChecked();
  });

  it("a frozen wallet, nobody to send to, no wallet, not a member: no form", async () => {
    stub({ form: { status: 200, body: { my_semos_transfer: { ...FORM, status: "frozen" } } } });
    renderPage();
    expect(await screen.findByText("Ton portefeuille est gelé : il ne peut pas envoyer de Semos.")).toBeInTheDocument();
    expect(screen.queryByTestId("semos-transfer-form")).not.toBeInTheDocument();
    cleanup();

    stub({ form: { status: 200, body: { my_semos_transfer: { ...FORM, recipients: [] } } } });
    renderPage();
    expect(await screen.findByTestId("semos-transfer-empty")).toHaveTextContent("Personne d'autre n'a encore ouvert son portefeuille");
    cleanup();

    stub({ form: { status: 404, body: { error: { code: "no_wallet" } } } });
    renderPage();
    expect(await screen.findByTestId("semos-transfer-no-wallet")).toHaveTextContent("active d'abord ton portefeuille");
    cleanup();

    stub({ form: { status: 403, body: { error: { code: "asbl_members_only" } } } });
    renderPage();
    expect(await screen.findByText("Cet espace est réservé aux membres de l'association.")).toBeInTheDocument();
  });
});
