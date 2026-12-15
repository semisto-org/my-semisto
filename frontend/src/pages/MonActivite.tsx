import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import type { LienActivite } from "../api/projectActivity";
import { useMonActivite, type EntreeActivite, type JourMonActivite, type PersonneVisee } from "../api/myActivity";
import { Echec, echecInitial } from "../ui/Echec";
import { Breadcrumb } from "../ui/Navigation";
import { useFocusALArrivee } from "./projet/annonceDArrivee";

// « Mon activité » (v2), d'après la v1 `/my/activity` (#742) : ce que J'AI fait
// dans ce hub, jour par jour, du plus récent au plus ancien. Le silence entre
// deux journées est dit ; une fournée de créations liste ses éléments ; un
// commentaire montre son extrait. Le fil se filtre en tapant (titre de
// l'élément ou nom du projet), et « Voir plus » ramène la tranche suivante.
// Lecture seulement.
//
// Le même fil sert « Ce que X a fait récemment » (`/people/:id/activity`, la v1
// `/reports/activity?person_id=`) : ouvert depuis la fiche d'une personne, il
// montre ce qu'elle a fait dans les projets que TU peux voir, dans le hub où tu
// l'as croisée (`?hub=`).

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton ${focus}`;
const lienEntree = `flex min-h-11 min-w-0 flex-col justify-center rounded-lg px-2 py-1 no-underline hover:bg-survol-liste ${focus}`;

const ATTENTE_FILTRE = 300;

// Les libellés selon que le fil est le mien ou celui de quelqu'un d'autre.
function libelles(nom: string | null, jours?: number) {
  if (nom === null) {
    return {
      titre: "Mon activité",
      filtre: "Filtrer mon activité",
      quoi: "ton activité",
      aucun: (q: string) => `Rien dans ton activité ne correspond à « ${q} ».`,
      vide: "Rien encore : ce que tu feras dans les projets de ce hub s'inscrira ici, jour par jour.",
      section: "Mon activité, jour par jour",
      suite: "Impossible de charger la suite de ton activité.",
    };
  }
  return {
    titre: `Ce que ${nom} a fait récemment`,
    filtre: "Filtrer son activité",
    quoi: "cette activité",
    aucun: (q: string) => `Rien dans son activité ne correspond à « ${q} ».`,
    vide: `${nom} n'a rien fait ${jours ? `ces ${jours} derniers jours ` : ""}dans les projets de ce hub que tu peux voir.`,
    section: `Activité de ${nom}, jour par jour`,
    suite: "Impossible de charger la suite de cette activité.",
  };
}

// La période de la v1 (hub_people#show) : 7, 30 ou 90 jours, 30 par défaut.
export const PERIODES = [7, 30, 90] as const;
const PERIODE_PAR_DEFAUT = 30;

export function periodeDe(valeur: string | null): number {
  const n = Number(valeur);
  return (PERIODES as readonly number[]).includes(n) ? n : PERIODE_PAR_DEFAUT;
}

// `/people/:id/activity?hub=&days=` : l'activité d'une personne du hub.
export function ActiviteDeLaPersonne() {
  const id = Number(useParams().id);
  const [params] = useSearchParams();
  const hubId = Number(params.get("hub")) || null;
  const days = periodeDe(params.get("days"));
  return <MonActivite key={`${id}-${hubId}`} personne={{ id, hubId, days }} />;
}

export function MonActivite({ personne }: { personne?: PersonneVisee } = {}) {
  const [params, setParams] = useSearchParams();
  const q = params.get("q") ?? "";
  const [saisie, setSaisie] = useState(q);
  const requete = useMonActivite(q, personne);
  const h1 = useRef<HTMLHeadingElement>(null);
  const idFiltre = useId();
  useFocusALArrivee(requete.data && !personne?.enRapport ? "mon-activite" : null, h1);

  // Le filtre part quand on cesse de taper, et vit dans l'adresse (partageable,
  // rechargeable) ; le reste de l'adresse (le hub) est gardé.
  useEffect(() => {
    const cherche = saisie.trim();
    if (cherche === q) return;
    const t = window.setTimeout(
      () =>
        setParams(
          (avant) => {
            const apres = new URLSearchParams(avant);
            if (cherche) apres.set("q", cherche);
            else apres.delete("q");
            return apres;
          },
          { replace: true },
        ),
      ATTENTE_FILTRE,
    );
    return () => window.clearTimeout(t);
  }, [saisie, q, setParams]);

  const pages = requete.data?.pages ?? [];
  const jours = recoller(pages.flatMap((p) => p.jours));
  const entrees = jours.reduce((n, j) => n + j.entrees.length, 0);
  const qui = pages[0]?.person;
  // Tant que la personne n'est pas connue, le titre reste neutre.
  const l = libelles(!personne || qui?.me ? null : (qui?.display_name ?? "cette personne"), personne?.days);
  const titre = personne && !qui ? "Activité" : l.titre;

  return (
    <div className={`flex min-w-0 flex-col gap-5 ${personne?.enRapport ? "" : "max-w-3xl pb-10"}`}>
      {!personne?.enRapport && <Breadcrumb items={[{ libelle: titre }]} />}
      {personne?.enRapport ? (
        <h2 className="m-0 text-xl font-black text-encre [overflow-wrap:anywhere]">{titre}</h2>
      ) : (
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">
          {titre}
        </h1>
      )}
      {personne && qui && !qui.me && (
        <p className="m-0">
          <Link
            to={`/people/${qui.id}/tasks${personne.hubId ? `?hub=${personne.hubId}` : ""}`}
            className={`inline-flex min-h-11 items-center text-[15px] font-bold text-prune ${focus}`}
            data-testid="activite-personne-taches"
          >
            Voir les tâches de {qui.display_name}
          </Link>
        </p>
      )}
      {personne?.days && <Periode valeur={personne.days} />}
      <form role="search" onSubmit={(e) => e.preventDefault()} className="flex min-w-0 flex-col gap-1">
        <label htmlFor={idFiltre} className="text-sm font-bold text-encre">
          {l.filtre}
        </label>
        <input
          id={idFiltre}
          type="search"
          value={saisie}
          onChange={(e) => setSaisie(e.target.value)}
          placeholder="Un titre, un projet…"
          aria-describedby={`${idFiltre}-etat`}
          className={`min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
          data-testid="mon-activite-filtre"
        />
        <p id={`${idFiltre}-etat`} role="status" className="m-0 text-sm text-texte-discret empty:sr-only">
          {requete.isFetching && !requete.isFetchingNextPage ? "Chargement…" : q && requete.data ? `${entrees} ligne${entrees > 1 ? "s" : ""} pour « ${q} »` : ""}
        </p>
      </form>

      {echecInitial(requete) ? (
        <Echec quoi={l.quoi} requete={requete} testId="mon-activite-echec" />
      ) : requete.isPending ? null : jours.length === 0 && !requete.hasNextPage ? (
        <p className="m-0 rounded-2xl bg-white p-5 text-encre-douce ring-1 ring-inset ring-encre/10" data-testid="mon-activite-vide">
          {q ? l.aucun(q) : l.vide}
        </p>
      ) : (
        <Fil
          // Un autre filtre, un autre fil : un focus en attente de la tranche précédente ne le suit pas.
          key={`${q}-${personne?.days ?? ""}`}
          jours={jours}
          section={l.section}
          messageSuite={l.suite}
          suite={requete.hasNextPage}
          enCours={requete.isFetchingNextPage}
          echec={requete.isFetchNextPageError}
          voirPlus={() => requete.fetchNextPage().then((r) => (r.isFetchNextPageError ? null : recoller((r.data?.pages ?? []).flatMap((p) => p.jours)).length))}
        />
      )}
    </div>
  );
}

// Le choix de la période vit dans l'adresse (`?days=`), comme le filtre ;
// le serveur ne rend que les événements de la période.
function Periode({ valeur }: { valeur: number }) {
  const [, setParams] = useSearchParams();
  const choisir = (n: number) =>
    setParams(
      (avant) => {
        const apres = new URLSearchParams(avant);
        if (n === PERIODE_PAR_DEFAUT) apres.delete("days");
        else apres.set("days", String(n));
        return apres;
      },
      { replace: true },
    );
  return (
    <fieldset className="m-0 flex min-w-0 flex-wrap items-center gap-2 border-0 p-0" data-testid="activite-periode">
      <legend className="mb-1 p-0 text-sm font-bold text-encre">Période</legend>
      {PERIODES.map((n) => (
        <label
          key={n}
          className={`inline-flex min-h-11 cursor-pointer items-center rounded-full px-4 text-[15px] font-bold ring-1 ring-inset has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${
            n === valeur ? "bg-encre text-white ring-encre" : "bg-white text-encre ring-encre/20 hover:bg-survol-liste"
          }`}
        >
          <input type="radio" name="activite-periode" value={n} checked={n === valeur} onChange={() => choisir(n)} className="sr-only" />
          {n} jours
        </label>
      ))}
    </fieldset>
  );
}

// Une journée coupée par la frontière de tranche revient en « suite » : ses
// entrées rejoignent la journée déjà affichée, qui ne s'annonce qu'une fois.
function recoller(jours: JourMonActivite[]): JourMonActivite[] {
  const resultat: JourMonActivite[] = [];
  for (const jour of jours) {
    const precedent = resultat[resultat.length - 1];
    if (jour.suite && precedent && precedent.date === jour.date) {
      const vus = new Set(precedent.entrees.map((e) => e.id));
      resultat[resultat.length - 1] = { ...precedent, entrees: [...precedent.entrees, ...jour.entrees.filter((e) => !vus.has(e.id))] };
    } else {
      resultat.push(jour);
    }
  }
  return resultat;
}

function Fil({
  jours,
  section,
  messageSuite,
  suite,
  enCours,
  echec,
  voirPlus,
}: {
  jours: JourMonActivite[];
  section: string;
  messageSuite: string;
  suite: boolean;
  enCours: boolean;
  echec: boolean;
  voirPlus: () => Promise<number | null>; // le nombre de journées une fois la tranche arrivée, null en cas d'échec
}) {
  const liste = useRef<HTMLDivElement>(null);
  const boutonSuite = useRef<HTMLButtonElement>(null);
  // Chaque échec de « Voir plus » a sa clé : l'alerte est redite au deuxième.
  const [echecs, setEchecs] = useState(0);
  // Après « Voir plus », le focus va à la première journée arrivée (ou reste
  // sur la dernière si la tranche n'a fait que la prolonger).
  const [aFocaliser, setAFocaliser] = useState<{ rang: number; attendu: number; depuis: Element | null } | null>(null);
  useEffect(() => {
    if (aFocaliser === null || jours.length !== aFocaliser.attendu) return;
    // Seulement si personne n'a déplacé le focus entre-temps (le filtre, un lien) :
    // il est encore là où il était au clic, sur le bouton, ou perdu avec lui.
    const actif = document.activeElement;
    const intact = !actif || actif === document.body || !actif.isConnected || actif === boutonSuite.current || actif === aFocaliser.depuis;
    if (!intact) return setAFocaliser(null);
    const titres = liste.current?.querySelectorAll<HTMLElement>("h2[data-jour]");
    titres?.[Math.min(aFocaliser.rang, titres.length - 1)]?.focus();
    setAFocaliser(null);
  }, [aFocaliser, jours.length]);

  return (
    <section aria-label={section} className="flex min-w-0 flex-col gap-6">
      <div ref={liste} className="flex min-w-0 flex-col gap-6">
        {jours.map((j) => (
          <Jour key={j.date} jour={j} />
        ))}
      </div>
      {echec && !enCours && (
        <p key={echecs} role="alert" className="m-0 text-encre-douce">
          {messageSuite}
        </p>
      )}
      {suite && (
        <p className="m-0">
          <button
            ref={boutonSuite}
            type="button"
            aria-disabled={enCours}
            onClick={() => {
              if (enCours) return;
              const avant = jours.length;
              const depuis = document.activeElement;
              void voirPlus().then((attendu) => (attendu === null ? setEchecs((n) => n + 1) : setAFocaliser({ rang: avant, attendu, depuis })));
            }}
            className={`${bouton} bg-white text-prune ring-1 ring-inset ring-encre/15 aria-disabled:cursor-wait`}
            data-testid="mon-activite-voir-plus"
          >
            Voir plus
          </button>
        </p>
      )}
      <p role="status" className="sr-only">
        {enCours ? "Chargement de la suite…" : ""}
      </p>
    </section>
  );
}

const dateLongue = (iso: string) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { weekday: "long", day: "numeric", month: "long" });

function Jour({ jour }: { jour: JourMonActivite }) {
  const date = dateLongue(jour.date);
  return (
    <div className="flex min-w-0 flex-col gap-3" data-testid="mon-activite-jour">
      {jour.silence > 0 && (
        <p className="m-0 text-sm italic text-texte-discret">
          Aucune activité pendant {jour.silence} jour{jour.silence > 1 ? "s" : ""}
        </p>
      )}
      <h2
        data-jour
        tabIndex={-1}
        className={`m-0 w-fit rounded-full bg-encre-douce px-3 py-1 text-xs font-bold uppercase tracking-[0.1em] text-white ${focus}`}
      >
        {jour.aujourdhui ? `Aujourd'hui, ${date}` : date}
      </h2>
      <ul className="m-0 flex min-w-0 list-none flex-col gap-2 p-0">
        {jour.entrees.map((e) => (
          <li key={e.id} className="flex min-w-0 gap-2" data-testid="mon-activite-entree">
            <span aria-hidden="true" className="mt-3 flex h-5 w-5 flex-none items-center justify-center rounded-full bg-vert-action text-white">
              <Coche />
            </span>
            <Entree entree={e} />
          </li>
        ))}
      </ul>
    </div>
  );
}

function Coche() {
  return (
    <svg className="h-3 w-3" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="3.5" strokeLinecap="round" strokeLinejoin="round">
      <path d="m5 13 4 4L19 7" />
    </svg>
  );
}

function Lien({ lien, className, children }: { lien: LienActivite; className: string; children: ReactNode }) {
  return "app" in lien ? (
    <Link to={lien.app} className={className}>
      {children}
    </Link>
  ) : (
    <a href={lien.v1} className={className}>
      {children}
    </a>
  );
}

function Entree({ entree }: { entree: EntreeActivite }) {
  const corps = (
    <>
      <span className="text-[15px] text-encre [overflow-wrap:anywhere]">{entree.phrase}</span>
      <span className="text-sm text-texte-discret [overflow-wrap:anywhere]">{[entree.contexte, entree.heure].filter(Boolean).join(" · ")}</span>
    </>
  );
  return (
    <div className="flex min-w-0 flex-1 flex-col gap-1">
      {entree.lien ? (
        <Lien lien={entree.lien} className={lienEntree}>
          {corps}
        </Lien>
      ) : (
        <p className="m-0 flex min-h-11 min-w-0 flex-col justify-center px-2 py-1">{corps}</p>
      )}
      {entree.extrait && (
        <p className="m-0 ml-2 border-l-2 border-encre/14 pl-2 text-sm leading-snug text-texte-discret [overflow-wrap:anywhere]" data-testid="mon-activite-extrait">
          {entree.extrait}
        </p>
      )}
      {entree.elements.length > 0 && (
        <ul className="m-0 ml-2 flex list-none flex-col p-0" data-testid="mon-activite-fournee">
          {entree.elements.map((el) => {
            const contenu = (
              <span className="flex min-w-0 items-center gap-2">
                <span aria-hidden="true" className="flex h-4 w-4 flex-none items-center justify-center rounded border border-encre/30 text-ton-succes">
                  {el.coche && <Coche />}
                </span>
                <span className="text-sm text-encre [overflow-wrap:anywhere]">{el.titre}</span>
                {el.coche && <span className="sr-only">, faite</span>}
              </span>
            );
            return (
              <li key={el.id}>
                {el.lien ? (
                  <Lien lien={el.lien} className={`flex min-h-11 min-w-0 items-center rounded-lg px-2 no-underline hover:bg-survol-liste ${focus}`}>
                    {contenu}
                  </Lien>
                ) : (
                  <span className="flex min-h-11 items-center px-2">{contenu}</span>
                )}
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}
