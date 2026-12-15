import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { SubscriptionBlock, type SubscriptionData } from "./SubscriptionBlock";

type Call = { method: string; path: string; body: unknown };

function serve(refuse: Record<string, [number, string]> = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const path = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      calls.push({ method, path, body: init.body ? JSON.parse(String(init.body)) : undefined });
      const refus = refuse[`${method} ${path}`];
      if (refus) return Promise.resolve(new Response(JSON.stringify({ error: { code: refus[1] } }), { status: refus[0] }));
      return Promise.resolve(new Response(null, { status: 204 }));
    }),
  );
  return calls;
}

const BASE: SubscriptionData = {
  sentence: "2 personnes seront prévenues quand quelqu'un commentera.",
  subscribers: [
    { id: 1, name: "Léa Martin" },
    { id: 2, name: "Tom Exemple" },
  ],
  subscribed: true,
  can_subscribe: true,
  can_opt_out: true,
  can_manage_people: true,
  candidates: [
    { id: 1, name: "Léa Martin", subscribed: true },
    { id: 2, name: "Tom Exemple", subscribed: true },
    { id: 3, name: "Élodie Exemple", subscribed: false },
  ],
};

function show(s: SubscriptionData) {
  const announce = vi.fn();
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { mutations: { retry: false } } })}>
      <SubscriptionBlock recordingId={40} s={s} queryKey={["page"]} announce={announce} />
    </QueryClientProvider>,
  );
  return announce;
}

function press(el: HTMLElement) {
  el.focus();
  fireEvent.click(el);
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("SubscriptionBlock: who is notified of a thread", () => {
  it("says who, and stops or starts one's own notifications", async () => {
    const calls = serve();
    const announce = show(BASE);
    const bloc = screen.getByRole("region", { name: "Abonnés" });
    expect(bloc).toHaveTextContent("2 personnes seront prévenues quand quelqu'un commentera.");
    expect(within(bloc).getByRole("list")).toHaveTextContent("Léa Martin");
    press(screen.getByRole("button", { name: "Ne pas me notifier" }));
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Tu ne recevras plus les nouvelles de ce fil."));
    expect(calls.at(-1)).toEqual({ method: "DELETE", path: "/recordings/40/subscription", body: undefined });
    cleanup();

    const calls2 = serve();
    show({ ...BASE, subscribed: false });
    press(screen.getByRole("button", { name: "Me notifier" }));
    await waitFor(() => expect(calls2.at(-1)).toEqual({ method: "POST", path: "/recordings/40/subscription", body: undefined }));
  });

  it("adds or removes someone from a searchable list, each row being the gesture; Escape closes", async () => {
    const calls = serve();
    const announce = show(BASE);
    const ouvrir = screen.getByRole("button", { name: "Ajouter/retirer des personnes…" });
    press(ouvrir);
    const champ = screen.getByRole("searchbox", { name: "Chercher une personne" });
    await waitFor(() => expect(document.activeElement).toBe(champ));
    fireEvent.change(champ, { target: { value: "elodie" } });
    const liste = screen.getByRole("list", { name: "Qui est prévenu" });
    expect(within(liste).getAllByRole("button")).toHaveLength(1);
    const elodie = within(liste).getByRole("button", { name: "Élodie Exemple" });
    expect(elodie).toHaveAttribute("aria-pressed", "false");
    press(elodie);
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Élodie Exemple recevra les nouvelles de ce fil."));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/subscription", body: { user_id: 3 } });

    fireEvent.change(champ, { target: { value: "tom" } });
    press(screen.getByRole("button", { name: "Tom Exemple", pressed: true }));
    await waitFor(() => expect(calls.at(-1)).toEqual({ method: "DELETE", path: "/recordings/40/subscription", body: { user_id: 2 } }));

    fireEvent.keyDown(champ, { key: "Escape" });
    expect(ouvrir).toHaveAttribute("aria-expanded", "false");
    expect(document.activeElement).toBe(ouvrir);
  });

  it("a refusal is said and takes the focus", async () => {
    serve({ "POST /recordings/40/subscription": [403, "not_subscribable"] });
    show(BASE);
    press(screen.getByRole("button", { name: "Ajouter/retirer des personnes…" }));
    press(screen.getByRole("button", { name: "Élodie Exemple" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Cette personne ne voit pas ce contenu : elle ne peut pas être abonnée.");
    await waitFor(() => expect(document.activeElement).toBe(alerte));
  });

  it("a reader of the project reads the sentence without a gesture", () => {
    serve();
    show({ ...BASE, can_subscribe: false, candidates: [] });
    expect(screen.getByText("2 personnes seront prévenues quand quelqu'un commentera.")).toBeInTheDocument();
    expect(screen.queryByRole("button")).not.toBeInTheDocument();
  });

  it("a meeting keeps the sentence and avatars, without opt-out or people manager", () => {
    serve();
    show({
      ...BASE,
      can_opt_out: false,
      can_manage_people: false,
      candidates: [
        { id: 1, name: "Léa Martin", subscribed: true, locked: true },
        { id: 2, name: "Tom Exemple", subscribed: true, locked: true },
      ],
    });
    const bloc = screen.getByRole("region", { name: "Abonnés" });
    expect(bloc).toHaveTextContent("2 personnes seront prévenues quand quelqu'un commentera.");
    expect(within(bloc).getByRole("list")).toHaveTextContent("Léa Martin");
    expect(screen.queryByRole("button", { name: "Ne pas me notifier" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Me notifier" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Ajouter/retirer des personnes…" })).not.toBeInTheDocument();
  });
});
