import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useSearchParams } from "react-router";
import { useMyTimesheets, type MyTimesheets, type Nature, type Preset, type TimesheetEntry } from "../api/myTimesheets";
import { heures, RatioHeures } from "../ui/RatioHeures";
import { useFocusALArrivee } from "./projet/annonceDArrivee";

// « Mes heures » (v2), d'après la v1 `/my/timesheets` (#747), en lecture : la
// plage (un preset ou deux dates, dans l'adresse), la part facturée, le résumé
// par projet, puis mes lignes regroupées par mois avec leur sous-total. Chaque
// ligne se modifie encore dans la v1 ; l'export CSV suit la plage affichée.

const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold ${focus}`;
const secondaire = `${bouton} bg-white text-brand-700 ring-1 ring-inset ring-loam-900/15 hover:bg-loam-900/5`;

const PRESETS: [Preset, string][] = [
  ["month", "Ce mois-ci"],
  ["quarter", "Ce trimestre"],
  ["year", "Cette année"],
  ["all", "Tout"],
];

const NATURES: Record<Nature, { libelle: string; teinte: string }> = {
  billable: { libelle: "Facturable", teinte: "bg-brand-100 text-brand-700" },
  beyond_package: { libelle: "Facturable · hors forfait", teinte: "bg-brand-50 text-brand-700 ring-1 ring-inset ring-brand-300" },
  volunteer: { libelle: "Bénévole", teinte: "bg-humus-100 text-humus-700" },
};

const jour = (iso: string, options: Intl.DateTimeFormatOptions) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", options);
const dateCourte = (iso: string) => jour(iso, { day: "numeric", month: "long", year: "numeric" });

export function MesHeures() {
  const [params] = useSearchParams();
  const range = { preset: params.get("preset") ?? undefined, from: params.get("from") ?? undefined, to: params.get("to") ?? undefined };
  const requete = useMyTimesheets(range);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(requete.data ? "mes-heures" : null, h1);
  const d = requete.data;

  return (
    <div className="flex min-w-0 max-w-4xl flex-col gap-5 pb-10">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
          Mes heures
        </h1>
        {d && d.entries.length > 0 && (
          <a href={d.csv_url} className={secondaire} data-testid="mes-heures-csv">
            Exporter en CSV
          </a>
        )}
      </div>

      {requete.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement…
        </p>
      ) : !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes heures.</p>
          <button type="button" onClick={() => void requete.refetch()} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <>
          <Plage d={d} enCours={requete.isFetching} />
          <RatioHeures r={d.ratio} titre="Facturé vs bénévole" intro={`Du ${dateCourte(d.from)} au ${dateCourte(d.to)}.`} testId="mes-heures-ratio" />
          {d.by_project.length > 0 && <ParProjet d={d} />}
          <Detail entries={d.entries} />
        </>
      )}
    </div>
  );
}

// La plage : quatre presets, ou deux dates libres. Les deux vivent dans l'adresse.
function Plage({ d, enCours }: { d: MyTimesheets; enCours: boolean }) {
  const [, setParams] = useSearchParams();
  const [du, setDu] = useState(d.from);
  const [au, setAu] = useState(d.to);
  const [erreur, setErreur] = useState<{ champ: string; texte: string; n: number } | null>(null);
  const id = useId();
  const idDu = `${id}-du`;
  const idAu = `${id}-au`;
  // Une autre plage arrive (un preset) : les champs la reflètent.
  useEffect(() => {
    setDu(d.from);
    setAu(d.to);
  }, [d.from, d.to]);
  const tour = erreur?.n;
  useEffect(() => {
    if (tour !== undefined && erreur) document.getElementById(erreur.champ)?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tour]);
  const poser = (champ: string, texte: string) => setErreur((e) => ({ champ, texte, n: (e?.n ?? 0) + 1 }));
  const illisible = (champ: string) => (document.getElementById(champ) as HTMLInputElement | null)?.validity.badInput === true;

  const afficher = (e: FormEvent) => {
    e.preventDefault();
    if (illisible(idDu) || !du) return poser(idDu, "Choisis le premier jour de la plage.");
    if (illisible(idAu) || !au) return poser(idAu, "Choisis le dernier jour de la plage.");
    if (au < du) return poser(idAu, "Le dernier jour ne peut pas précéder le premier.");
    setErreur(null);
    setParams({ from: du, to: au });
  };
  const champ = (cle: string, libelle: string, valeur: string, changer: (v: string) => void) => {
    const fautif = erreur?.champ === cle;
    return (
      <div className="flex min-w-0 flex-col gap-1">
        <label htmlFor={cle} className="text-sm font-bold text-loam-800">
          {libelle}
        </label>
        <input
          id={cle}
          type="date"
          value={valeur}
          onChange={(e) => (changer(e.target.value), fautif && setErreur(null))}
          aria-invalid={fautif || undefined}
          aria-describedby={fautif ? `${cle}-erreur` : undefined}
          className={`min-h-11 rounded-xl border border-loam-900/20 bg-white px-3 text-[15px] text-loam-900 ${focus}`}
          data-testid={`mes-heures-${cle === idDu ? "du" : "au"}`}
        />
        {fautif && (
          <p key={erreur.n} id={`${cle}-erreur`} role="alert" className="m-0 text-sm font-bold text-danger-700">
            {erreur.texte}
          </p>
        )}
      </div>
    );
  };

  return (
    <div className="flex min-w-0 flex-col gap-3">
      <nav aria-label="Période" className="flex flex-wrap gap-2">
        {PRESETS.map(([cle, libelle]) => (
          <Link
            key={cle}
            to={`?preset=${cle}`}
            aria-current={d.preset === cle ? "page" : undefined}
            className={`${bouton} no-underline ${d.preset === cle ? "bg-brand-600 text-white" : "bg-white text-loam-700 ring-1 ring-inset ring-loam-900/15 hover:bg-loam-900/5"}`}
          >
            {libelle}
          </Link>
        ))}
      </nav>
      <form onSubmit={afficher} noValidate className="flex min-w-0 flex-wrap items-start gap-3" aria-label="Plage de dates">
        {champ(idDu, "Du", du, setDu)}
        {champ(idAu, "Au", au, setAu)}
        <button type="submit" className={`${secondaire} sm:mt-6`}>
          Afficher
        </button>
      </form>
      <p role="status" className="m-0 text-sm text-loam-600" data-testid="mes-heures-etat">
        {enCours ? "Chargement…" : `${d.entries.length} ligne${d.entries.length > 1 ? "s" : ""} du ${dateCourte(d.from)} au ${dateCourte(d.to)}`}
      </p>
    </div>
  );
}

// Par projet, le plus chargé d'abord : combien, dont combien dans le forfait,
// hors forfait et bénévole. Le Reporting du projet, seulement là où il s'ouvre.
function ParProjet({ d }: { d: MyTimesheets }) {
  const max = Math.max(...d.by_project.map((p) => p.hours), 0);
  return (
    <section aria-labelledby="mes-heures-par-projet" className={`${carte} flex min-w-0 flex-col gap-3 p-5 sm:p-6`}>
      <h2 id="mes-heures-par-projet" className="m-0 text-lg font-black text-loam-900">
        Par projet
      </h2>
      <ul className="m-0 flex list-none flex-col gap-4 p-0">
        {d.by_project.map((p) => (
          <li key={p.project_id} className="flex min-w-0 flex-col gap-2 border-b border-loam-900/5 pb-4 last:border-0 last:pb-0" data-testid="mes-heures-projet">
            <div className="flex min-w-0 flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
              <h3 className="m-0 min-w-0 text-base font-bold text-loam-900 [overflow-wrap:anywhere]">{p.name}</h3>
              <span className="text-lg font-black text-loam-900">{heures(p.hours)}</span>
            </div>
            <div className="w-full max-w-56" aria-hidden="true">
              <div className="flex h-1.5 overflow-hidden rounded-full bg-loam-900/10" style={{ width: `${max > 0 ? (p.hours / max) * 100 : 0}%` }}>
                {(
                  [
                    [p.within_package_hours, "bg-brand-600"],
                    [p.beyond_package_hours, "bg-brand-300"],
                    [p.volunteer_hours, "bg-humus-300"],
                  ] as const
                ).map(([h, teinte]) => (h > 0 && p.hours > 0 ? <span key={teinte} className={`block ${teinte}`} style={{ width: `${(h / p.hours) * 100}%` }} /> : null))}
              </div>
            </div>
            <dl className="m-0 grid grid-cols-1 gap-1 text-sm min-[380px]:grid-cols-3">
              <div>
                <dt className="text-loam-600">Dans le forfait</dt>
                <dd className="m-0 font-bold text-brand-700">{heures(p.within_package_hours)}</dd>
              </div>
              <div>
                <dt className="text-loam-600">Hors forfait</dt>
                <dd className="m-0 font-bold text-brand-700">{heures(p.beyond_package_hours)}</dd>
              </div>
              <div>
                <dt className="text-loam-600">Bénévole</dt>
                <dd className="m-0 font-bold text-loam-700">{heures(p.volunteer_hours)}</dd>
              </div>
            </dl>
            {p.reporting_url && (
              <a href={p.reporting_url} className={`inline-flex min-h-11 w-fit items-center text-sm font-bold text-brand-700 underline ${focus}`}>
                Reporting du projet {p.name}
              </a>
            )}
          </li>
        ))}
      </ul>
    </section>
  );
}

// Mes lignes, par mois, de la plus récente à la plus ancienne, avec le
// sous-total du mois (facturable, bénévole, kilomètres).
function Detail({ entries }: { entries: TimesheetEntry[] }) {
  if (entries.length === 0) {
    return (
      <p className={`${carte} m-0 p-5 text-loam-700`} data-testid="mes-heures-vide">
        Aucun temps enregistré sur cette période.
      </p>
    );
  }
  const mois = new Map<string, TimesheetEntry[]>();
  for (const e of entries) mois.set(e.worked_on.slice(0, 7), [...(mois.get(e.worked_on.slice(0, 7)) ?? []), e]);
  return (
    <section aria-labelledby="mes-heures-detail" className="flex min-w-0 flex-col gap-4">
      <h2 id="mes-heures-detail" className="m-0 text-lg font-black text-loam-900">
        Le détail
      </h2>
      {[...mois.entries()].map(([cle, lignes]) => {
        const facturables = lignes.filter((l) => l.nature !== "volunteer").reduce((s, l) => s + l.hours, 0);
        const benevoles = lignes.filter((l) => l.nature === "volunteer").reduce((s, l) => s + l.hours, 0);
        const km = lignes.reduce((s, l) => s + l.kilometers, 0);
        const nomMois = jour(`${cle}-01`, { month: "long", year: "numeric" });
        return (
          <section key={cle} aria-labelledby={`mois-${cle}`} className={`${carte} flex min-w-0 flex-col p-2`} data-testid="mes-heures-mois">
            <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1 px-3 pb-1 pt-2">
              <h3 id={`mois-${cle}`} className="m-0 text-base font-bold text-loam-900 first-letter:uppercase">
                {nomMois} <span className="text-sm font-normal text-loam-600">· {lignes.length} ligne{lignes.length > 1 ? "s" : ""}</span>
              </h3>
              <p className="m-0 text-sm text-loam-700" data-testid="mes-heures-sous-total">
                <span className="font-bold text-brand-700">{heures(facturables)} facturables</span>
                {" · "}
                <span className="font-bold text-humus-700">{heures(benevoles)} bénévoles</span>
                {km > 0 && ` · ${km} km`}
              </p>
            </div>
            <ul className="m-0 flex list-none flex-col p-0">
              {lignes.map((l) => (
                <Ligne key={l.id} l={l} />
              ))}
            </ul>
          </section>
        );
      })}
    </section>
  );
}

function Ligne({ l }: { l: TimesheetEntry }) {
  const n = NATURES[l.nature];
  const date = dateCourte(l.worked_on);
  return (
    <li className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1 border-t border-loam-900/5 px-3 py-2" data-testid="mes-heures-ligne">
      <div className="flex min-w-0 flex-1 basis-52 flex-col">
        <span className="text-sm text-loam-600">
          {date}
          {l.project && <> · <span className="font-bold text-loam-900 [overflow-wrap:anywhere]">{l.project.name}</span></>}
        </span>
        {l.description && <span className="text-[15px] text-loam-800 [overflow-wrap:anywhere]">{l.description}</span>}
      </div>
      <span className={`rounded-md px-1.5 text-xs font-bold leading-5 ${n.teinte}`}>{n.libelle}</span>
      {l.kilometers > 0 && (
        <span className="text-sm text-loam-700">
          {l.kilometers} km{l.kilometers_locked && <span className="text-loam-600"> (déjà remboursés dans une note de frais)</span>}
        </span>
      )}
      <span className="min-w-14 text-right text-base font-bold tabular-nums text-loam-900">{heures(l.hours)}</span>
      <a
        href={l.edit_url}
        aria-label={`Modifier la ligne du ${date}${l.project ? `, ${l.project.name}` : ""}`}
        className={`inline-flex min-h-11 items-center rounded-full px-3 text-sm font-bold text-brand-700 ring-1 ring-inset ring-loam-900/15 no-underline hover:bg-loam-900/5 ${focus}`}
      >
        Modifier
      </a>
    </li>
  );
}
