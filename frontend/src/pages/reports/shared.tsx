import { useEffect, useRef, type ReactNode } from "react";
import { Link } from "react-router";
import type { AssignedWork } from "../../api/personTasks";
import { useAnnouncer } from "../../lib/announce";
import { AvatarStack } from "../../ui/Avatar";
import { PageHeader } from "../../ui/PageHeader";
import { FiguresHeader } from "../finances/FiguresHeader";
import { useFinanceLens } from "../finances/FinancesLayout";
import { TasksTabs } from "../project/TasksTabs";
import { useFocusToArrival } from "../project/arrivalAnnouncement";

// The frame of the former hub reports, now pages of « Chiffres » (hours, projects,
// activity) and of « Tâches » (open work): the header of their section, whose title
// takes the focus on arrival, then the content.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const card = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
export const input = `min-h-11 min-w-0 rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
export const button = `inline-flex min-h-11 items-center justify-center rounded-full bg-encre px-4 text-[15px] font-bold text-white hover:bg-encre-douce ${focus}`;

// Un échec : pas seulement le premier chargement. Après un changement de filtre
// (keepPreviousData), un échec ne doit jamais laisser les anciens chiffres sans
// un mot ; `isError` le couvre aussi quand des données précèdent l'échec.
// Pendant la relance (« Réessayer »), TanStack repasse la requête en « pending »
// et keepPreviousData réaffiche les anciennes données : `isError` retombe à
// false. On garde alors l'échec monté tant que la relance court, sinon le bouton
// disparaît sous le doigt et le focus tombe sur BODY.
export const inFailure = (query: { isError: boolean; errorUpdateCount: number; data: unknown; isPlaceholderData: boolean; isFetching: boolean }) =>
  query.isError || (query.errorUpdateCount > 0 && (query.data === undefined || query.isPlaceholderData) && query.isFetching);

export function ReportFrame({ section, title: title, intro, ready: ready, itemKey: key, busy = false, children }: { section: "figures" | "tasks"; title: string; intro: string; ready: boolean; itemKey: string; busy?: boolean; children: ReactNode }) {
  const h1 = useRef<HTMLHeadingElement>(null);
  const finance = useFinanceLens() === true;
  useFocusToArrival(ready ? key : null, h1);
  // Pendant qu'un nouveau filtre charge, les anciens chiffres restent affichés :
  // on le dit (aria-busy) et on l'annonce, puis on annonce l'arrivée.
  const [announcement, announce] = useAnnouncer();
  const was = useRef(false);
  useEffect(() => {
    if (busy) announce("Mise à jour du rapport…");
    else if (was.current) announce("Rapport mis à jour.");
    was.current = busy;
  }, [busy, announce]);
  return (
    <div className="flex min-w-0 max-w-page flex-col gap-5 pb-10" aria-busy={busy || undefined}>
      <p role="status" className="sr-only" data-testid="rapport-annonce">
        {announcement}
      </p>
      {section === "figures" ? (
        <FiguresHeader page={title} lead={intro} finance={finance} h1={h1} />
      ) : (
        <>
          <PageHeader title={<>Tâches<span className="sr-only"> : {title}</span></>} titleRef={h1} lead={intro} />
          <TasksTabs />
        </>
      )}
      {children}
    </div>
  );
}

const todayDate = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};
export const longDate = (iso: string) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { day: "numeric", month: "long", year: "numeric" });

// The open work, tasks and cards alike, one line each: what, where, for when and
// on whom (faces first, as everywhere).
export function WorkList({ items, empty: empty, name: name }: { items: AssignedWork[]; empty: string; name: string }) {
  if (items.length === 0) {
    return (
      <p className={`m-0 ${card} p-5 text-encre-douce`} data-testid="rapport-vide">
        {empty}
      </p>
    );
  }
  const today = todayDate();
  return (
    <ul className={`m-0 min-w-0 list-none px-4 py-1.5 md:px-6 ${card}`} aria-label={name}>
      {items.map((t) => {
        const title = t.title?.trim() || "Sans titre";
        const overdue = t.due_on !== null && t.due_on < today;
        const headingClass = `py-1 text-base font-bold leading-snug text-encre no-underline hover:underline [overflow-wrap:anywhere] ${focus}`;
        return (
          <li key={t.id} className="flex min-w-0 items-center gap-x-4 border-t border-encre/8 py-2.5 first:border-t-0" data-testid="rapport-item">
            <div className="min-w-0 flex-1 md:flex md:items-center md:gap-x-6">
              <div className="min-w-0 flex-1">
                {t.kind === "todo" ? (
                  <Link to={`/projects/${t.project.id}/todos/${t.id}`} className={headingClass}>
                    {title}
                  </Link>
                ) : (
                  <a href={`/open/recording/${t.id}`} className={headingClass}>
                    {title}
                  </a>
                )}
                <p className="m-0 text-secondaire text-texte-discret [overflow-wrap:anywhere]">
                  {t.kind === "card" && "Carte dans "}
                  <Link to={`/projects/${t.project.id}`} className={`text-texte-discret no-underline hover:underline ${focus}`}>
                    {t.project.name}
                  </Link>
                </p>
              </div>
              {t.due_on ? (
                <span className={`text-secondaire md:flex-none ${overdue ? "font-bold text-alerte" : "text-encre-douce"}`} data-testid="rapport-echeance">
                  {overdue ? `En retard, pour le ${longDate(t.due_on)}` : `Pour le ${longDate(t.due_on)}`}
                </span>
              ) : (
                <span className="text-secondaire text-texte-discret md:flex-none">Sans échéance</span>
              )}
            </div>
            <span className="flex flex-none items-center justify-end gap-2 text-secondaire text-texte-discret md:w-36 md:justify-start">
              {t.assignees.length > 0 ? (
                <>
                  <AvatarStack names={t.assignees.map((a) => a.name)} size={28} />
                  {t.assignees.length === 1 && <span aria-hidden="true" className="min-w-0 truncate max-md:hidden">{t.assignees[0]!.display_name}</span>}
                </>
              ) : (
                "Personne"
              )}
            </span>
          </li>
        );
      })}
    </ul>
  );
}
