// Contextual help: one article per screen (or family of screens), shown in the
// help panel, with an optional guided tour (« Montre-moi »).
//
// A tour step points at the screen with CSS selectors, tried in order: the first
// one that matches a visible element wins. A step with no visible target is
// skipped, so one tour serves every state of a screen (a meeting before, during
// and after, an empty library, a phone or a wide screen). Prefer `data-help`
// anchors placed on purpose; a `data-testid` is fine when it already exists.

export type TourStep = {
  /** Selectors tried in order; the first visible match is highlighted. */
  target: string | string[];
  title: string;
  text: string;
};

export type HelpSection = {
  title: string;
  points: string[];
};

export type HelpArticle = {
  id: string;
  /** What the screen is, as a person names it. */
  title: string;
  /** Paths this article explains (React Router path, without the /app basename). */
  matches: RegExp[];
  intro: string;
  sections: HelpSection[];
  tour?: TourStep[];
};

// Selectors shared by many screens. Each list is tried in order.
export const PAGE_TITLE = ['main [data-help="page-title"]', "main h1"];
export const PAGE_ACTIONS = ['main [data-help="page-actions"]', "main [data-page-actions]", "main header > button", "main header > a"];
export const SECTION_TABS = ['main [data-help="section-tabs"]'];
export const BREADCRUMB = ['main nav[aria-label="Fil d\'Ariane"]'];

/** A tour step, shorter to write. */
export function step(target: string | string[], title: string, text: string): TourStep {
  return { target, title, text };
}
export const PROJECT_TABS = ['main nav[aria-label="Outils du projet"]', 'main nav[aria-label="Onglets du projet"]'];
export const COMMENTS = ['main section[aria-labelledby="t-commentaires"]', 'main section[aria-labelledby="t-comments"]'];
export const ITEM_GESTURES = ["#gestes-de-l-element"];
export const MAIN_FORM = ["main form"];
export const SUBMIT = ['main form button[type="submit"]'];

/** A titled group of points, shorter to write. */
export function section(title: string, ...points: string[]): HelpSection {
  return { title, points };
}
