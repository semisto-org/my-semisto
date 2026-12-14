import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import {
  natureEnChamps,
  useCreateTimesheet,
  useMyTimesheets,
  useTimesheetForm,
  useTrashTimesheet,
  useUpdateTimesheet,
  type MyTimesheets,
  type Nature,
  type Preset,
  type TimesheetEntry,
  type TimesheetFields,
  type TimesheetForm,
} from "../api/myTimesheets";
import { useAnnouncer } from "../lib/announce";
import { ConfirmationEnLigne } from "../ui/ConfirmationEnLigne";
import { heures, RatioHeures } from "../ui/RatioHeures";
import { useFocusALArrivee } from "./projet/annonceDArrivee";

// « Mes heures » (v2), d'après la v1 `/my/timesheets` (#747) : la plage (un
// preset ou deux dates, dans l'adresse), le résumé par projet, la part facturée,
// puis mes lignes regroupées par mois avec leur sous-total. Comme en v1, une
// ligne se corrige sur place (`Timesheet#corriger` : le verrou des kilomètres
// remboursés vaut aussi ici) et part à la corbeille si le serveur l'accepte ;
// « Nouveau timesheet » est le panneau v1 de la barre du bas (Semos par défaut).

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold ${focus}`;
const primaire = `${bouton} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`;
const secondaire = `${bouton} bg-white text-prune ring-1 ring-inset ring-encre/15 hover:bg-survol-liste`;
const petit = `inline-flex min-h-11 min-w-11 items-center justify-center rounded-full px-3 text-sm font-bold ring-1 ring-inset ring-encre/15 no-underline hover:bg-survol-liste ${focus}`;
const saisie = `min-h-11 w-full min-w-0 rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const etiquette = "text-sm font-bold text-encre";

const PRESETS: [Preset, string][] = [
  ["month", "Ce mois-ci"],
  ["quarter", "Ce trimestre"],
  ["year", "Cette année"],
  ["all", "Tout"],
];

const NATURES: Record<Nature, { libelle: string; teinte: string }> = {
  billable: { libelle: "Facturable", teinte: "bg-tuile-lavande text-prune" },
  beyond_package: { libelle: "Facturable · hors forfait", teinte: "bg-tuile-lavande text-prune ring-1 ring-inset ring-prune/40" },
  volunteer: { libelle: "Bénévole", teinte: "bg-tuile-ble text-ton-attention" },
};

const HORS_FORFAIT_AIDE = "Il s'agit d'heures que je ne facturerai pas car tout le forfait est épuisé.";
const KM_VERROU = "Déjà remboursés dans une note de frais : ils ne peuvent plus être modifiés.";

const jour = (iso: string, options: Intl.DateTimeFormatOptions) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", options);
const dateCourte = (iso: string) => jour(iso, { day: "numeric", month: "long", year: "numeric" });
// La virgule est la décimale qu'on tape en Belgique : « 1,5 » vaut 1.5 (comme la v1).
const nombre = (brut: string) => brut.trim().replace(",", ".");

// Une erreur posée SUR un champ : aria-invalid, aria-describedby, le focus sur
// le champ et un message `role=alert` sous lui, redit à chaque nouvel essai
// (`n` en clé). Le focus suit un compteur, jamais l'état seul.
type Erreur = { champ: string; texte: string; n: number } | null;
function useErreurChamp() {
  const [erreur, setErreur] = useState<Erreur>(null);
  const tour = erreur?.n;
  useEffect(() => {
    if (tour !== undefined && erreur) document.getElementById(erreur.champ)?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tour]);
  return {
    erreur,
    poser: (champ: string, texte: string) => setErreur((e) => ({ champ, texte, n: (e?.n ?? 0) + 1 })),
    effacer: () => setErreur(null),
    decrit: (champ: string, autres?: string) => {
      const fautif = erreur?.champ === champ;
      const ids = [fautif ? `${champ}-erreur` : null, autres].filter(Boolean).join(" ");
      return { "aria-invalid": fautif || undefined, "aria-describedby": ids || undefined };
    },
    message: (champ: string) =>
      erreur?.champ === champ ? (
        <p key={erreur.n} id={`${champ}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur.texte}
        </p>
      ) : null,
  };
}

// Ce que le serveur refuse, rendu au champ qu'il nomme (`error.fields`), ou à
// un champ choisi pour les refus du projet.
function refusDuServeur(e: unknown, champs: Partial<Record<string, string>>, projet?: string): { champ: string | null; texte: string } {
  if (e instanceof ApiError) {
    const err = (e.details as { error?: { messages?: string[]; fields?: string[] } }).error;
    if (e.code === "time_tracking_disabled") return { champ: projet ?? null, texte: "Le suivi du temps est désactivé pour ce projet." };
    if (e.code === "project_archived") return { champ: projet ?? null, texte: "Ce projet est archivé : on n'y pointe plus d'heures." };
    if (e.code === "invalid") {
      const champ = (err?.fields ?? []).map((f) => champs[f]).find(Boolean) ?? null;
      return { champ, texte: err?.messages?.join(" ") || "Ces heures n'ont pas pu être enregistrées." };
    }
    if (e.status === 404) return { champ: null, texte: "Cette ligne n'existe plus." };
  }
  return { champ: null, texte: "Ces heures n'ont pas pu être enregistrées. Réessaie dans un instant." };
}

export function MesHeures() {
  const [params] = useSearchParams();
  const range = { preset: params.get("preset") ?? undefined, from: params.get("from") ?? undefined, to: params.get("to") ?? undefined };
  const requete = useMyTimesheets(range);
  const h1 = useRef<HTMLHeadingElement>(null);
  const ouvrir = useRef<HTMLButtonElement>(null);
  useFocusALArrivee(requete.data ? "mes-heures" : null, h1);
  const d = requete.data;
  // `?projet=` (le bouton « Saisir du temps » du Reporting d'un projet) ouvre « Nouveau timesheet »
  // déjà réglé sur ce projet.
  const projetDemande = Number(params.get("projet"));
  const projetInitial = Number.isInteger(projetDemande) && projetDemande > 0 ? projetDemande : null;
  // `?nouveau=1` (« Noter des heures » of the My Bar) opens it too, on no project.
  const [nouveau, setNouveau] = useState(projetInitial !== null || params.get("nouveau") === "1");
  // Asked again while already here: the address changes, the form opens.
  const demandeNouveau = params.get("nouveau") === "1";
  useEffect(() => {
    if (demandeNouveau) setNouveau(true);
  }, [demandeNouveau]);
  // Une seule annonce pour la page : enregistré, modifié, supprimé.
  // `useAnnouncer` vide puis remplit la région : un deuxième « enregistré »
  // identique au premier est lu à nouveau.
  const [annonce, setAnnonce] = useAnnouncer();

  return (
    <div className="flex min-w-0 max-w-4xl flex-col gap-5 pb-10">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Mes heures
        </h1>
        <div className="flex flex-wrap gap-2">
          <button ref={ouvrir} type="button" aria-expanded={nouveau} aria-controls="nouveau-timesheet" onClick={() => setNouveau((o) => !o)} className={primaire}>
            Nouveau timesheet
          </button>
          {d && d.entries.length > 0 && (
            <a href={d.csv_url} className={secondaire} data-testid="mes-heures-csv">
              Exporter en CSV
            </a>
          )}
        </div>
      </div>
      <p role="status" className="sr-only" data-testid="mes-heures-annonce">
        {annonce}
      </p>

      {nouveau && (
        <NouveauTimesheet
          projetInitial={projetInitial}
          annoncer={setAnnonce}
          fermer={() => {
            setNouveau(false);
            ouvrir.current?.focus();
          }}
        />
      )}

      {requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes heures.</p>
          <button type="button" onClick={() => void requete.refetch()} className={primaire}>
            Réessayer
          </button>
        </div>
      ) : (
        <>
          <Plage d={d} enCours={requete.isFetching} />
          {d.by_project.length > 0 && <ParProjet d={d} />}
          <RatioHeures r={d.ratio} titre="Facturé vs bénévole" intro={`Du ${dateCourte(d.from)} au ${dateCourte(d.to)}.`} testId="mes-heures-ratio" />
          <Detail entries={d.entries} annoncer={setAnnonce} repli={h1} />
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
  const erreurs = useErreurChamp();
  const id = useId();
  const idDu = `${id}-du`;
  const idAu = `${id}-au`;
  // Une autre plage arrive (un preset) : les champs la reflètent.
  useEffect(() => {
    setDu(d.from);
    setAu(d.to);
  }, [d.from, d.to]);
  const illisible = (champ: string) => (document.getElementById(champ) as HTMLInputElement | null)?.validity.badInput === true;

  const afficher = (e: FormEvent) => {
    e.preventDefault();
    if (illisible(idDu) || !du) return erreurs.poser(idDu, "Choisis le premier jour de la plage.");
    if (illisible(idAu) || !au) return erreurs.poser(idAu, "Choisis le dernier jour de la plage.");
    if (au < du) return erreurs.poser(idAu, "Le dernier jour ne peut pas précéder le premier.");
    erreurs.effacer();
    setParams({ from: du, to: au });
  };
  const champ = (cle: string, libelle: string, valeur: string, changer: (v: string) => void) => (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={cle} className={etiquette}>
        {libelle}
      </label>
      <input
        id={cle}
        type="date"
        value={valeur}
        onChange={(e) => (changer(e.target.value), erreurs.erreur?.champ === cle && erreurs.effacer())}
        {...erreurs.decrit(cle)}
        className={`${saisie} w-auto`}
        data-testid={`mes-heures-${cle === idDu ? "du" : "au"}`}
      />
      {erreurs.message(cle)}
    </div>
  );

  return (
    <div className="flex min-w-0 flex-col gap-3">
      <nav aria-label="Période" className="flex flex-wrap gap-2">
        {PRESETS.map(([cle, libelle]) => (
          <Link
            key={cle}
            to={`?preset=${cle}`}
            aria-current={d.preset === cle ? "page" : undefined}
            className={`${bouton} no-underline ${d.preset === cle ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"}`}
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
      <p role="status" className="m-0 text-sm text-texte-discret" data-testid="mes-heures-etat">
        {enCours ? "Chargement…" : `${d.entries.length} ligne${d.entries.length > 1 ? "s" : ""} du ${dateCourte(d.from)} au ${dateCourte(d.to)}`}
      </p>
    </div>
  );
}

// Par projet, le plus chargé d'abord : combien, dont combien dans le forfait,
// hors forfait et bénévole. Le Reporting du projet, seulement là où il s'ouvre.
// À partir de deux projets, le total en pied (sous un seul, il recopierait la ligne).
function ParProjet({ d }: { d: MyTimesheets }) {
  const max = Math.max(...d.by_project.map((p) => p.hours), 0);
  const volumes = (dans: number, hors: number, benevole: number) => (
    <dl className="m-0 grid grid-cols-1 gap-1 text-sm min-[380px]:grid-cols-3">
      <div>
        <dt className="text-texte-discret">Dans le forfait</dt>
        <dd className="m-0 font-bold text-prune">{heures(dans)}</dd>
      </div>
      <div>
        <dt className="text-texte-discret">Hors forfait</dt>
        <dd className="m-0 font-bold text-prune">{heures(hors)}</dd>
      </div>
      <div>
        <dt className="text-texte-discret">Bénévole</dt>
        <dd className="m-0 font-bold text-encre-douce">{heures(benevole)}</dd>
      </div>
    </dl>
  );
  return (
    <section aria-labelledby="mes-heures-par-projet" className={`${carte} flex min-w-0 flex-col gap-3 p-5 sm:p-6`}>
      <h2 id="mes-heures-par-projet" className="m-0 text-lg font-black text-encre">
        Par projet
      </h2>
      <ul className="m-0 flex list-none flex-col gap-4 p-0">
        {d.by_project.map((p) => (
          <li key={p.project_id} className="flex min-w-0 flex-col gap-2 border-b border-encre/5 pb-4 last:border-0 last:pb-0" data-testid="mes-heures-projet">
            <div className="flex min-w-0 flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
              <h3 className="m-0 min-w-0 text-base font-bold text-encre [overflow-wrap:anywhere]">{p.name}</h3>
              <span className="text-lg font-black text-encre">{heures(p.hours)}</span>
            </div>
            <div className="w-full max-w-56" aria-hidden="true">
              <div className="flex h-1.5 overflow-hidden rounded-full bg-encre/10" style={{ width: `${max > 0 ? (p.hours / max) * 100 : 0}%` }}>
                {(
                  [
                    [p.within_package_hours, "bg-encre"],
                    [p.beyond_package_hours, "bg-data-recettes"],
                    [p.volunteer_hours, "bg-data-depenses"],
                  ] as const
                ).map(([h, teinte]) => (h > 0 && p.hours > 0 ? <span key={teinte} className={`block ${teinte}`} style={{ width: `${(h / p.hours) * 100}%` }} /> : null))}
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
            <span className="text-lg font-black text-encre">{heures(d.ratio.total_hours)}</span>
          </div>
          {volumes(d.ratio.within_package_hours, d.ratio.beyond_package_hours, d.ratio.volunteer_hours)}
        </div>
      )}
    </section>
  );
}

// Mes lignes, par mois, de la plus récente à la plus ancienne, avec le
// sous-total du mois (facturable, bénévole, kilomètres, même à 0 comme en v1).
function Detail({ entries, annoncer, repli }: { entries: TimesheetEntry[]; annoncer: (t: string) => void; repli: React.RefObject<HTMLElement | null> }) {
  // Après une correction ou une suppression, le focus va au bouton nommé par son
  // id : tout de suite (le formulaire qui l'avait disparaît), puis une fois la
  // liste relue, parce qu'une date déplace la ligne d'un mois à l'autre et que
  // le bouton est alors un autre élément. Sans bouton, le titre de la page.
  const [cible, setCible] = useState<{ id: string; avant: TimesheetEntry[] } | null>(null);
  useEffect(() => {
    if (!cible || entries === cible.avant) return;
    setCible(null);
    const el = document.getElementById(cible.id);
    if (el) el.focus();
    else repli.current?.focus();
  }, [cible, entries, repli]);
  const viser = (id: string) => {
    document.getElementById(id)?.focus();
    setCible({ id, avant: entries });
  };

  if (entries.length === 0) {
    return (
      <p className={`${carte} m-0 p-5 text-encre-douce`} data-testid="mes-heures-vide">
        Aucun temps enregistré sur cette période.
      </p>
    );
  }
  const mois = new Map<string, TimesheetEntry[]>();
  for (const e of entries) mois.set(e.worked_on.slice(0, 7), [...(mois.get(e.worked_on.slice(0, 7)) ?? []), e]);
  return (
    <section aria-labelledby="mes-heures-detail" className="flex min-w-0 flex-col gap-4">
      <h2 id="mes-heures-detail" className="m-0 text-lg font-black text-encre">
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
              <h3 id={`mois-${cle}`} className="m-0 text-base font-bold text-encre first-letter:uppercase">
                {nomMois} <span className="text-sm font-normal text-texte-discret">· {lignes.length} ligne{lignes.length > 1 ? "s" : ""}</span>
              </h3>
              <p className="m-0 text-sm text-encre-douce" data-testid="mes-heures-sous-total">
                <span className="font-bold text-prune">{heures(facturables)} facturables</span>
                {" · "}
                <span className="font-bold text-ton-attention">{heures(benevoles)} bénévoles</span>
                {` · ${km} km`}
              </p>
            </div>
            <ul className="m-0 flex list-none flex-col p-0">
              {lignes.map((l) => {
                const i = entries.indexOf(l);
                const voisin = entries[i + 1] ?? entries[i - 1];
                return (
                  <Ligne
                    key={l.id}
                    l={l}
                    annoncer={annoncer}
                    apresCorrection={() => viser(`modifier-${l.id}`)}
                    apresSuppression={() => viser(voisin ? `modifier-${voisin.id}` : "")}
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

function Ligne({
  l,
  annoncer,
  apresCorrection,
  apresSuppression,
}: {
  l: TimesheetEntry;
  annoncer: (t: string) => void;
  apresCorrection: () => void;
  apresSuppression: () => void;
}) {
  const n = NATURES[l.nature];
  const date = dateCourte(l.worked_on);
  const nom = `la ligne du ${date}${l.project ? `, ${l.project.name}` : ""}`;
  const [mode, setMode] = useState<"lire" | "modifier" | "supprimer">("lire");
  const modifier = useRef<HTMLButtonElement>(null);
  const supprimer = useRef<HTMLButtonElement>(null);
  const jeter = useTrashTimesheet();
  const [refus, setRefus] = useState<{ texte: string; n: number } | null>(null);

  const confirmer = () =>
    jeter.mutate(l.id, {
      onSuccess: () => {
        annoncer(`Ligne du ${date} supprimée.`);
        apresSuppression();
      },
      onError: (e) => {
        if (e instanceof ApiError && e.status === 404) {
          annoncer(`La ligne du ${date} n'existait plus.`);
          return apresSuppression();
        }
        setMode("lire");
        setRefus((r) => ({
          texte:
            e instanceof ApiError && e.code === "not_trashable"
              ? "Ces heures sont reprises dans une note de frais : elles ne peuvent plus être supprimées."
              : "Ces heures n'ont pas pu être supprimées. Réessaie dans un instant.",
          n: (r?.n ?? 0) + 1,
        }));
        supprimer.current?.focus();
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
        <span className={`rounded-md px-1.5 text-xs font-bold leading-5 ${n.teinte}`}>{n.libelle}</span>
        {l.kilometers > 0 && (
          <span className="text-sm text-encre-douce">
            {l.kilometers} km{l.kilometers_locked && <span className="text-texte-discret"> (déjà remboursés dans une note de frais)</span>}
          </span>
        )}
        <span className="min-w-14 text-right text-base font-bold tabular-nums text-encre">{heures(l.hours)}</span>
        <span className="flex gap-2">
          <button
            ref={modifier}
            id={`modifier-${l.id}`}
            type="button"
            aria-expanded={mode === "modifier"}
            aria-label={`Modifier ${nom}`}
            onClick={() => setMode((m) => (m === "modifier" ? "lire" : "modifier"))}
            className={`${petit} text-prune`}
          >
            Modifier
          </button>
          {l.trashable && (
            <button
              ref={supprimer}
              type="button"
              aria-expanded={mode === "supprimer"}
              aria-label={`Supprimer ${nom}`}
              onClick={() => setMode((m) => (m === "supprimer" ? "lire" : "supprimer"))}
              className={`${petit} text-encre-douce`}
            >
              Supprimer
            </button>
          )}
        </span>
      </div>
      {refus && mode === "lire" && (
        <p key={refus.n} role="alert" className="m-0 text-sm font-bold text-alerte">
          {refus.texte}
        </p>
      )}
      {mode === "supprimer" && (
        <ConfirmationEnLigne
          texte={`Supprimer ces heures (${heures(l.hours)}, ${date}) ?`}
          libelle="Supprimer"
          danger
          envoi={jeter.isPending}
          nommeeParLaQuestion
          onConfirmer={confirmer}
          onAnnuler={() => {
            setMode("lire");
            supprimer.current?.focus();
          }}
        />
      )}
      {mode === "modifier" && (
        <Correction
          l={l}
          fermer={() => {
            setMode("lire");
            modifier.current?.focus();
          }}
          corrige={() => {
            setMode("lire");
            setRefus(null);
            annoncer(`Ligne du ${date} modifiée.`);
            apresCorrection();
          }}
        />
      )}
    </li>
  );
}

// La correction d'une ligne : les champs que la v1 édite sur place (date, note,
// heures, nature, kilomètres). Le projet ne bouge pas d'ici (geste d'admin,
// #1647) ; la phase et le reste vivent dans l'écran complet de la v1.
function Correction({ l, fermer, corrige }: { l: TimesheetEntry; fermer: () => void; corrige: () => void }) {
  const id = useId();
  const ids = { worked_on: `${id}-date`, description: `${id}-note`, hours: `${id}-heures`, nature: `${id}-nature`, kilometers: `${id}-km` };
  const [v, setV] = useState({ worked_on: l.worked_on, description: l.description ?? "", hours: String(l.hours).replace(".", ","), nature: l.nature, kilometers: String(l.kilometers) });
  const erreurs = useErreurChamp();
  const corriger = useUpdateTimesheet();
  const [general, setGeneral] = useState<{ texte: string; n: number } | null>(null);
  const premier = useRef<HTMLInputElement>(null);
  useEffect(() => premier.current?.focus(), []);
  const changer = (cle: keyof typeof v, valeur: string) => {
    setV((x) => ({ ...x, [cle]: valeur }));
    if (erreurs.erreur?.champ === ids[cle]) erreurs.effacer();
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (corriger.isPending) return;
    if (!v.worked_on) return erreurs.poser(ids.worked_on, "Choisis le jour de ces heures.");
    const h = Number(nombre(v.hours));
    if (!v.hours.trim() || !Number.isFinite(h) || h <= 0) return erreurs.poser(ids.hours, "Indique un nombre d'heures supérieur à 0 (ex. 1,5).");
    if (!l.kilometers_locked && !/^\d*$/.test(v.kilometers.trim())) return erreurs.poser(ids.kilometers, "Indique un nombre entier de kilomètres (ou laisse vide).");
    erreurs.effacer();
    // Seul ce qui a changé part : un PATCH ne réécrit que ce qu'il porte.
    const champs: TimesheetFields = {};
    if (v.worked_on !== l.worked_on) champs.worked_on = v.worked_on;
    if (v.description.trim() !== (l.description ?? "")) champs.description = v.description.trim();
    if (h !== l.hours) champs.hours = nombre(v.hours);
    if (v.nature !== l.nature) Object.assign(champs, natureEnChamps(v.nature));
    if (!l.kilometers_locked && Number(v.kilometers.trim() || 0) !== l.kilometers) champs.kilometers = v.kilometers.trim() || "0";
    // Rien n'a changé : on referme, sans rien écrire ni annoncer.
    if (Object.keys(champs).length === 0) return fermer();
    corriger.mutate(
      { id: l.id, champs },
      {
        onSuccess: corrige,
        onError: (err) => {
          const r = refusDuServeur(err, { worked_on: ids.worked_on, hours: ids.hours, kilometers: ids.kilometers, description: ids.description, billable: ids.nature, beyond_package: ids.nature });
          if (r.champ) erreurs.poser(r.champ, r.texte);
          else setGeneral((g) => ({ texte: r.texte, n: (g?.n ?? 0) + 1 }));
        },
      },
    );
  };

  const champ = (cle: keyof typeof ids, libelle: string, input: ReactNode, large = false) => (
    <div className={`flex min-w-0 flex-col gap-1 ${large ? "sm:col-span-2" : ""}`}>
      <label htmlFor={ids[cle]} className={etiquette}>
        {libelle}
      </label>
      {input}
      {erreurs.message(ids[cle])}
    </div>
  );

  return (
    <form
      onSubmit={envoyer}
      noValidate
      // Échap referme la correction sans rien écrire, le focus revient à « Modifier ».
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          fermer();
        }
      }}
      aria-label={`Modifier la ligne du ${dateCourte(l.worked_on)}`} className="grid min-w-0 gap-3 rounded-xl bg-fond-vide p-3 sm:grid-cols-2" data-testid="mes-heures-correction">
      {champ("worked_on", "Date", <input ref={premier} id={ids.worked_on} type="date" value={v.worked_on} onChange={(e) => changer("worked_on", e.target.value)} {...erreurs.decrit(ids.worked_on)} className={saisie} />)}
      {champ("hours", "Heures", <input id={ids.hours} type="text" inputMode="decimal" autoComplete="off" value={v.hours} onChange={(e) => changer("hours", e.target.value)} {...erreurs.decrit(ids.hours)} className={saisie} />)}
      {champ(
        "nature",
        "Nature",
        <select id={ids.nature} value={v.nature} onChange={(e) => changer("nature", e.target.value)} {...erreurs.decrit(ids.nature)} className={saisie}>
          {(Object.keys(NATURES) as Nature[]).map((cle) => (
            <option key={cle} value={cle}>
              {NATURES[cle].libelle}
            </option>
          ))}
        </select>,
      )}
      {champ(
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
            onChange={(e) => changer("kilometers", e.target.value)}
            {...erreurs.decrit(ids.kilometers, l.kilometers_locked ? `${ids.kilometers}-verrou` : undefined)}
            className={`${saisie} read-only:bg-fond-vide read-only:text-encre-douce`}
          />
          {l.kilometers_locked && (
            <p id={`${ids.kilometers}-verrou`} className="m-0 text-sm text-texte-discret">
              {KM_VERROU}
            </p>
          )}
        </>,
      )}
      {champ("description", "Notes ou phase", <input id={ids.description} type="text" value={v.description} onChange={(e) => changer("description", e.target.value)} {...erreurs.decrit(ids.description)} className={saisie} />, true)}
      {general && (
        <p key={general.n} role="alert" className="m-0 text-sm font-bold text-alerte sm:col-span-2">
          {general.texte}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
        <button type="submit" aria-disabled={corriger.isPending || undefined} className={primaire}>
          {corriger.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={fermer} className={secondaire}>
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
function NouveauTimesheet({ annoncer, fermer, projetInitial }: { annoncer: (t: string) => void; fermer: () => void; projetInitial: number | null }) {
  const formulaire = useTimesheetForm(true);
  const f = formulaire.data;
  return (
    <section id="nouveau-timesheet" aria-labelledby="nouveau-timesheet-titre" className={`${carte} flex min-w-0 flex-col gap-4 p-5 sm:p-6`} data-testid="nouveau-timesheet">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 id="nouveau-timesheet-titre" className="m-0 text-lg font-black text-encre">
          Nouveau timesheet
        </h2>
        <button type="button" onClick={fermer} className={secondaire}>
          Fermer
        </button>
      </div>
      {formulaire.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : !f ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void formulaire.refetch()} className={primaire}>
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
                    <span className="font-bold tabular-nums">{heures(t.hours)}</span>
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
            <Saisie f={f} annoncer={annoncer} projetInitial={projetInitial} />
          )}
        </>
      )}
    </section>
  );
}

function Saisie({ f, annoncer, projetInitial }: { f: TimesheetForm; annoncer: (t: string) => void; projetInitial: number | null }) {
  const id = useId();
  const ids = { worked_on: `${id}-date`, project: `${id}-projet`, hours: `${id}-heures`, kilometers: `${id}-km`, description: `${id}-note`, nature: `${id}-nature` };
  const vide = { hours: "", kilometers: "", description: "", facturable: false, horsForfait: false };
  const [worked, setWorked] = useState(f.today);
  // Un projet demandé dans l'adresse n'est retenu que s'il a le suivi du temps activé ici (il est dans la liste).
  const projetDemandeConnu = projetInitial !== null && f.groups.some((g) => g.projects.some((p) => p.id === projetInitial));
  const projetIntrouvable = projetInitial !== null && !projetDemandeConnu;
  const [projet, setProjet] = useState(() => (projetDemandeConnu ? String(projetInitial) : ""));
  const [filtre, setFiltre] = useState("");
  const [v, setV] = useState(vide);
  const erreurs = useErreurChamp();
  const creer = useCreateTimesheet();
  const [general, setGeneral] = useState<{ texte: string; n: number } | null>(null);
  const premier = useRef<HTMLInputElement>(null);
  useEffect(() => premier.current?.focus(), []);

  // La liste des projets se filtre en tapant, sans accents ; le projet choisi
  // reste toujours dans la liste (un filtre ne désélectionne pas).
  const plat = (t: string) => t.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();
  const groupes = f.groups
    .map((g) => ({ ...g, projects: g.projects.filter((p) => String(p.id) === projet || plat(p.name).includes(plat(filtre.trim()))) }))
    .filter((g) => g.projects.length > 0);
  const total = f.groups.reduce((s, g) => s + g.projects.length, 0);
  const montres = groupes.reduce((s, g) => s + g.projects.length, 0);
  const effacer = (champ: string) => erreurs.erreur?.champ === champ && erreurs.effacer();

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    if (!worked) return erreurs.poser(ids.worked_on, "Choisis le jour de ces heures.");
    if (!projet) return erreurs.poser(ids.project, "Choisis un projet avant d'enregistrer.");
    const h = Number(nombre(v.hours));
    if (!v.hours.trim() || !Number.isFinite(h) || h <= 0) return erreurs.poser(ids.hours, "Indique un nombre d'heures supérieur à 0 (ex. 1,5).");
    if (!/^\d*$/.test(v.kilometers.trim())) return erreurs.poser(ids.kilometers, "Indique un nombre entier de kilomètres (ou laisse vide).");
    erreurs.effacer();
    creer.mutate(
      {
        project_id: Number(projet),
        worked_on: worked,
        hours: nombre(v.hours),
        kilometers: v.kilometers.trim() || "0",
        description: v.description.trim(),
        billable: v.facturable,
        // La case ne veut rien dire sur du Semos : elle ne part que sur du facturable.
        beyond_package: v.facturable && v.horsForfait,
      },
      {
        onSuccess: () => {
          setGeneral(null);
          setV(vide);
          annoncer("Merci, ton timesheet est enregistré.");
          premier.current?.focus();
        },
        onError: (err) => {
          const r = refusDuServeur(err, { worked_on: ids.worked_on, hours: ids.hours, kilometers: ids.kilometers, description: ids.description, billable: ids.nature, beyond_package: ids.nature }, ids.project);
          if (r.champ) erreurs.poser(r.champ, r.texte);
          else setGeneral((g) => ({ texte: r.texte, n: (g?.n ?? 0) + 1 }));
        },
      },
    );
  };

  const libelle = (champ: string, texte: string) => (
    <label htmlFor={champ} className={etiquette}>
      {texte}
    </label>
  );

  return (
    <form onSubmit={envoyer} noValidate aria-labelledby="nouveau-timesheet-titre" className="grid min-w-0 gap-4 sm:grid-cols-3" data-testid="nouveau-timesheet-formulaire">
      <div className="flex min-w-0 flex-col gap-1">
        {libelle(ids.worked_on, "Date")}
        <input ref={premier} id={ids.worked_on} type="date" value={worked} onChange={(e) => (setWorked(e.target.value), effacer(ids.worked_on))} {...erreurs.decrit(ids.worked_on)} className={saisie} />
        {erreurs.message(ids.worked_on)}
      </div>
      <div className="flex min-w-0 flex-col gap-1">
        {libelle(ids.hours, "Heures")}
        <input id={ids.hours} type="text" inputMode="decimal" autoComplete="off" value={v.hours} onChange={(e) => (setV((x) => ({ ...x, hours: e.target.value })), effacer(ids.hours))} {...erreurs.decrit(ids.hours)} className={saisie} />
        {erreurs.message(ids.hours)}
      </div>
      <div className="flex min-w-0 flex-col gap-1">
        {libelle(ids.kilometers, "Kilomètres")}
        <input
          id={ids.kilometers}
          type="text"
          inputMode="numeric"
          autoComplete="off"
          placeholder="0"
          value={v.kilometers}
          onChange={(e) => (setV((x) => ({ ...x, kilometers: e.target.value })), effacer(ids.kilometers))}
          {...erreurs.decrit(ids.kilometers)}
          className={saisie}
        />
        {erreurs.message(ids.kilometers)}
      </div>

      {projetIntrouvable && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte sm:col-span-3" data-testid="nouveau-timesheet-projet-introuvable">
          Le projet demandé n'est pas dans ce hub, ou son suivi du temps n'est pas activé : choisis un projet dans la liste.
        </p>
      )}
      <div className="flex min-w-0 flex-col gap-1 sm:col-span-3">
        {libelle(`${ids.project}-filtre`, "Chercher un projet")}
        <input
          id={`${ids.project}-filtre`}
          type="search"
          autoComplete="off"
          value={filtre}
          onChange={(e) => setFiltre(e.target.value)}
          aria-describedby={`${ids.project}-compte`}
          className={saisie}
        />
        <p id={`${ids.project}-compte`} role="status" className="m-0 text-sm text-texte-discret">
          {filtre.trim() ? (montres === 0 ? "Aucun projet ne correspond." : `${montres} projet${montres > 1 ? "s" : ""} sur ${total}`) : ""}
        </p>
        <label htmlFor={ids.project} className={`${etiquette} mt-2`}>
          Projet
        </label>
        <select id={ids.project} value={projet} onChange={(e) => (setProjet(e.target.value), effacer(ids.project))} {...erreurs.decrit(ids.project)} className={saisie}>
          <option value="">Choisir un projet…</option>
          {groupes.map((g) => (
            <optgroup key={g.label} label={g.label}>
              {g.projects.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.name}
                </option>
              ))}
            </optgroup>
          ))}
        </select>
        {erreurs.message(ids.project)}
      </div>

      <div className="flex min-w-0 flex-col gap-1 sm:col-span-3">
        {libelle(ids.description, "Note")}
        <input
          id={ids.description}
          type="text"
          maxLength={f.note_max}
          placeholder="Note ou précisions (phase du projet, …)"
          value={v.description}
          onChange={(e) => (setV((x) => ({ ...x, description: e.target.value })), effacer(ids.description))}
          {...erreurs.decrit(ids.description)}
          className={saisie}
        />
        {erreurs.message(ids.description)}
      </div>

      {/* `aria-invalid` ne vaut rien sur un fieldset : il va sur les radios ;
          le groupe garde la description de l'erreur. */}
      <fieldset id={ids.nature} tabIndex={-1} aria-describedby={erreurs.decrit(ids.nature)["aria-describedby"]} className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0 sm:col-span-3">
        <legend className={`${etiquette} mb-1 p-0`}>Nature de la prestation</legend>
        <div className="flex flex-wrap gap-2">
          {(
            [
              [true, "Facturable"],
              [false, "Semos"],
            ] as const
          ).map(([valeur, texte]) => (
            <label key={texte} className="inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-full px-4 text-[15px] font-bold ring-1 ring-inset ring-encre/15 has-[:checked]:bg-encre has-[:checked]:text-white has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune">
              <input
                type="radio"
                name={`${id}-nature`}
                checked={v.facturable === valeur}
                aria-invalid={erreurs.decrit(ids.nature)["aria-invalid"]}
                onChange={() => (setV((x) => ({ ...x, facturable: valeur, horsForfait: valeur ? x.horsForfait : false })), effacer(ids.nature))}
                className="sr-only"
              />
              {texte}
            </label>
          ))}
        </div>
        {v.facturable && (
          <label className="flex min-h-11 items-start gap-2 text-[15px] text-encre">
            <input
              type="checkbox"
              checked={v.horsForfait}
              onChange={(e) => setV((x) => ({ ...x, horsForfait: e.target.checked }))}
              aria-describedby={`${id}-hors-forfait-aide`}
              className="mt-1 h-5 w-5 flex-none accent-prune"
            />
            <span>
              Heures hors forfait client
              <span id={`${id}-hors-forfait-aide`} className="block text-sm text-texte-discret">
                {HORS_FORFAIT_AIDE}
              </span>
            </span>
          </label>
        )}
        {erreurs.message(ids.nature)}
      </fieldset>

      {general && (
        <p key={general.n} role="alert" className="m-0 text-sm font-bold text-alerte sm:col-span-3">
          {general.texte}
        </p>
      )}
      <div className="sm:col-span-3">
        <button type="submit" aria-disabled={creer.isPending || undefined} className={`${primaire} w-full sm:w-auto`}>
          {creer.isPending ? "Enregistrement…" : "Enregistrer mon timesheet"}
        </button>
      </div>
    </form>
  );
}
