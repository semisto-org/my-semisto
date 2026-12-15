import type { ReactNode } from "react";
import { Link } from "react-router";
import { useAccueilDuProjet } from "../../api/projectHome";

// The tabs of a project (design audit 2026-12-15, lot 3): one component for
// every project screen, so the same tools show in the same order wherever you
// are. Before, each screen built its own row and the set changed from one tab
// to the next (Reporting only on Reporting, Documents missing on Messages…).
// The list comes from the project home (same query, already cached when you
// arrive from it).

export type OngletProjet =
  | "accueil"
  | "messages"
  | "taches"
  | "documents"
  | "reporting";

const onglet =
  "-mb-px inline-flex min-h-11 items-center border-b-[3px] px-0 text-corps font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const actif = `${onglet} border-prune text-encre`;
const autre = `${onglet} border-transparent text-texte-discret hover:text-encre`;

export function OngletsDuProjet({
  projetId,
  courant,
  messages,
  connus,
  label = "Outils du projet",
}: {
  projetId: number;
  courant: OngletProjet;
  // The Messages screen shows one tab per message board in place of « Messages ».
  messages?: ReactNode;
  // What the current screen already knows (its own payload): shown at once,
  // before the project home answers. A string also names the tab (renamed tool).
  connus?: Partial<Record<OngletProjet, boolean | string>>;
  label?: string;
}) {
  const accueil = useAccueilDuProjet(projetId);
  const outils = accueil.data?.outils ?? [];
  // Reporting is not a tool: every design project has one.
  const a = (kind: string) =>
    kind === "reporting"
      ? accueil.data?.projet.design === true
      : outils.some((o) => o.kind === kind && o.racine !== null);
  // The current tab always shows (no empty row while loading).
  // Once the project home answers it decides alone (the project's shown tabs,
  // the same on every screen); until then the screen's own payload stands in.
  const montre = (cle: OngletProjet, kind: string) =>
    cle === courant || (accueil.data ? a(kind) : Boolean(connus?.[cle]));
  const base = `/projets/${projetId}`;
  const lien = (cle: OngletProjet, to: string, defaut: string) => {
    const nom = connus?.[cle];
    const libelle = typeof nom === "string" && nom.trim() !== "" ? nom : defaut;
    return (
      <Link
        to={to}
        aria-current={cle === courant ? "page" : undefined}
        className={cle === courant ? actif : autre}
      >
        {libelle}
      </Link>
    );
  };
  return (
    <nav
      aria-label={label}
      className="mt-2 flex flex-wrap items-end gap-x-7 border-b border-encre/12"
    >
      {lien("accueil", base, "Accueil du projet")}
      {messages ??
        (montre("messages", "message_board") &&
          lien("messages", `${base}/messages`, "Messages"))}
      {montre("taches", "todoset") &&
        lien("taches", `${base}/taches`, "Tâches")}
      {montre("documents", "vault") &&
        lien("documents", `${base}/documents`, "Documents")}
      {montre("reporting", "reporting") &&
        lien("reporting", `${base}/reporting`, "Reporting")}
    </nav>
  );
}
