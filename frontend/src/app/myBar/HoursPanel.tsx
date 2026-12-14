import { Link } from "react-router";
import { useTimesheetForm } from "../../api/myTimesheets";
import { classesBouton } from "../../ui/Button";
import { heures } from "../../ui/RatioHeures";
import { meta } from "./Panel";

// « Heures » of the My Bar (no separate « Timesheet » button): the hours I
// logged today in this hub, line by line (GET /my/timesheets/form, the
// « Nouveau timesheet » form), and « Noter des heures », which opens that form
// on « Mes heures ».

export function HoursPanel({ total, onNavigate }: { total: number | null | undefined; onNavigate: () => void }) {
  const form = useTimesheetForm(true);
  const entries = form.data?.today_entries ?? [];
  const sum = total ?? (form.data ? entries.reduce((n, e) => n + e.hours, 0) : null);
  return (
    <>
      <p className="m-0 mt-3 flex items-baseline gap-2">
        <span className="text-chiffre font-black tabular-nums" data-testid="my-bar-hours-total">
          {sum === null ? "…" : heures(sum)}
        </span>
        <span className="text-courant text-texte-discret">notées aujourd'hui</span>
      </p>
      {entries.length > 0 && (
        <ul className="m-0 mt-2 list-none p-0">
          {entries.map((e) => (
            <li key={e.id} className="flex min-h-9 items-center justify-between gap-3 border-t border-encre/7 py-1.5 first:border-t-0">
              <span className="min-w-0 truncate text-courant">{e.project ?? "Sans projet"}</span>
              <span className="flex-none text-courant font-bold tabular-nums">{heures(e.hours)}</span>
            </li>
          ))}
        </ul>
      )}
      {form.isError && <p className={`${meta} mt-2`}>Le détail du jour n'a pas pu être chargé.</p>}
      <div className="mt-4">
        <Link to="/my/timesheets?nouveau=1" onClick={onNavigate} className={`${classesBouton("primary")} h-11! pr-4!`}>
          Noter des heures
        </Link>
      </div>
    </>
  );
}
