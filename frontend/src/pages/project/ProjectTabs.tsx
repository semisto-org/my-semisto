import type { ReactNode } from "react";
import { Link } from "react-router";
import { useProjectHome } from "../../api/projectHome";

// The tabs of a project (design audit 2026-12-15, lot 3): one component for
// every project screen, so the same tools show in the same order wherever you
// are. Before, each screen built its own row and the set changed from one tab
// to the next (Reporting only on Reporting, Documents missing on Messages…).
// The list comes from the project home (same query, already cached when you
// arrive from it).

export type ProjectTab =
  | "accueil"
  | "messages"
  | "taches"
  | "documents"
  | "reporting";

const tabClass =
  "-mb-px inline-flex min-h-11 items-center border-b-[3px] px-0 text-corps font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const activeClass = `${tabClass} border-prune text-encre`;
const otherClass = `${tabClass} border-transparent text-texte-discret hover:text-encre`;

export function ProjectTabs({
  projetId: projectId,
  courant: current,
  messages,
  known,
  label = "Outils du projet",
}: {
  projetId: number;
  courant: ProjectTab;
  // The Messages screen shows one tab per message board in place of « Messages ».
  messages?: ReactNode;
  // What the current screen already knows (its own payload): shown at once,
  // before the project home answers. A string also names the tab (renamed tool).
  known?: Partial<Record<ProjectTab, boolean | string>>;
  label?: string;
}) {
  const home = useProjectHome(projectId);
  const tools = home.data?.outils ?? [];
  // Reporting is not a tool: every design project has one.
  const a = (kind: string) =>
    kind === "reporting"
      ? home.data?.projet.design === true
      : tools.some((o) => o.kind === kind && o.racine !== null);
  // The current tab always shows (no empty row while loading).
  // Once the project home answers it decides alone (the project's shown tabs,
  // the same on every screen); until then the screen's own payload stands in.
  const shown = (key: ProjectTab, kind: string) =>
    key === current || (home.data ? a(kind) : Boolean(known?.[key]));
  const base = `/projects/${projectId}`;
  const link = (key: ProjectTab, to: string, defaultValue: string) => {
    const name = known?.[key];
    const label = typeof name === "string" && name.trim() !== "" ? name : defaultValue;
    return (
      <Link
        to={to}
        aria-current={key === current ? "page" : undefined}
        className={key === current ? activeClass : otherClass}
      >
        {label}
      </Link>
    );
  };
  return (
    <nav
      aria-label={label}
      className="mt-2 flex flex-wrap items-end gap-x-7 border-b border-encre/12"
    >
      {link("accueil", base, "Accueil du projet")}
      {messages ??
        (shown("messages", "message_board") &&
          link("messages", `${base}/messages`, "Messages"))}
      {shown("taches", "todoset") &&
        link("taches", `${base}/tasks`, "Tâches")}
      {shown("documents", "vault") &&
        link("documents", `${base}/documents`, "Documents")}
      {shown("reporting", "reporting") &&
        link("reporting", `${base}/reporting`, "Reporting")}
    </nav>
  );
}
