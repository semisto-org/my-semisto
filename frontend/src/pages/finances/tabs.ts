// « Chiffres »: the six tabs of the section and the pages each one holds, in
// order. `open` marks the pages every person of the hub can read, because their
// API asks for no finance right: they keep them without the `financio` grant.
export type FiguresPage = { path: string; label: string; open?: true };
export type FiguresTab = { key: string; label: string; pages: FiguresPage[]; also?: string[] };

export const FIGURES_TABS: FiguresTab[] = [
  { key: "overview", label: "En bref", pages: [{ path: "/finances", label: "En bref" }] },
  {
    key: "treasury",
    label: "Trésorerie",
    pages: [
      { path: "/finances/treasury", label: "Comptes et prévisions" },
      { path: "/finances/decide", label: "Décider ensemble" },
    ],
    also: ["/finances/planned-expenses/new"],
  },
  {
    key: "ledger",
    label: "Recettes et dépenses",
    pages: [
      { path: "/finances/ledger", label: "Par catégorie" },
      { path: "/finances/records", label: "Les pièces" },
      { path: "/finances/mileage", label: "Kilomètres" },
    ],
  },
  {
    key: "poles",
    label: "Pôles et activités",
    pages: [
      { path: "/finances/poles", label: "Par pôle" },
      { path: "/finances/projects", label: "Par design ou activité", open: true },
      { path: "/finances/costs-and-budget", label: "Coûts et budget" },
    ],
  },
  { key: "semos", label: "Semos", pages: [{ path: "/finances/semos", label: "Semos" }] },
  {
    key: "time",
    label: "Temps et activité",
    pages: [
      { path: "/finances/timesheets", label: "Feuilles de temps", open: true },
      { path: "/finances/activity", label: "Activité d'une personne", open: true },
    ],
  },
];

export function figuresTabsFor(finance: boolean): FiguresTab[] {
  if (finance) return FIGURES_TABS;
  return FIGURES_TABS.map((tab) => ({ ...tab, pages: tab.pages.filter((page) => page.open) })).filter((tab) => tab.pages.length > 0);
}
