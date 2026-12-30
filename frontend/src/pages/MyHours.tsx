import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import {
  kindInFields,
  useCreateTimesheet,
  useMyTimesheets,
  useTimesheetForm,
  useTrashTimesheet,
  useUpdateTimesheet,
  type MyTimesheets,
  type Kind,
  type Preset,
  type TimesheetEntry,
  type TimesheetFields,
  type TimesheetForm,
} from "../api/myTimesheets";
import { useAnnouncer } from "../lib/announce";
import { SegmentedControl } from "../ui/Fields";
import { ConfirmationOnline } from "../ui/InlineConfirmation";
import { Breadcrumb } from "../ui/Navigation";
import { hours, RatioHours } from "../ui/HoursRatio";
import { SearchedChoice } from "./administration/SearchSelect";
import { useFocusToArrival } from "./project/arrivalAnnouncement";

// « Mes heures » (v2), d'après la v1 `/my/timesheets` (#747) : la plage (un
// preset ou deux dates, dans l'adresse), le résumé par projet, la part facturée,
// puis mes lignes regroupées par mois avec leur sous-total. Comme en v1, une
// ligne se corrige sur place (`Timesheet#corriger` : le verrou des kilomètres
// remboursés vaut aussi ici) et part à la corbeille si le serveur l'accepte ;
// « Nouveau timesheet » est le panneau v1 de la barre du bas (Semos par défaut).

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const cardClass = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton ${focus}`;
const primaryClass = `${buttonClass} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`;
const createClass = `${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`;
const secondaryClass = `${buttonClass} bg-white text-prune ring-1 ring-inset ring-encre/15 hover:bg-survol-liste`;
const smallClass = `inline-flex min-h-11 min-w-11 items-center justify-center rounded-full px-3 text-sm font-bold ring-1 ring-inset ring-encre/15 no-underline hover:bg-survol-liste ${focus}`;
const inputClass = `min-h-11 w-full min-w-0 rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const labelClass = "text-sm font-bold text-encre";

const PRESETS: [Preset, string][] = [
  ["month", "Ce mois-ci"],
  ["quarter", "Ce trimestre"],
  ["year", "Cette année"],
  ["all", "Tout"],
];

const KINDS: Record<Kind, { libelle: string; tint: string }> = {
  billable: { libelle: "Facturable", tint: "bg-tuile-lavande text-prune" },
  beyond_package: { libelle: "Facturable · hors forfait", tint: "bg-tuile-lavande text-prune ring-1 ring-inset ring-prune/40" },
  volunteer: { libelle: "Bénévole", tint: "bg-tuile-ble text-ton-attention" },
};

const BEYOND_PACKAGE_HELP = "Il s'agit d'heures que je ne facturerai pas car tout le forfait est épuisé.";
const KM_LOCK = "Déjà remboursés dans une note de frais : ils ne peuvent plus être modifiés.";

const day = (iso: string, options: Intl.DateTimeFormatOptions) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", options);
const shortDate = (iso: string) => day(iso, { day: "numeric", month: "long", year: "numeric" });
// La virgule est la décimale qu'on tape en Belgique : « 1,5 » vaut 1.5 (comme la v1).
const number = (raw: string) => raw.trim().replace(",", ".");

// Une erreur posée SUR un champ : aria-invalid, aria-describedby, le focus sur
// le champ et un message `role=alert` sous lui, redit à chaque nouvel essai
// (`n` en clé). Le focus suit un compteur, jamais l'état seul.
type Error = { champ: string; texte: string; n: number } | null;
function useFieldError() {
  const [error, setError] = useState<Error>(null);
  const tour = error?.n;
  useEffect(() => {
    if (tour !== undefined && error) document.getElementById(error.champ)?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tour]);
  return {
    erreur: error,
    set: (field: string, text: string) => setError((e) => ({ champ: field, texte: text, n: (e?.n ?? 0) + 1 })),
    clear: () => setError(null),
    described: (field: string, other?: string) => {
      const faulty = error?.champ === field;
      const ids = [faulty ? `${field}-erreur` : null, other].filter(Boolean).join(" ");
      return { "aria-invalid": faulty || undefined, "aria-describedby": ids || undefined };
    },
    message: (field: string) =>
      error?.champ === field ? (
        <p key={error.n} id={`${field}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error.texte}
        </p>
      ) : null,
  };
}

// Ce que le serveur refuse, rendu au champ qu'il nomme (`error.fields`), ou à
// un champ choisi pour les refus du projet.
function serverRefusal(e: unknown, fields: Partial<Record<string, string>>, project?: string): { champ: string | null; texte: string } {
  if (e instanceof ApiError) {
    const err = (e.details as { error?: { messages?: string[]; fields?: string[] } }).error;
    if (e.code === "time_tracking_disabled") return { champ: project ?? null, texte: "Le suivi du temps est désactivé pour ce projet." };
    if (e.code === "project_archived") return { champ: project ?? null, texte: "Ce projet est archivé : on n'y pointe plus d'heures." };
    if (e.code === "invalid") {
      const field = (err?.fields ?? []).map((f) => fields[f]).find(Boolean) ?? null;
      return { champ: field, texte: err?.messages?.join(" ") || "Ces heures n'ont pas pu être enregistrées." };
    }
    if (e.status === 404) return { champ: null, texte: "Cette ligne n'existe plus." };
  }
  return { champ: null, texte: "Ces heures n'ont pas pu être enregistrées. Réessaie dans un instant." };
}

export function MyHours() {
  const [params] = useSearchParams();
  const range = { preset: params.get("preset") ?? undefined, from: params.get("from") ?? undefined, to: params.get("to") ?? undefined };
  const query = useMyTimesheets(range);
  const h1 = useRef<HTMLHeadingElement>(null);
  const open = useRef<HTMLButtonElement>(null);
  useFocusToArrival(query.data ? "mes-heures" : null, h1);
  const d = query.data;
  // `?project=` (le bouton « Saisir du temps » du Reporting d'un projet) ouvre « Nouveau timesheet »
  // déjà réglé sur ce projet.
  const requestProject = Number(params.get("project"));
  const initialProject = Number.isInteger(requestProject) && requestProject > 0 ? requestProject : null;
  // `?new=1` (« Noter des heures » of the My Bar) opens it too, on no project.
  const [fresh, setNew] = useState(initialProject !== null || params.get("new") === "1");
  // Asked again while already here: the address changes, the form opens.
  const newRequest = params.get("new") === "1";
  useEffect(() => {
    if (newRequest) setNew(true);
  }, [newRequest]);
  // Une seule annonce pour la page : enregistré, modifié, supprimé.
  // `useAnnouncer` vide puis remplit la région : un deuxième « enregistré »
  // identique au premier est lu à nouveau.
  const [announcement, setAnnouncement] = useAnnouncer();

  return (
    <div className="flex min-w-0 max-w-4xl flex-col gap-5 pb-10">
      <Breadcrumb items={[{ libelle: "Mes heures" }]} />
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Mes heures
        </h1>
        <div data-page-actions="" className="flex flex-wrap items-center gap-2">
          <button ref={open} type="button" aria-expanded={fresh} aria-controls="nouveau-timesheet" onClick={() => setNew((o) => !o)} className={createClass}>
            <span aria-hidden="true">+</span>Nouveau timesheet
          </button>
          {d && d.entries.length > 0 && (
            <a href={d.csv_url} className={secondaryClass} data-testid="mes-heures-csv">
              Exporter en CSV
            </a>
          )}
        </div>
      </div>
      <p role="status" className="sr-only" data-testid="mes-heures-annonce">
        {announcement}
      </p>

      {fresh && (
        <NewTimesheet
          initialProject={initialProject}
          announce={setAnnouncement}
          fermer={() => {
            setNew(false);
            open.current?.focus();
          }}
        />
      )}

      {query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes heures.</p>
          <button type="button" onClick={() => void query.refetch()} className={primaryClass}>
            Réessayer
          </button>
        </div>
      ) : (
        <>
          <Range d={d} inProgress={query.isFetching} />
          {d.by_project.length > 0 && <ByProject d={d} />}
          <RatioHours r={d.ratio} titre="Facturé vs bénévole" intro={`Du ${shortDate(d.from)} au ${shortDate(d.to)}.`} testId="mes-heures-ratio" />
          <Detail entries={d.entries} announce={setAnnouncement} fallback={h1} />
        </>
      )}
    </div>
  );
}

// La plage : quatre presets, ou deux dates libres. Les deux vivent dans l'adresse.
function Range({ d, inProgress }: { d: MyTimesheets; inProgress: boolean }) {
  const [, setParams] = useSearchParams();
  const [du, setFrom] = useState(d.from);
  const [to, setTo] = useState(d.to);
  const errors = useFieldError();
  const id = useId();
  const idOf = `${id}-du`;
  const idTo = `${id}-au`;
  // Une autre plage arrive (un preset) : les champs la reflètent.
  useEffect(() => {
    setFrom(d.from);
    setTo(d.to);
  }, [d.from, d.to]);
  const unreadable = (field: string) => (document.getElementById(field) as HTMLInputElement | null)?.validity.badInput === true;

  const show = (e: FormEvent) => {
    e.preventDefault();
    if (unreadable(idOf) || !du) return errors.set(idOf, "Choisis le premier jour de la plage.");
    if (unreadable(idTo) || !to) return errors.set(idTo, "Choisis le dernier jour de la plage.");
    if (to < du) return errors.set(idTo, "Le dernier jour ne peut pas précéder le premier.");
    errors.clear();
    setParams({ from: du, to: to });
  };
  const field = (key: string, label: string, value: string, change: (v: string) => void) => (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={key} className={labelClass}>
        {label}
      </label>
      <input
        id={key}
        type="date"
        value={value}
        onChange={(e) => (change(e.target.value), errors.erreur?.champ === key && errors.clear())}
        {...errors.described(key)}
        className={`${inputClass} w-auto`}
        data-testid={`mes-heures-${key === idOf ? "du" : "au"}`}
      />
      {errors.message(key)}
    </div>
  );

  return (
    <div className="flex min-w-0 flex-col gap-3">
      <nav aria-label="Période" className="flex flex-wrap gap-2">
        {PRESETS.map(([key, label]) => (
          <Link
            key={key}
            to={`?preset=${key}`}
            aria-current={d.preset === key ? "page" : undefined}
            className={`${buttonClass} no-underline ${d.preset === key ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"}`}
          >
            {label}
          </Link>
        ))}
      </nav>
      <form onSubmit={show} noValidate className="flex min-w-0 flex-wrap items-start gap-3" aria-label="Plage de dates">
        {field(idOf, "Du", du, setFrom)}
        {field(idTo, "Au", to, setTo)}
        <button type="submit" className={`${secondaryClass} sm:mt-6`}>
          Afficher
        </button>
      </form>
      <p role="status" className="m-0 text-sm text-texte-discret" data-testid="mes-heures-etat">
        {inProgress ? "Chargement…" : `${d.entries.length} ligne${d.entries.length > 1 ? "s" : ""} du ${shortDate(d.from)} au ${shortDate(d.to)}`}
      </p>
    </div>
  );
}

// Par projet, le plus chargé d'abord : combien, dont combien dans le forfait,
// hors forfait et bénévole. Le Reporting du projet, seulement là où il s'ouvre.
// À partir de deux projets, le total en pied (sous un seul, il recopierait la ligne).
function ByProject({ d }: { d: MyTimesheets }) {
  const max = Math.max(...d.by_project.map((p) => p.hours), 0);
  const volumes = (within: number, outside: number, volunteer: number) => (
    <dl className="m-0 grid grid-cols-1 gap-1 text-sm min-[380px]:grid-cols-3">
      <div>
        <dt className="text-texte-discret">Dans le forfait</dt>
        <dd className="m-0 font-bold text-prune">{hours(within)}</dd>
      </div>
      <div>
        <dt className="text-texte-discret">Hors forfait</dt>
        <dd className="m-0 font-bold text-prune">{hours(outside)}</dd>
      </div>
      <div>
        <dt className="text-texte-discret">Bénévole</dt>
        <dd className="m-0 font-bold text-encre-douce">{hours(volunteer)}</dd>
      </div>
    </dl>
  );
  return (
    <section aria-labelledby="mes-heures-par-projet" className={`${cardClass} flex min-w-0 flex-col gap-3 p-5 sm:p-6`}>
      <h2 id="mes-heures-par-projet" className="m-0 text-lg font-black text-encre">
        Par projet
      </h2>
      <ul className="m-0 flex list-none flex-col gap-4 p-0">
        {d.by_project.map((p) => (
          <li key={p.project_id} className="flex min-w-0 flex-col gap-2 border-b border-encre/5 pb-4 last:border-0 last:pb-0" data-testid="mes-heures-projet">
            <div className="flex min-w-0 flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
              <h3 className="m-0 min-w-0 text-base font-bold text-encre [overflow-wrap:anywhere]">{p.name}</h3>
              <span className="text-lg font-black text-encre">{hours(p.hours)}</span>
            </div>
            <div className="w-full max-w-56" aria-hidden="true">
              <div className="flex h-1.5 overflow-hidden rounded-full bg-encre/10" style={{ width: `${max > 0 ? (p.hours / max) * 100 : 0}%` }}>
                {(
                  [
                    [p.within_package_hours, "bg-encre"],
                    [p.beyond_package_hours, "bg-data-recettes"],
                    [p.volunteer_hours, "bg-data-depenses"],
                  ] as const
                ).map(([h, tint]) => (h > 0 && p.hours > 0 ? <span key={tint} className={`block ${tint}`} style={{ width: `${(h / p.hours) * 100}%` }} /> : null))}
              </div>
            </div>
            {volumes(p.within_package_hours, p.beyond_package_hours, p.volunteer_hours)}
            {p.reporting_url && (
              <a href={p.reporting_url} className={`inline-flex min-h-11 w-fit items-center text-sm font-bold text-prune underline ${focus}`}>
                Reporting du projet {p.name}
              </a>
            )}
          </li>
        ))}
      </ul>
      {d.by_project.length > 1 && (
        <div className="flex min-w-0 flex-col gap-2 border-t border-encre/10 pt-4" data-testid="mes-heures-total">
          <div className="flex flex-wrap items-baseline justify-between gap-x-3">
            <h3 className="m-0 text-base font-black uppercase tracking-wide text-encre-douce">Total</h3>
            <span className="text-lg font-black text-encre">{hours(d.ratio.total_hours)}</span>
          </div>
          {volumes(d.ratio.within_package_hours, d.ratio.beyond_package_hours, d.ratio.volunteer_hours)}
        </div>
      )}
    </section>
  );
}

// Mes lignes, par mois, de la plus récente à la plus ancienne, avec le
// sous-total du mois (facturable, bénévole, kilomètres, même à 0 comme en v1).
function Detail({ entries, announce, fallback }: { entries: TimesheetEntry[]; announce: (t: string) => void; fallback: React.RefObject<HTMLElement | null> }) {
  // Après une correction ou une suppression, le focus va au bouton nommé par son
  // id : tout de suite (le formulaire qui l'avait disparaît), puis une fois la
  // liste relue, parce qu'une date déplace la ligne d'un mois à l'autre et que
  // le bouton est alors un autre élément. Sans bouton, le titre de la page.
  const [target, setTarget] = useState<{ id: string; avant: TimesheetEntry[] } | null>(null);
  useEffect(() => {
    if (!target || entries === target.avant) return;
    setTarget(null);
    const el = document.getElementById(target.id);
    if (el) el.focus();
    else fallback.current?.focus();
  }, [target, entries, fallback]);
  const aim = (id: string) => {
    document.getElementById(id)?.focus();
    setTarget({ id, avant: entries });
  };

  if (entries.length === 0) {
    return (
      <p className={`${cardClass} m-0 p-5 text-encre-douce`} data-testid="mes-heures-vide">
        Aucun temps enregistré sur cette période.
      </p>
    );
  }
  const month = new Map<string, TimesheetEntry[]>();
  for (const e of entries) month.set(e.worked_on.slice(0, 7), [...(month.get(e.worked_on.slice(0, 7)) ?? []), e]);
  return (
    <section aria-labelledby="mes-heures-detail" className="flex min-w-0 flex-col gap-4">
      <h2 id="mes-heures-detail" className="m-0 text-lg font-black text-encre">
        Le détail
      </h2>
      {[...month.entries()].map(([key, rows]) => {
        const billable = rows.filter((l) => l.nature !== "volunteer").reduce((s, l) => s + l.hours, 0);
        const volunteers = rows.filter((l) => l.nature === "volunteer").reduce((s, l) => s + l.hours, 0);
        const km = rows.reduce((s, l) => s + l.kilometers, 0);
        const monthName = day(`${key}-01`, { month: "long", year: "numeric" });
        return (
          <section key={key} aria-labelledby={`mois-${key}`} className={`${cardClass} flex min-w-0 flex-col p-2`} data-testid="mes-heures-mois">
            <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1 px-3 pb-1 pt-2">
              <h3 id={`mois-${key}`} className="m-0 text-base font-bold text-encre first-letter:uppercase">
                {monthName} <span className="text-sm font-normal text-texte-discret">· {rows.length} ligne{rows.length > 1 ? "s" : ""}</span>
              </h3>
              <p className="m-0 text-sm text-encre-douce" data-testid="mes-heures-sous-total">
                <span className="font-bold text-prune">{hours(billable)} facturables</span>
                {" · "}
                <span className="font-bold text-ton-attention">{hours(volunteers)} bénévoles</span>
                {` · ${km} km`}
              </p>
            </div>
            <ul className="m-0 flex list-none flex-col p-0">
              {rows.map((l) => {
                const i = entries.indexOf(l);
                const neighbour = entries[i + 1] ?? entries[i - 1];
                return (
                  <Row
                    key={l.id}
                    l={l}
                    announce={announce}
                    afterCorrection={() => aim(`modifier-${l.id}`)}
                    afterDeletion={() => aim(neighbour ? `modifier-${neighbour.id}` : "")}
                  />
                );
              })}
            </ul>
          </section>
        );
      })}
    </section>
  );
}

function Row({
  l,
  announce,
  afterCorrection,
  afterDeletion,
}: {
  l: TimesheetEntry;
  announce: (t: string) => void;
  afterCorrection: () => void;
  afterDeletion: () => void;
}) {
  const n = KINDS[l.nature];
  const date = shortDate(l.worked_on);
  const name = `la ligne du ${date}${l.project ? `, ${l.project.name}` : ""}`;
  const [mode, setMode] = useState<"lire" | "modifier" | "supprimer">("lire");
  const edit = useRef<HTMLButtonElement>(null);
  const remove = useRef<HTMLButtonElement>(null);
  const discard = useTrashTimesheet();
  const [refusal, setRefusal] = useState<{ texte: string; n: number } | null>(null);

  const confirm = () =>
    discard.mutate(l.id, {
      onSuccess: () => {
        announce(`Ligne du ${date} supprimée.`);
        afterDeletion();
      },
      onError: (e) => {
        if (e instanceof ApiError && e.status === 404) {
          announce(`La ligne du ${date} n'existait plus.`);
          return afterDeletion();
        }
        setMode("lire");
        setRefusal((r) => ({
          texte:
            e instanceof ApiError && e.code === "not_trashable"
              ? "Ces heures sont reprises dans une note de frais : elles ne peuvent plus être supprimées."
              : "Ces heures n'ont pas pu être supprimées. Réessaie dans un instant.",
          n: (r?.n ?? 0) + 1,
        }));
        remove.current?.focus();
      },
    });

  return (
    <li className="flex min-w-0 flex-col gap-2 border-t border-encre/5 px-3 py-2" data-testid="mes-heures-ligne">
      <div className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1">
        <div className="flex min-w-0 flex-1 basis-52 flex-col">
          <span className="text-sm text-texte-discret">
            {date}
            {l.project && <> · <span className="font-bold text-encre [overflow-wrap:anywhere]">{l.project.name}</span></>}
          </span>
          {l.description && <span className="text-[15px] text-encre [overflow-wrap:anywhere]">{l.description}</span>}
        </div>
        <span className={`rounded-md px-1.5 text-xs font-bold leading-5 ${n.tint}`}>{n.libelle}</span>
        {l.kilometers > 0 && (
          <span className="text-sm text-encre-douce">
            {l.kilometers} km{l.kilometers_locked && <span className="text-texte-discret"> (déjà remboursés dans une note de frais)</span>}
          </span>
        )}
        <span className="min-w-14 text-right text-base font-bold tabular-nums text-encre">{hours(l.hours)}</span>
        <span className="flex gap-2">
          <button
            ref={edit}
            id={`modifier-${l.id}`}
            type="button"
            aria-expanded={mode === "modifier"}
            aria-label={`Modifier ${name}`}
            onClick={() => setMode((m) => (m === "modifier" ? "lire" : "modifier"))}
            className={`${smallClass} text-prune`}
          >
            Modifier
          </button>
          {l.trashable && (
            <button
              ref={remove}
              type="button"
              aria-expanded={mode === "supprimer"}
              aria-label={`Supprimer ${name}`}
              onClick={() => setMode((m) => (m === "supprimer" ? "lire" : "supprimer"))}
              className={`${smallClass} text-encre-douce`}
            >
              Supprimer
            </button>
          )}
        </span>
      </div>
      {refusal && mode === "lire" && (
        <p key={refusal.n} role="alert" className="m-0 text-sm font-bold text-alerte">
          {refusal.texte}
        </p>
      )}
      {mode === "supprimer" && (
        <ConfirmationOnline
          texte={`Supprimer ces heures (${hours(l.hours)}, ${date}) ?`}
          libelle="Supprimer"
          danger
          envoi={discard.isPending}
          namedByQuestion
          onConfirm={confirm}
          onCancel={() => {
            setMode("lire");
            remove.current?.focus();
          }}
        />
      )}
      {mode === "modifier" && (
        <Correction
          l={l}
          fermer={() => {
            setMode("lire");
            edit.current?.focus();
          }}
          corrected={() => {
            setMode("lire");
            setRefusal(null);
            announce(`Ligne du ${date} modifiée.`);
            afterCorrection();
          }}
        />
      )}
    </li>
  );
}

// La correction d'une ligne : les champs que la v1 édite sur place (date, note,
// heures, nature, kilomètres). Le projet ne bouge pas d'ici (geste d'admin,
// #1647) ; la phase et le reste vivent dans l'écran complet de la v1.
function Correction({ l, fermer: close, corrected }: { l: TimesheetEntry; fermer: () => void; corrected: () => void }) {
  const id = useId();
  const ids = { worked_on: `${id}-date`, description: `${id}-note`, hours: `${id}-heures`, nature: `${id}-nature`, kilometers: `${id}-km` };
  const [v, setV] = useState({ worked_on: l.worked_on, description: l.description ?? "", hours: String(l.hours).replace(".", ","), nature: l.nature, kilometers: String(l.kilometers) });
  const errors = useFieldError();
  const correct = useUpdateTimesheet();
  const [general, setGeneral] = useState<{ texte: string; n: number } | null>(null);
  const first = useRef<HTMLInputElement>(null);
  useEffect(() => first.current?.focus(), []);
  const change = (key: keyof typeof v, value: string) => {
    setV((x) => ({ ...x, [key]: value }));
    if (errors.erreur?.champ === ids[key]) errors.clear();
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (correct.isPending) return;
    if (!v.worked_on) return errors.set(ids.worked_on, "Choisis le jour de ces heures.");
    const h = Number(number(v.hours));
    if (!v.hours.trim() || !Number.isFinite(h) || h <= 0) return errors.set(ids.hours, "Indique un nombre d'heures supérieur à 0 (ex. 1,5).");
    if (!l.kilometers_locked && !/^\d*$/.test(v.kilometers.trim())) return errors.set(ids.kilometers, "Indique un nombre entier de kilomètres (ou laisse vide).");
    errors.clear();
    // Seul ce qui a changé part : un PATCH ne réécrit que ce qu'il porte.
    const fields: TimesheetFields = {};
    if (v.worked_on !== l.worked_on) fields.worked_on = v.worked_on;
    if (v.description.trim() !== (l.description ?? "")) fields.description = v.description.trim();
    if (h !== l.hours) fields.hours = number(v.hours);
    if (v.nature !== l.nature) Object.assign(fields, kindInFields(v.nature));
    if (!l.kilometers_locked && Number(v.kilometers.trim() || 0) !== l.kilometers) fields.kilometers = v.kilometers.trim() || "0";
    // Rien n'a changé : on referme, sans rien écrire ni annoncer.
    if (Object.keys(fields).length === 0) return close();
    correct.mutate(
      { id: l.id, champs: fields },
      {
        onSuccess: corrected,
        onError: (err) => {
          const r = serverRefusal(err, { worked_on: ids.worked_on, hours: ids.hours, kilometers: ids.kilometers, description: ids.description, billable: ids.nature, beyond_package: ids.nature });
          if (r.champ) errors.set(r.champ, r.texte);
          else setGeneral((g) => ({ texte: r.texte, n: (g?.n ?? 0) + 1 }));
        },
      },
    );
  };

  const field = (key: keyof typeof ids, label: string, input: ReactNode, wide = false) => (
    <div className={`flex min-w-0 flex-col gap-1 ${wide ? "sm:col-span-2" : ""}`}>
      <label htmlFor={ids[key]} className={labelClass}>
        {label}
      </label>
      {input}
      {errors.message(ids[key])}
    </div>
  );

  return (
    <form
      onSubmit={send}
      noValidate
      // Échap referme la correction sans rien écrire, le focus revient à « Modifier ».
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          close();
        }
      }}
      aria-label={`Modifier la ligne du ${shortDate(l.worked_on)}`} className="grid min-w-0 gap-3 rounded-xl bg-fond-vide p-3 sm:grid-cols-2" data-testid="mes-heures-correction">
      {field("worked_on", "Date", <input ref={first} id={ids.worked_on} type="date" value={v.worked_on} onChange={(e) => change("worked_on", e.target.value)} {...errors.described(ids.worked_on)} className={inputClass} />)}
      {field("hours", "Heures", <input id={ids.hours} type="text" inputMode="decimal" autoComplete="off" value={v.hours} onChange={(e) => change("hours", e.target.value)} {...errors.described(ids.hours)} className={inputClass} />)}
      {field(
        "nature",
        "Nature",
        <select id={ids.nature} value={v.nature} onChange={(e) => change("nature", e.target.value)} {...errors.described(ids.nature)} className={inputClass}>
          {(Object.keys(KINDS) as Kind[]).map((key) => (
            <option key={key} value={key}>
              {KINDS[key].libelle}
            </option>
          ))}
        </select>,
      )}
      {field(
        "kilometers",
        "Kilomètres",
        <>
          <input
            id={ids.kilometers}
            type="text"
            inputMode="numeric"
            autoComplete="off"
            value={v.kilometers}
            readOnly={l.kilometers_locked}
            onChange={(e) => change("kilometers", e.target.value)}
            {...errors.described(ids.kilometers, l.kilometers_locked ? `${ids.kilometers}-verrou` : undefined)}
            className={`${inputClass} read-only:bg-fond-vide read-only:text-encre-douce`}
          />
          {l.kilometers_locked && (
            <p id={`${ids.kilometers}-verrou`} className="m-0 text-sm text-texte-discret">
              {KM_LOCK}
            </p>
          )}
        </>,
      )}
      {field("description", "Notes ou phase", <input id={ids.description} type="text" value={v.description} onChange={(e) => change("description", e.target.value)} {...errors.described(ids.description)} className={inputClass} />, true)}
      {general && (
        <p key={general.n} role="alert" className="m-0 text-sm font-bold text-alerte sm:col-span-2">
          {general.texte}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
        <button type="submit" aria-disabled={correct.isPending || undefined} className={primaryClass}>
          {correct.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={close} className={secondaryClass}>
          Annuler
        </button>
        <Link to={`/timesheets/${l.id}/edit`} className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}>
          Phase et autres réglages (écran complet)
        </Link>
      </div>
    </form>
  );
}

// « Nouveau timesheet » : le panneau v1 de la barre du bas (#770). Pas de projet
// présélectionné (2026-09-06), Semos par défaut (2026-10-28), la case « hors
// forfait » seulement sur du facturable, et ce qui est déjà saisi aujourd'hui.
function NewTimesheet({ announce, fermer: close, initialProject }: { announce: (t: string) => void; fermer: () => void; initialProject: number | null }) {
  const form = useTimesheetForm(true);
  const f = form.data;
  return (
    <section id="nouveau-timesheet" aria-labelledby="nouveau-timesheet-titre" className={`${cardClass} flex min-w-0 flex-col gap-4 p-5 sm:p-6`} data-testid="nouveau-timesheet">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 id="nouveau-timesheet-titre" className="m-0 text-lg font-black text-encre">
          Nouveau timesheet
        </h2>
        <button type="button" onClick={close} className={secondaryClass}>
          Fermer
        </button>
      </div>
      {form.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : !f ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void form.refetch()} className={primaryClass}>
            Réessayer
          </button>
        </div>
      ) : (
        <>
          <div role="note" className="rounded-xl bg-fond-vide p-3 text-sm" data-testid="nouveau-timesheet-terranova">
            <p className="m-0 font-bold text-encre">Projets de design</p>
            <p className="m-0 text-encre-douce">Les heures prestées sur les projets de design peuvent désormais être enregistrées directement dans Terranova.</p>
            {/* Comme en v1 : Terranova s'ouvre dans un nouvel onglet, et le lien le dit. */}
            <a href={f.designer_url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
              Pointer dans Terranova<span className="sr-only"> (nouvel onglet)</span>
            </a>
          </div>
          {f.today_entries.length > 0 && (
            <div className="flex min-w-0 flex-col gap-1" data-testid="nouveau-timesheet-aujourdhui">
              <h3 className="m-0 text-sm font-bold text-encre">Déjà enregistré aujourd'hui</h3>
              <ul className="m-0 flex list-none flex-col gap-1 p-0 text-sm text-encre-douce">
                {f.today_entries.map((t) => (
                  <li key={t.id} className="flex min-w-0 flex-wrap gap-x-2">
                    <span className="min-w-0 [overflow-wrap:anywhere]">{t.project}</span>
                    <span className="font-bold tabular-nums">{hours(t.hours)}</span>
                    <span>{t.nature === "volunteer" ? "Semos" : "Facturable"}</span>
                  </li>
                ))}
              </ul>
            </div>
          )}
          {f.groups.length === 0 ? (
            <p className="m-0 text-encre-douce" data-testid="nouveau-timesheet-aucun-projet">
              Aucun projet n'a le suivi du temps activé ici.
            </p>
          ) : (
            <Input f={f} announce={announce} initialProject={initialProject} />
          )}
        </>
      )}
    </section>
  );
}

function Input({ f, announce, initialProject }: { f: TimesheetForm; announce: (t: string) => void; initialProject: number | null }) {
  const id = useId();
  const ids = { worked_on: `${id}-date`, project: `${id}-projet`, hours: `${id}-heures`, kilometers: `${id}-km`, description: `${id}-note`, nature: `${id}-nature` };
  const empty = { hours: "", kilometers: "", description: "", facturable: false, beyondPackage: false };
  const [worked, setWorked] = useState(f.today);
  // Un projet demandé dans l'adresse n'est retenu que s'il a le suivi du temps activé ici (il est dans la liste).
  const knownRequestProject = initialProject !== null && f.groups.some((g) => g.projects.some((p) => p.id === initialProject));
  const notFoundProject = initialProject !== null && !knownRequestProject;
  const [project, setProject] = useState(() => (knownRequestProject ? String(initialProject) : ""));
  const [v, setV] = useState(empty);
  const errors = useFieldError();
  const create = useCreateTimesheet();
  const [general, setGeneral] = useState<{ texte: string; n: number } | null>(null);
  const first = useRef<HTMLInputElement>(null);
  useEffect(() => first.current?.focus(), []);

  // Le projet se choisit dans le champ : on tape, les groupes déjà chargés se
  // filtrent (sans accents). Rien ne part au serveur, la liste est celle du formulaire.
  const flat = (t: string) => t.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();
  const projectName = f.groups.flatMap((g) => g.projects).find((p) => String(p.id) === project)?.name ?? null;
  const searchProject = (q: string) => {
    const searched = flat(q.trim());
    return Promise.resolve(
      f.groups
        .map((g) => ({
          libelle: g.label,
          options: g.projects.filter((p) => !searched || flat(p.name).includes(searched)).map((p) => ({ cle: String(p.id), libelle: p.name })),
        }))
        .filter((g) => g.options.length > 0),
    );
  };
  const clear = (field: string) => errors.erreur?.champ === field && errors.clear();

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    if (!worked) return errors.set(ids.worked_on, "Choisis le jour de ces heures.");
    if (!project) return errors.set(ids.project, "Choisis un projet avant d'enregistrer.");
    const h = Number(number(v.hours));
    if (!v.hours.trim() || !Number.isFinite(h) || h <= 0) return errors.set(ids.hours, "Indique un nombre d'heures supérieur à 0 (ex. 1,5).");
    if (!/^\d*$/.test(v.kilometers.trim())) return errors.set(ids.kilometers, "Indique un nombre entier de kilomètres (ou laisse vide).");
    errors.clear();
    create.mutate(
      {
        project_id: Number(project),
        worked_on: worked,
        hours: number(v.hours),
        kilometers: v.kilometers.trim() || "0",
        description: v.description.trim(),
        billable: v.facturable,
        // La case ne veut rien dire sur du Semos : elle ne part que sur du facturable.
        beyond_package: v.facturable && v.beyondPackage,
      },
      {
        onSuccess: () => {
          setGeneral(null);
          setV(empty);
          announce("Merci, ton timesheet est enregistré.");
          first.current?.focus();
        },
        onError: (err) => {
          const r = serverRefusal(err, { worked_on: ids.worked_on, hours: ids.hours, kilometers: ids.kilometers, description: ids.description, billable: ids.nature, beyond_package: ids.nature }, ids.project);
          if (r.champ) errors.set(r.champ, r.texte);
          else setGeneral((g) => ({ texte: r.texte, n: (g?.n ?? 0) + 1 }));
        },
      },
    );
  };

  const label = (field: string, text: string) => (
    <label htmlFor={field} className={labelClass}>
      {text}
    </label>
  );

  return (
    <form onSubmit={send} noValidate aria-labelledby="nouveau-timesheet-titre" className="grid min-w-0 gap-4 sm:grid-cols-3" data-testid="nouveau-timesheet-formulaire">
      <div className="flex min-w-0 flex-col gap-1">
        {label(ids.worked_on, "Date")}
        <input ref={first} id={ids.worked_on} type="date" value={worked} onChange={(e) => (setWorked(e.target.value), clear(ids.worked_on))} {...errors.described(ids.worked_on)} className={inputClass} />
        {errors.message(ids.worked_on)}
      </div>
      <div className="flex min-w-0 flex-col gap-1">
        {label(ids.hours, "Heures")}
        <input id={ids.hours} type="text" inputMode="decimal" autoComplete="off" value={v.hours} onChange={(e) => (setV((x) => ({ ...x, hours: e.target.value })), clear(ids.hours))} {...errors.described(ids.hours)} className={inputClass} />
        {errors.message(ids.hours)}
      </div>
      <div className="flex min-w-0 flex-col gap-1">
        {label(ids.kilometers, "Kilomètres")}
        <input
          id={ids.kilometers}
          type="text"
          inputMode="numeric"
          autoComplete="off"
          placeholder="0"
          value={v.kilometers}
          onChange={(e) => (setV((x) => ({ ...x, kilometers: e.target.value })), clear(ids.kilometers))}
          {...errors.described(ids.kilometers)}
          className={inputClass}
        />
        {errors.message(ids.kilometers)}
      </div>

      {notFoundProject && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte sm:col-span-3" data-testid="nouveau-timesheet-projet-introuvable">
          Le projet demandé n'est pas dans ce hub, ou son suivi du temps n'est pas activé : choisis un projet dans la liste.
        </p>
      )}
      <div className="flex min-w-0 flex-col gap-1 sm:col-span-3">
        <span className={labelClass}>Projet</span>
        <SearchedChoice
          id={ids.project}
          valeur={project}
          libelle={projectName}
          search={searchProject}
          vide="Choisir un projet…"
          etiquette="Projet"
          invalid={errors.described(ids.project)["aria-invalid"]}
          describedBy={errors.described(ids.project)["aria-describedby"]}
          onChoose={(key) => (setProject(key), clear(ids.project))}
        />
        {errors.message(ids.project)}
      </div>

      <div className="flex min-w-0 flex-col gap-1 sm:col-span-3">
        {label(ids.description, "Note")}
        <input
          id={ids.description}
          type="text"
          maxLength={f.note_max}
          placeholder="Note ou précisions (phase du projet, …)"
          value={v.description}
          onChange={(e) => (setV((x) => ({ ...x, description: e.target.value })), clear(ids.description))}
          {...errors.described(ids.description)}
          className={inputClass}
        />
        {errors.message(ids.description)}
      </div>

      <div className="flex min-w-0 flex-col gap-2 sm:col-span-3">
        <span className={labelClass}>Nature de la prestation</span>
        <SegmentedControl
          id={ids.nature}
          label="Nature de la prestation"
          valeur={v.facturable ? "facturable" : "semos"}
          choix={[
            { valeur: "facturable", libelle: "Facturable" },
            { valeur: "semos", libelle: "Semos" },
          ]}
          invalid={errors.described(ids.nature)["aria-invalid"]}
          describedBy={errors.described(ids.nature)["aria-describedby"]}
          onChange={(choice) => {
            const billable = choice === "facturable";
            setV((x) => ({ ...x, facturable: billable, beyondPackage: billable ? x.beyondPackage : false }));
            clear(ids.nature);
          }}
        />
        {v.facturable && (
          <label className="flex min-h-11 items-start gap-2 text-[15px] text-encre">
            <input
              type="checkbox"
              checked={v.beyondPackage}
              onChange={(e) => setV((x) => ({ ...x, beyondPackage: e.target.checked }))}
              aria-describedby={`${id}-hors-forfait-aide`}
              className="mt-1 h-5 w-5 flex-none accent-prune"
            />
            <span>
              Heures hors forfait client
              <span id={`${id}-hors-forfait-aide`} className="block text-sm text-texte-discret">
                {BEYOND_PACKAGE_HELP}
              </span>
            </span>
          </label>
        )}
        {errors.message(ids.nature)}
      </div>

      {general && (
        <p key={general.n} role="alert" className="m-0 text-sm font-bold text-alerte sm:col-span-3">
          {general.texte}
        </p>
      )}
      <div className="sm:col-span-3">
        <button type="submit" aria-disabled={create.isPending || undefined} className={`${primaryClass} w-full sm:w-auto`}>
          {create.isPending ? "Enregistrement…" : "Enregistrer mon timesheet"}
        </button>
      </div>
    </form>
  );
}
