import { vi } from "vitest";
import type { Account, AccountChoices, ApiTokens, TimesheetRatio } from "../api/account";
import { answerEmptyTableOfContents } from "./emptyTableOfContents";

// Un compte fictif, ses choix, et un `fetch` qui répond à chaque geste par le
// compte modifié (comme l'API) en notant chaque appel.

export const account = (): Account => ({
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
    weekly_tasks_email_enabled: false,
    quiet_hours_enabled: false,
    quiet_hours_start: null,
    quiet_hours_end: null,
    quiet_hours_days: [1, 2, 3, 4, 5],
    muted_kinds: ["checkin"],
    mutable_kinds: ["mention", "comment", "checkin"],
  },
});

export const choice: AccountChoices = {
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

export type Call = { url: string; method: string; body?: unknown };

// #747 : une année de Léa, 75 % facturé, dont 5 h tarifées.
export const leaRatio: TimesheetRatio = {
  from: "2026-01-01",
  to: "2026-12-03",
  share: 75,
  total_hours: 8,
  within_package_hours: 5,
  beyond_package_hours: 1,
  volunteer_hours: 2,
  billable_hours: 6,
  value_cents: 25000,
  valued_hours: 5,
};

export function stub(refusal: Record<string, [unknown, number]> = {}, { ratio = leaRatio as TimesheetRatio | null } = {}) {
  const calls: Call[] = [];
  let a = account();
  let tokens: ApiTokens = {
    tokens: [{ id: 21, name: "Agenda partagé", scopes: ["projecto"], revoked: false, last_used: "jamais utilisé" }],
    grantable_scopes: ["projecto", "academio"],
    out_of_reach: ["administratio"],
  };
  const emails = () => ({ email: a.email, secondary_emails: a.secondary_emails });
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
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const r = refusal[`${method} ${url}`];
      if (r) return ok(r[0], r[1]);
      if (url === "/api/v1/account" && method === "GET") return ok({ account: a, choices: choice, timesheet_ratio: ratio });
      if (url === "/api/v1/account/push" && method === "GET") return ok({ push: { configured: false, vapid_public_key: null, devices: 0, web_push_enabled: true } });
      if (url === "/api/v1/notifications/silence") return ok({ silenced: method === "POST" });
      if (url === "/api/v1/account" && method === "PATCH") a = { ...a, ...body, birthday: body.birthday_day ? { day: body.birthday_day, month: body.birthday_month } : null };
      if (url === "/api/v1/account/avatar") a = { ...a, avatar: false, avatar_url: null };
      if (url === "/api/v1/account/away" && method === "PATCH") a = { ...a, away: { from: body.away_from, until: body.away_until, message: body.away_message, text: "Absence prévue du 1 février 2027 au 5 février 2027." } };
      if (url === "/api/v1/account/away" && method === "DELETE") a = { ...a, away: { from: null, until: null, message: null, text: null } };
      if (url === "/api/v1/account/email") return (a = { ...a, email: body.email_address }), ok(emails());
      if (url === "/api/v1/account/emails" && method === "POST") {
        a = { ...a, secondary_emails: [...a.secondary_emails, { id: 9, email: body.email, confirmed: false }] };
        return ok(emails(), 201);
      }
      const address = url.match(/^\/api\/v1\/account\/emails\/(\d+)(\/\w+)?$/);
      if (address) {
        const n = Number(address[1]);
        if (method === "DELETE") a = { ...a, secondary_emails: a.secondary_emails.filter((e) => e.id !== n) };
        if (address[2] === "/primary") {
          const e = a.secondary_emails.find((x) => x.id === n);
          if (e) a = { ...a, email: e.email, secondary_emails: [...a.secondary_emails.filter((x) => x.id !== n), { id: 99, email: a.email, confirmed: true }] };
        }
        return ok(emails());
      }
      if (url === "/api/v1/account/password") return ok({ account: { id: 1 } });
      if (url === "/api/v1/account/api_tokens" && method === "GET") return ok(tokens);
      if (url === "/api/v1/account/api_tokens" && method === "POST") {
        const created = { id: 30, name: body.name, scopes: body.scopes, revoked: false, last_used: "jamais utilisé" };
        tokens = { ...tokens, tokens: [created, ...tokens.tokens] };
        return ok({ ...tokens, created, raw_token: "jeton1" }, 201);
      }
      const token = url.match(/^\/api\/v1\/account\/api_tokens\/(\d+)$/);
      if (token) {
        tokens = { ...tokens, tokens: tokens.tokens.map((x) => (x.id === Number(token[1]) ? { ...x, revoked: true } : x)) };
        return ok(tokens);
      }
      return ok({ account: a });
    }),
  );
  return { calls };
}

export const writings = (calls: Call[]) => calls.filter((c) => c.method !== "GET");
