import { matchRoutes } from "react-router";
import { describe, expect, it } from "vitest";
import { routes } from "./App";
import { currentAddressFor, currentPathFor, currentSearchFor, LEGACY_PATHS } from "./legacyPaths";

const sample = (pattern: string) => pattern.replace(/:\w+/g, "1");
const screens = routes.flatMap((route) => ("children" in route && route.children ? route.children : [route]));
const paths = screens.flatMap((screen) => ("path" in screen && screen.path && screen.path !== "*" ? [screen.path] : []));

// Michael, 2026-12-30: code and addresses are always in English, only what is
// shown on screen is in French. Every segment of a screen address is one of these
// words. Adding a screen may add a word here: an English one.
const ENGLISH_SEGMENTS = new Set(
  `academy account activities activity administration adminland agenda answers api-tokens api_tokens archived-items archives
   assemblies attendance bookmarks boosts budget card card-tables cards cash categories channels chapters charter chatbots chats
   classes client coda columns compare contacts convention costs costs-and-budget create dashboard day-of deadlines decide decisions design-system
   directory document documents drafts duplicates edit emails engagement events everything expenses experience exports fee-scale
   feed feedback file files finance-categories finances fiscal-years folder folders follow-ups forwards gift-vouchers
   google-calendar governance groups guide herbarium hero-month hill-chart hill-charts history hub hubs ideas impersonations inboxes interest
   invoice-templates invoices journal journey language ledger library link links list-templates listing lists mail mailboxes manage
   maps marketplace meeting-types meetings member members membership merge message-categories messages messaging method mileage
   missions my network new news notebook-requests notebook-team notebooks notes notifications nova nova-usage nursery occupancy
   orders overdue overview pages participants password people people-merges peppol planned-expenses playbook poles polls positioning
   preferences pricing products profile program projection projects promo-codes promote propose reassign reconciliation records
   registration-form registrations reporting reports requests retrospectives revenues review sales saved school-holidays search
   semisto semos semos-outlets send sessions settings share-rules shared snapshots sorting structures styleguide subsidies suppliers tasks
   taxes templates terranova thread threads throughput timeline timesheets to-complete todolists todos tools trainer trainers transactions trash
   treasury types unassigned upcoming vat venues voices volunteers welcome welcome-screen workflow workshop`.split(/\s+/),
);

describe("the addresses of the screens", () => {
  it("are written in English only", () => {
    const unknown = paths.flatMap((path) =>
      path.split("/").filter((s) => s && !s.startsWith(":") && s !== "*" && !ENGLISH_SEGMENTS.has(s)).map((s) => `${s} (${path})`),
    );
    expect(unknown).toEqual([]);
  });

  it("send every French address of before to a living screen", () => {
    const lost = LEGACY_PATHS.map(([, current]) => current).filter((current) => {
      const matches = matchRoutes(routes, sample(current));
      return !matches || matches.at(-1)?.route.path === "*";
    });
    expect(lost).toEqual([]);
  });

  it("no longer declare an old address", () => {
    const old = new Set(LEGACY_PATHS.map(([path]) => path));
    expect(paths.filter((path) => old.has(`/${path}`))).toEqual([]);
  });

  it("never send a current address elsewhere", () => {
    expect(paths.map((path) => `/${sample(path).replace(/\?/g, "")}`).filter((path) => currentPathFor(path))).toEqual([]);
  });

  it("keep the most precise match", () => {
    expect(currentPathFor("/contacts/doublons")).toBe("/contacts/duplicates");
    expect(currentPathFor("/projets/4/taches")).toBe("/projects/4/tasks");
    expect(currentPathFor("/messagerie/canal/40/fil/12")).toBe("/messaging/channel/40/thread/12");
    expect(currentPathFor("/projects/4")).toBeNull();
    expect(currentAddressFor("/projets/4?hub=2#fin")).toBe("/projects/4?hub=2#fin");
  });

  it("moves the former query parameters, and leaves a current query as it is", () => {
    expect(currentSearchFor("?piece=nouvelle&exercice=2026&q=a%20b")).toBe("?record=new&fiscal_year=2026&q=a+b");
    expect(currentSearchFor("?record=12&mode=modifier")).toBe("?record=12&mode=edit");
    expect(currentSearchFor("?piece=3&record=4")).toBe("?record=4");
    expect(currentSearchFor("?record=12&q=a%20b")).toBe("?record=12&q=a%20b");
    expect(currentSearchFor("?vue=semaine&q=semaine")).toBe("?view=week&q=semaine");
    expect(currentSearchFor("?roles[]=client&roles[]=les_deux")).toBe("?roles%5B%5D=client&roles%5B%5D=both");
    expect(currentSearchFor("")).toBe("");
    expect(currentAddressFor("/projets/4/messages?tableau=9#fin")).toBe("/projects/4/messages?board=9#fin");
  });
});
