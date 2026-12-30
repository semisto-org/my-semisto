import { createContext, useContext, useEffect, useId, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import {
  useCocher,
  useCocherRappel,
  useConfiees,
  useMaJournee,
  useOuvertes,
  useTerminees,
  type HubRef,
  type PoleDeLigne,
  type Rappel,
  type Tache,
} from "../api/myTasks";
import { useAccount, useSaveWeeklyTasksEmail } from "../api/account";
import { useAnnouncer } from "../lib/announce";
import { ecartEnJours, echeance, FUSEAU } from "../lib/dates";
import { completingClasses, useTaskCheckOff } from "../lib/taskCompletion";
import { ouvrirMessageGarde, ouvrirProjet, ouvrirRecording } from "../lib/v1";
import { Avatar } from "../ui/Avatar";
import { CLASSES_CHAMP, SearchInput, SegmentedControl } from "../ui/Champs";
import { Echec as EchecPartage, echecInitial } from "../ui/Echec";
import { Breadcrumb } from "../ui/Navigation";
import { PanneauRappel, PostItsDeRappels } from "./MesRappels";
import { GestesDeLigne, NouvelleTache } from "./MesTachesGestes";

// « Mes tâches » v2, d'après la maquette du canevas. Tous hubs fusionnés :
// chaque ligne porte son hub quand on en a plusieurs. Quatre vues :
//   • Ma journée : en retard, aujourd'hui, puis ce que j'ai étoilé ;
//   • Toutes : par échéance ;
//   • Assignées par moi : par personne ;
//   • Terminées : les plus récentes.
// « Toutes » se groupe par échéance (la maquette) ou par projet puis liste, avec la
// pastille du pôle (le groupement de la v1) : `?group=projet`.
// Les rappels sont des post-it en haut de « Ma journée » et « Toutes », qui
// s'ouvrent dans un tiroir avec leurs détails (MesRappels.tsx).
// Cocher et étoiler passent par les gestes de la spine (api/myTasks.ts). Les
// gestes de la popup v1 (création rapide, déplacer, archiver) sont dans
// MesTachesGestes.tsx.

// Ce qui vient de se passer, lu par les lecteurs d'écran (une seule zone par page).
const Annonce = createContext<(message: string) => void>(() => {});
// Ouvrir un rappel dans son tiroir (le post-it, ou sa ligne dans « Terminées »).
const OuvrirRappel = createContext<(r: Rappel) => void>(() => {});

type Vue = "jour" | "toutes" | "confiees" | "terminees";
const VUES: { id: Vue; label: string }[] = [
  { id: "jour", label: "Ma journée" },
  { id: "toutes", label: "Toutes" },
  { id: "confiees", label: "Assignées par moi" },
  { id: "terminees", label: "Terminées" },
];

type Ligne = { kind: "tache"; t: Tache } | { kind: "rappel"; r: Rappel };
const titreDe = (l: Ligne) => (l.kind === "tache" ? l.t.title : l.r.title);
const echeanceDe = (l: Ligne) => (l.kind === "tache" ? l.t.due_on : l.r.due_on);
const hubDe = (l: Ligne) => (l.kind === "tache" ? l.t.hub_id : l.r.hub_id);
const cle = (l: Ligne) => (l.kind === "tache" ? `t${l.t.id}` : `r${l.r.id}`);

// Styles from the « Mes tâches » mockup (DESIGN.md). « Ma journée » sits on the warm card, the other groups on white.
const carte = "rounded-carte bg-surface px-6 pb-2 pt-3 shadow-carte-douce";
const carteJournee = "rounded-carte bg-carte-journee px-6 pb-2 pt-3 shadow-carte-douce";
const discret = "m-0 text-courant text-texte-discret";


export function MesTaches() {
  const [params, setParams] = useSearchParams();
  const vue = (VUES.find((v) => v.id === params.get("view"))?.id ?? "jour") as Vue;
  // Le groupement de « Toutes » : par échéance (défaut) ou par projet puis liste.
  const parProjet = params.get("group") === "projet";
  const [texte, setTexte] = useState(() => params.get("q") ?? "");
  const [hub, setHub] = useState<string>("");
  const [projet, setProjet] = useState("");

  const ouvertes = useOuvertes();
  const terminees = useTerminees(vue === "terminees");
  const confiees = useConfiees(vue === "confiees");

  const hubs: HubRef[] = ouvertes.data?.hubs ?? [];
  const date = ouvertes.data?.date ?? new Date().toISOString().slice(0, 10);

  const garde = useMemo(() => {
    const q = plat(texte.trim());
    const p = plat(projet.trim());
    return (l: Ligne) => {
      if (hub && String(hubDe(l)) !== hub) return false;
      const t = l.kind === "tache" ? l.t : null;
      if (p && !plat(t?.project ?? "").includes(p)) return false;
      if (!q) return true;
      return [titreDe(l), t?.project, t?.list].some((s) => plat(s ?? "").includes(q));
    };
  }, [texte, hub, projet]);

  // Le texte seul : les vues « Assignées par moi » et « Terminées » ne portent ni hub ni projet.
  const gardeTexte = useMemo(() => {
    const q = plat(texte.trim());
    return (l: Ligne) => {
      if (!q) return true;
      const t = l.kind === "tache" ? l.t : null;
      return [titreDe(l), t?.project, t?.list].some((s) => plat(s ?? "").includes(q));
    };
  }, [texte]);

  // « Assignées par moi » : comme la v1, le nom de la personne trouve aussi (tout son groupe reste), sinon on filtre ses tâches.
  const gardeGroupe = useMemo(() => {
    const q = plat(texte.trim());
    return <G extends { person: { name: string }; taches: Tache[] }>(g: G): G =>
      q && plat(g.person.name).includes(q) ? g : { ...g, taches: g.taches.filter((t) => gardeTexte({ kind: "tache", t })) };
  }, [texte, gardeTexte]);

  const lignesOuvertes: Ligne[] = useMemo(
    () => [
      ...(ouvertes.data?.taches ?? []).map((t) => ({ kind: "tache" as const, t })),
      ...(ouvertes.data?.rappels ?? []).map((r) => ({ kind: "rappel" as const, r })),
    ],
    [ouvertes.data],
  );
  const filtrees = lignesOuvertes.filter(garde);
  // Les rappels ont leurs post-it au-dessus : les lignes ne portent que les tâches.
  const tachesFiltrees = filtrees.filter((l) => l.kind === "tache");
  const rappelsFiltres = filtrees.flatMap((l) => (l.kind === "rappel" ? [l.r] : []));
  const duJour = tachesFiltrees.filter((l) => estDuJour(l, date));
  const nbTaches = lignesOuvertes.filter((l) => l.kind === "tache");

  const groupesConfies = useMemo(
    () => (confiees.data?.groupes ?? []).map(gardeGroupe).filter((g) => g.taches.length > 0),
    [confiees.data, gardeGroupe],
  );
  const faitesConfiees = useMemo(
    () => (confiees.data?.terminees ?? []).map(gardeGroupe).filter((g) => g.taches.length > 0),
    [confiees.data, gardeGroupe],
  );

  const projets = useMemo(
    () => [...new Set((ouvertes.data?.taches ?? []).map((t) => t.project).filter((p): p is string => !!p))].sort((a, b) => a.localeCompare(b, "fr")),
    [ouvertes.data],
  );
  const nomDuHub = (id: number | null) => (hubs.length > 1 && id ? (hubs.find((h) => h.id === id)?.name ?? null) : null);
  const listeProjets = useId();
  // Vidée puis reposée : une annonce identique à la précédente se redit.
  const [annonce, setAnnonce] = useAnnouncer();
  // Le formulaire de création, ouvert sur une destination (« Nouveau rappel » ouvre « Rappel perso »).
  const [creation, setCreation] = useState<false | "project" | "reminder">(false);
  const [rappelOuvert, setRappelOuvert] = useState<Rappel | null>(null);
  const formulaire = useId();
  const boutonNouvelle = useRef<HTMLButtonElement>(null);
  // Le formulaire refermé rend le focus à son bouton (effet à compteur).
  const [retourNouvelle, setRetourNouvelle] = useState(0);
  useEffect(() => {
    if (retourNouvelle) boutonNouvelle.current?.focus();
  }, [retourNouvelle]);

  return (
    <Annonce.Provider value={setAnnonce}>
    <OuvrirRappel.Provider value={setRappelOuvert}>
    {/* 1068 px: the content width of the mockup (its 1180 px page minus 56 px on each side). */}
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <Breadcrumb items={[{ libelle: "Mes tâches" }]} />
      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 id="titre-taches" tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre focus:outline-none">Mes tâches</h1>
        <button
          ref={boutonNouvelle}
          type="button"
          aria-expanded={!!creation}
          aria-controls={creation ? formulaire : undefined}
          onClick={() => setCreation((x) => (x ? false : "project"))}
          className="inline-flex min-h-11 items-center gap-1.5 rounded-icone bg-vert-action px-3 text-secondaire font-bold text-white hover:bg-vert-action-fort focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune md:min-h-[29px]"
        >
          <span aria-hidden="true">+</span>Nouvelle tâche
        </button>
      </header>
      {creation && (
        <NouvelleTache
          key={creation}
          id={formulaire}
          destinationInitiale={creation}
          annoncer={setAnnonce}
          onFermer={() => {
            setCreation(false);
            setRetourNouvelle((n) => n + 1);
          }}
        />
      )}

      <div className="flex flex-wrap items-center justify-between gap-3">
      <SegmentedControl
        label="Vues de mes tâches"
        valeur={vue}
        onChange={(id) => setParams(id === "jour" ? {} : { view: id }, { replace: true })}
        choix={VUES.map((v) => {
          const n = !ouvertes.data ? null : v.id === "jour" ? nbTaches.filter((l) => estDuJour(l, date)).length : v.id === "toutes" ? nbTaches.length : null;
          return {
            valeur: v.id,
            ariaLabel: n === null ? undefined : `${v.label}, ${n} ${n > 1 ? "tâches" : "tâche"}`,
            libelle: (
              <>
                {v.label}
                {n !== null && <span className="ml-1.5 font-normal">{n}</span>}
              </>
            ),
          };
        })}
      />

      <div className="flex flex-1 flex-wrap items-center gap-2.5 md:justify-end" role="search">
          <SearchInput id="filtre-texte" label="Filtrer" placeholder="Filtrer" value={texte} onChange={(e) => setTexte(e.target.value)} className="min-w-0 flex-1 basis-full sm:max-w-48 sm:basis-0" />
          {(vue === "jour" || vue === "toutes") && hubs.length > 1 && (
            <>
              <label className="sr-only" htmlFor="filtre-hub">
                Hub
              </label>
              <select id="filtre-hub" value={hub} onChange={(e) => setHub(e.target.value)} className={`${CLASSES_CHAMP} min-w-0 flex-1 sm:w-auto sm:flex-none`}>
                <option value="">Tous mes hubs</option>
                {hubs.map((h) => (
                  <option key={h.id} value={h.id}>
                    {h.name}
                  </option>
                ))}
              </select>
            </>
          )}
          {vue === "toutes" && (
            <SegmentedControl
              label="Grouper les tâches"
              valeur={parProjet ? "projet" : "echeance"}
              onChange={(id) => setParams(id === "projet" ? { view: "toutes", group: "projet" } : { view: "toutes" }, { replace: true })}
              choix={[
                { valeur: "echeance", libelle: "Par échéance" },
                { valeur: "projet", libelle: "Par projet" },
              ]}
            />
          )}
          {(vue === "jour" || vue === "toutes") && (
            <>
              <label className="sr-only" htmlFor="filtre-projet">
                Projet
              </label>
              <input id="filtre-projet" list={listeProjets} placeholder="Tous les projets" value={projet} onChange={(e) => setProjet(e.target.value)} className={`${CLASSES_CHAMP} min-w-0 flex-1 basis-full sm:max-w-56 sm:basis-0`} />
              <datalist id={listeProjets}>
                {projets.map((p) => (
                  <option key={p} value={p} />
                ))}
              </datalist>
            </>
          )}
      </div>
      </div>

      <EmailDuLundi annoncer={setAnnonce} />

      {vue === "jour" || vue === "toutes" ? (
        ouvertes.isPending ? (
          <Chargement />
        ) : ouvertes.isError ? (
          <Echec onRetry={() => void ouvertes.refetch()} />
        ) : (
          <>
            {/* Un filtre qui n'en garde aucun cache la rangée ; sans filtre, elle invite à en créer un. */}
            {(rappelsFiltres.length > 0 || !(texte.trim() || hub || projet.trim())) && (
            <PostItsDeRappels
              rappels={rappelsFiltres}
              date={date}
              nomDuHub={nomDuHub}
              onOuvrir={setRappelOuvert}
              onNouveau={() => {
                setCreation("reminder");
                requestAnimationFrame(() => document.getElementById(formulaire)?.scrollIntoView?.({ block: "nearest", behavior: "smooth" }));
              }}
              annoncer={setAnnonce}
            />
            )}
            {vue === "jour" ? (
              <MaJournee lignes={duJour} date={date} nomDuHub={nomDuHub} total={nbTaches.length} />
            ) : parProjet ? (
              <ParProjet lignes={tachesFiltrees} date={date} nomDuHub={nomDuHub} />
            ) : (
              <Toutes lignes={tachesFiltrees} date={date} nomDuHub={nomDuHub} />
            )}
          </>
        )
      ) : vue === "confiees" ? (
        confiees.isPending ? (
          <Chargement />
        ) : confiees.isError ? (
          <Echec onRetry={() => void confiees.refetch()} />
        ) : (
          <>
            <Perimetre total={groupesConfies.reduce((n, g) => n + g.taches.length, 0)} />
            {groupesConfies.length === 0 ? (
              texte.trim() ? (
                <Vide>Aucune tâche confiée ne correspond à ce filtre.</Vide>
              ) : (
                <div className="rounded-vide border border-dashed border-filet-champ px-5 py-6" data-testid="assigned-blank">
                  <p className="m-0 font-bold text-encre-douce">Rien en attente</p>
                  <p className="m-0 mt-1 text-sm text-texte-discret">Les tâches et les cartes que tu confies à quelqu'un d'autre apparaissent ici tant qu'elles ne sont pas faites.</p>
                </div>
              )
            ) : (
              groupesConfies.map((g) => (
                <Groupe key={g.person.id} titre={g.person.name} entete={<EnteteDePersonne nom={g.person.name} n={g.taches.length} />}>
                  {g.taches.map((t) => (
                    <LigneTache key={`t${t.id}`} ligne={{ kind: "tache", t }} date={confiees.data.date} hub={nomDuHub(t.hub_id)} lectureSeule />
                  ))}
                </Groupe>
              ))
            )}
            <details className="flex flex-col gap-4" open={params.get("done") === "1" || undefined} data-testid="assigned-completed">
              <summary className="min-h-11 cursor-pointer py-2 font-bold text-prune">Voir ce qui est fait</summary>
              <div className="mt-4 flex flex-col gap-6">
                {faitesConfiees.length === 0 ? (
                  <p className="m-0 text-sm text-texte-discret" data-testid="assigned-completed-blank">
                    {texte.trim() ? "Aucune tâche faite ne correspond à ce filtre." : "Rien de terminé pour l'instant."}
                  </p>
                ) : (
                  faitesConfiees.map((g) => (
                    <Groupe key={g.person.id} titre={`${g.person.name}, fait`} entete={<EnteteDePersonne nom={g.person.name} n={g.taches.length} fait />}>
                      {g.taches.map((t) => (
                        <LigneTache key={`t${t.id}`} ligne={{ kind: "tache", t }} date="" hub={nomDuHub(t.hub_id)} faite lectureSeule />
                      ))}
                    </Groupe>
                  ))
                )}
              </div>
            </details>
          </>
        )
      ) : terminees.isPending ? (
        <Chargement />
      ) : terminees.isError ? (
        <Echec onRetry={() => void terminees.refetch()} />
      ) : (
        <Terminees
          taches={terminees.data.taches.filter((t) => gardeTexte({ kind: "tache", t }))}
          rappels={terminees.data.rappels.filter((r) => gardeTexte({ kind: "rappel", r }))}
          nomDuHub={nomDuHub}
          filtre={texte.trim() !== ""}
        />
      )}
      {rappelOuvert && <PanneauRappel key={rappelOuvert.id} rappel={rappelOuvert} onFermer={() => setRappelOuvert(null)} annoncer={setAnnonce} />}
    </div>
    </OuvrirRappel.Provider>
    </Annonce.Provider>
  );
}

// L'e-mail du lundi : le réglage vit là où l'on regarde ce qu'on a à faire (comme en v1).
function EmailDuLundi({ annoncer }: { annoncer: (message: string) => void }) {
  const compte = useAccount();
  const enregistrer = useSaveWeeklyTasksEmail();
  const [refus, setRefus] = useState("");
  const actif = compte.data?.account.notifications.weekly_tasks_email_enabled;
  const bascule = useRef<HTMLButtonElement>(null);
  // Après un « Réessayer » qui réussit, l'alerte (et son bouton) laisse la place à la bascule : le focus la suit.
  const relanceReussie = useRef(false);
  useLayoutEffect(() => {
    if (actif !== undefined && relanceReussie.current) {
      relanceReussie.current = false;
      bascule.current?.focus();
    }
  }, [actif]);
  // Le réglage ne disparaît pas sans un mot : si le compte n'a pas pu être lu, on le dit et on propose de réessayer.
  // Le choix se fait sur `echecInitial` (pas sur `isError`, qui retombe à faux pendant l'essai) pour que le bouton reste monté.
  if (echecInitial(compte)) {
    const requete = {
      isFetching: compte.isFetching,
      errorUpdateCount: compte.errorUpdateCount,
      refetch: () =>
        compte.refetch().then((r) => {
          relanceReussie.current = !r.isError;
          return r;
        }),
    };
    return <EchecPartage quoi="le réglage de l'e-mail du lundi" requete={requete} testId="weekly-tasks-echec" />;
  }
  if (actif === undefined) return null;
  const basculer = () => {
    if (enregistrer.isPending) return;
    const voulu = !actif;
    enregistrer.mutate(voulu, {
      onSuccess: () => {
        setRefus("");
        annoncer(voulu ? "Tu recevras tes tâches par e-mail chaque lundi." : "Tu ne recevras plus tes tâches par e-mail le lundi.");
      },
      onError: () => {
        annoncer("");
        setRefus("Le réglage n'a pas pu être changé. Réessaie dans un instant.");
      },
    });
  };
  return (
    <div className="flex flex-col gap-1">
      <button
        ref={bascule}
        type="button"
        role="switch"
        aria-checked={actif}
        aria-disabled={enregistrer.isPending}
        onClick={basculer}
        data-testid="weekly-tasks-toggle"
        className={`inline-flex min-h-11 items-center gap-2 self-start rounded-lg px-3 text-sm font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune aria-disabled:opacity-60 ${actif ? "text-prune" : "text-texte-discret hover:text-prune"}`}
      >
        {actif && <span aria-hidden="true">✓</span>}
        {actif ? "Tes tâches par e-mail chaque lundi" : "Recevoir tes tâches par e-mail chaque lundi"}
      </button>
      {refus && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {refus}
        </p>
      )}
    </div>
  );
}

// « 30 nov. » : la date d'achèvement d'une tâche faite, à Bruxelles.
const jourCourtFr = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: FUSEAU }).format(new Date(iso));

// « cloture » trouve « Clôture », comme le filtre de la v1.
const plat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

function estDuJour(l: Ligne, date: string) {
  const due = echeanceDe(l);
  if (due && ecartEnJours(due, date) <= 0) return true;
  return l.kind === "tache" && l.t.prioritaire;
}

type NomDuHub = (id: number | null) => string | null;

function MaJournee({ lignes, date, nomDuHub, total }: { lignes: Ligne[]; date: string; nomDuHub: NomDuHub; total: number }) {
  const enRetard = lignes.filter((l) => echeanceDe(l) && ecartEnJours(echeanceDe(l)!, date) < 0);
  const aujourdhui = lignes.filter((l) => echeanceDe(l) && ecartEnJours(echeanceDe(l)!, date) === 0);
  const etoilees = lignes.filter((l) => !enRetard.includes(l) && !aujourdhui.includes(l));
  if (lignes.length === 0) {
    return (
      <Vide>
        Rien pour aujourd'hui. Étoile une tâche pour l'ajouter à ta journée{total > 0 ? ` (${total} dans « Toutes »)` : ""}.
      </Vide>
    );
  }
  return (
    <section className={carteJournee} aria-label="Ma journée">
      <Sous titre="En retard" lignes={enRetard} date={date} nomDuHub={nomDuHub} />
      <Sous titre="Aujourd'hui" lignes={aujourdhui} date={date} nomDuHub={nomDuHub} />
      <Sous titre="Étoilées pour aujourd'hui" lignes={etoilees} date={date} nomDuHub={nomDuHub} />
    </section>
  );
}

function Toutes({ lignes, date, nomDuHub }: { lignes: Ligne[]; date: string; nomDuHub: NomDuHub }) {
  const ecart = (l: Ligne) => (echeanceDe(l) ? ecartEnJours(echeanceDe(l)!, date) : null);
  const groupes: [string, Ligne[]][] = [
    ["En retard", lignes.filter((l) => (ecart(l) ?? 1) < 0)],
    ["Aujourd'hui", lignes.filter((l) => ecart(l) === 0)],
    ["Cette semaine", lignes.filter((l) => { const e = ecart(l); return e !== null && e > 0 && e <= 7; })],
    ["Plus tard", lignes.filter((l) => (ecart(l) ?? 0) > 7)],
    ["Sans échéance", lignes.filter((l) => ecart(l) === null)],
  ];
  if (lignes.length === 0) return <Vide>Aucune tâche ouverte ne correspond.</Vide>;
  return (
    <>
      {groupes
        .filter(([, ls]) => ls.length > 0)
        .map(([titre, ls]) => (
          <Groupe key={titre} titre={titre}>
            {ls.map((l) => (
              <LigneTache key={cle(l)} ligne={l} date={date} hub={nomDuHub(hubDe(l))} />
            ))}
          </Groupe>
        ))}
    </>
  );
}

function Terminees({ taches, rappels, nomDuHub, filtre }: { taches: Tache[]; rappels: Rappel[]; nomDuHub: NomDuHub; filtre: boolean }) {
  const lignes: Ligne[] = [...taches.map((t) => ({ kind: "tache" as const, t })), ...rappels.map((r) => ({ kind: "rappel" as const, r }))].sort((a, b) =>
    String((b.kind === "tache" ? b.t.completed_at : b.r.completed_at) ?? "").localeCompare(String((a.kind === "tache" ? a.t.completed_at : a.r.completed_at) ?? "")),
  );
  if (lignes.length === 0) return <Vide>{filtre ? "Aucune tâche terminée ne correspond à ce filtre." : "Aucune tâche terminée pour l'instant."}</Vide>;
  return (
    <Groupe titre="Les plus récentes">
      {lignes.map((l) => (
        <LigneTache key={cle(l)} ligne={l} date="" hub={nomDuHub(hubDe(l))} faite lectureSeule />
      ))}
    </Groupe>
  );
}

function Sous({ titre, lignes, date, nomDuHub }: { titre: string; lignes: Ligne[]; date: string; nomDuHub: NomDuHub }) {
  if (lignes.length === 0) return null;
  return (
    <div>
      <h2 className="m-0 mt-2 text-h2 font-black leading-normal text-encre">{titre}</h2>
      {lignes.map((l) => (
        <LigneTache key={cle(l)} ligne={l} date={date} hub={nomDuHub(hubDe(l))} />
      ))}
    </div>
  );
}

function Groupe({ titre, entete, children }: { titre: string; entete?: ReactNode; children: ReactNode }) {
  return (
    <section className={carte} aria-label={titre}>
      <h2 className="m-0 mt-2 text-h2 font-black leading-normal text-encre">{entete ?? titre}</h2>
      <div className="pb-2">{children}</div>
    </section>
  );
}

function LigneTache({
  ligne,
  date,
  hub,
  faite = false,
  lectureSeule = false,
  sansProjet = false,
}: {
  ligne: Ligne;
  date: string;
  hub: string | null;
  faite?: boolean;
  lectureSeule?: boolean;
  // Le groupement par projet nomme déjà le projet et la liste : la ligne ne les répète pas.
  sansProjet?: boolean;
}) {
  const cocher = useCocher();
  const cocherRappel = useCocherRappel();
  const journee = useMaJournee();
  const { completing, begin, cancel } = useTaskCheckOff();
  const flourish = completingClasses(completing, !faite);
  const titre = titreDe(ligne);
  const due = echeanceDe(ligne);
  const enRetard = !faite && !!due && !!date && ecartEnJours(due, date) < 0;
  const enCours = cocher.isPending || cocherRappel.isPending;
  // Un rappel terminé se rouvre (la v1 le décoche depuis ses terminées) ; une tâche terminée ne se décoche pas d'ici.
  const rouvrable = ligne.kind === "rappel" && faite;
  const cochee = completing || (rouvrable ? !enCours || cocherRappel.isError : faite || (enCours && !cocher.isError && !cocherRappel.isError));
  const t = ligne.kind === "tache" ? ligne.t : null;
  const peutCocher = rouvrable || (!lectureSeule && (ligne.kind === "rappel" || !!t?.completable));
  const echec = cocher.isError || cocherRappel.isError || journee.isError;
  useEffect(() => {
    if (cocher.isError || cocherRappel.isError) cancel();
  }, [cocher.isError, cocherRappel.isError, cancel]);

  const annoncer = useContext(Annonce);
  const ouvrirRappel = useContext(OuvrirRappel);
  const caseRef = useRef<HTMLButtonElement>(null);
  const plusRef = useRef<HTMLButtonElement>(null);
  const gestesId = useId();
  const [gestes, setGestes] = useState(false);
  const [retourPlus, setRetourPlus] = useState(0);
  useEffect(() => {
    if (retourPlus) plusRef.current?.focus();
  }, [retourPlus]);
  const avecGestes = !lectureSeule && !faite;

  // La ligne va disparaître (cochée, archivée, rappel rangé) : le focus passe à
  // la case suivante (ou précédente), sinon au titre de la page.
  const focusApresDisparition = () => {
    const cases = [...document.querySelectorAll<HTMLButtonElement>("[data-cocher]")];
    const i = caseRef.current ? cases.indexOf(caseRef.current) : -1;
    const suivante = cases[i + 1] ?? cases[i - 1];
    if (suivante) suivante.focus();
    else document.getElementById("titre-taches")?.focus();
  };
  const apresCocher = () => {
    focusApresDisparition();
    annoncer(rouvrable ? `« ${titre} » est rouvert.` : `« ${titre} » est faite.`);
  };

  const surCocher = () => {
    if (enCours || completing) return;
    if (rouvrable) {
      cocherRappel.mutate({ id: ligne.r.id, hubId: ligne.r.hub_id, fait: false }, { onSuccess: apresCocher, onError: cancel });
      return;
    }
    begin(() => {
      if (ligne.kind === "tache") cocher.mutate({ id: ligne.t.id, hubId: ligne.t.hub_id, fait: true }, { onSuccess: apresCocher, onError: cancel });
      else cocherRappel.mutate({ id: ligne.r.id, hubId: ligne.r.hub_id, fait: true }, { onSuccess: apresCocher, onError: cancel });
    });
  };

  return (
    <div className={`border-t border-encre/10 ${flourish.row}`}>
    {/* Sous sm, l'échéance et les gestes passent sous le titre : à 320 px, le
        titre gardait sinon une colonne de 39 px. */}
    <div className="flex flex-wrap items-center gap-x-3 gap-y-1 py-3.5 sm:flex-nowrap">
      {peutCocher ? (
        <button
          ref={caseRef}
          data-cocher
          type="button"
          onClick={surCocher}
          disabled={enCours || completing}
          aria-label={rouvrable ? `Rouvrir « ${titre} »` : `Marquer « ${titre} » comme faite`}
          className="-m-2.5 flex h-11 w-11 flex-none items-center justify-center"
        >
          <span aria-hidden="true" className={`h-5 w-5 rounded-md border-2 ${cochee ? "border-prune bg-prune" : "border-filet-champ"} ${flourish.box}`} />
        </button>
      ) : (
        <span aria-hidden="true" className={`h-5 w-5 flex-none rounded-md border-2 ${faite ? "border-prune bg-prune" : "border-dashed border-filet-champ"}`} />
      )}
      <div className="min-w-0 flex-1 basis-[calc(100%-2.25rem)] sm:basis-0">
        <p className={`m-0 text-base ${cochee ? "text-texte-discret line-through" : ""} ${flourish.title}`}>
          {t ? (
            t.lien ? (
              <Link to={t.lien} className="text-encre no-underline hover:underline">
                {titre}
              </Link>
            ) : t.in_todoset && t.project_id ? (
              <Link to={`/projects/${t.project_id}/todos/${t.id}`} className="text-encre no-underline hover:underline">
                {titre}
              </Link>
            ) : (
              <a href={ouvrirRecording(t.id)} className="text-encre no-underline hover:underline">
                {titre}
              </a>
            )
          ) : ligne.kind === "rappel" ? (
            <button type="button" onClick={() => ouvrirRappel(ligne.r)} className="text-left text-encre hover:underline" data-testid="ligne-rappel-ouvrir">
              {titre}
            </button>
          ) : (
            titre
          )}
        </p>
        <p className={`${discret} flex min-w-0 flex-wrap items-center gap-x-1.5`}>
          {ligne.kind === "rappel" && <span className="flex-none rounded-full bg-tuile-ble px-2 py-px text-xs font-bold text-ton-attention">Rappel</span>}
          {!sansProjet && (t?.project || t?.list || t?.carte) && (
            <span className="min-w-0 max-w-full truncate">
              {t?.project && t.project_id && (
                <a
                  href={ouvrirProjet(t.project_id)}
                  className={t.pole ? "inline-flex max-w-full items-center rounded-full px-2.5 py-0.5 text-xs font-semibold no-underline hover:underline" : "text-texte-discret"}
                  style={styleDuPole(t.pole)}
                  data-testid="tache-projet"
                  data-pole={t.pole?.key ?? "default"}
                >
                  {t.project}
                </a>
              )}
              {t && (t.carte ? ` · ${t.lieu?.title ?? "Table de cartes"}${t.colonne ? ` : ${t.colonne}` : ""}` : t.list ? ` · ${t.list}` : "")}
            </span>
          )}
          {ligne.kind === "rappel" && ligne.r.saved_message_id && (
            <a href={ouvrirMessageGarde(ligne.r.saved_message_id)} className="inline-flex min-h-11 items-center text-xs font-bold text-prune hover:underline" data-testid="my-reminder-message">
              Voir le message
            </a>
          )}
          {hub && (
            <>
              {" "}
              <span className="flex-none rounded-full bg-vertpale px-2 py-px text-pastille font-bold text-encre-douce">{hub}</span>
            </>
          )}
        </p>
        {t && (t.assignees?.length ?? 0) > 0 && (
          <ul aria-label="Assignée à" className="m-0 mt-1 flex list-none flex-wrap gap-1 p-0" data-testid="tache-assignes">
            {t.assignees?.map((a) => (
              <li key={a.id} className="inline-flex items-center gap-1 rounded-full bg-tuile-lavande py-0.5 pl-0.5 pr-2 text-xs text-encre-douce" data-testid="my-task-assignee">
                <span aria-hidden="true">
                  <Avatar name={a.name} size={20} />
                </span>
                {a.short}
              </li>
            ))}
          </ul>
        )}
        {echec && (
          <p role="alert" className="m-0 text-sm text-alerte">
            Ça n'a pas marché. Réessaie.
          </p>
        )}
      </div>
      <div className="ml-9 flex flex-none items-center gap-3 sm:ml-0" data-testid="tache-gestes-ligne">
      {faite && (t?.completed_at ?? (ligne.kind === "rappel" ? ligne.r.completed_at : null)) && (
        <span className="flex-none text-courant text-texte-discret" data-testid="tache-faite-le">
          <span className="sr-only">Faite le </span>
          {jourCourtFr(String(t?.completed_at ?? (ligne.kind === "rappel" ? ligne.r.completed_at : "")))}
        </span>
      )}
      {due && date && (
        <span className={`flex-none text-courant ${enRetard ? "font-bold text-alerte" : "text-texte-discret"}`}>
          {enRetard && <span className="sr-only">En retard : </span>}
          {echeance(due, date)}
        </span>
      )}
      {t && !lectureSeule && (
        <button
          type="button"
          onClick={() => journee.mutate({ id: t.id, hubId: t.hub_id, dedans: !t.prioritaire })}
          disabled={journee.isPending}
          aria-pressed={t.prioritaire}
          aria-label={t.prioritaire ? `Retirer « ${titre} » de ma journée` : `Ajouter « ${titre} » à ma journée`}
          title={t.prioritaire ? "Retirer de ma journée" : "Ajouter à ma journée"}
          className={`-m-2 flex h-11 w-11 flex-none items-center justify-center text-lg ${t.prioritaire ? "text-point-miel [-webkit-text-stroke:1px_var(--color-encre)]" : "text-filet-champ hover:text-encre"}`}
        >
          <span aria-hidden="true">{t.prioritaire ? "★" : "☆"}</span>
        </button>
      )}
      {avecGestes && (ligne.kind === "rappel" || t) && (
        <button
          ref={plusRef}
          type="button"
          aria-expanded={gestes}
          aria-controls={gestes ? gestesId : undefined}
          aria-label={`Autres gestes pour « ${titre} »`}
          onClick={() => setGestes((x) => !x)}
          className="-m-2 flex h-11 w-11 flex-none items-center justify-center text-xl text-texte-discret hover:text-encre"
        >
          <span aria-hidden="true">⋯</span>
        </button>
      )}
      </div>
    </div>
    {gestes && (
      <GestesDeLigne
        id={gestesId}
        cible={
          ligne.kind === "rappel"
            ? { kind: "rappel", id: ligne.r.id, hubId: ligne.r.hub_id, titre }
            : { kind: "tache", id: ligne.t.id, hubId: ligne.t.hub_id, titre, deplacable: !!ligne.t.deplacable, place: ligne.t.place ?? null }
        }
        annoncer={annoncer}
        apresDisparition={focusApresDisparition}
        rendreFocus={() => {
          setGestes(false);
          setRetourPlus((n) => n + 1);
        }}
      />
    )}
    </div>
  );
}

// Ce que « Assignées par moi » montre : le périmètre annoncé (« Reste à faire ») et le total, comme le bandeau de la v1.
function Perimetre({ total }: { total: number }) {
  return (
    <p className="m-0 flex items-center gap-3 text-xs font-bold uppercase tracking-[0.12em] text-texte-discret" data-testid="assigned-scope">
      Reste à faire
      {total > 0 && (
        <span className="font-semibold tabular-nums" data-testid="assigned-scope-count">
          {total}
        </span>
      )}
      <span aria-hidden="true" className="h-px flex-1 bg-encre/10" />
    </p>
  );
}

// Le titre d'un groupe de « Assignées par moi » : l'avatar, le nom et le compte de la personne.
function EnteteDePersonne({ nom, n, fait = false }: { nom: string; n: number; fait?: boolean }) {
  return (
    <span className="inline-flex items-center gap-2">
      <span aria-hidden="true">
        <Avatar name={nom} size={24} />
      </span>
      <span data-testid="assigned-person">{fait ? `${nom}, fait` : nom}</span>
      <span className="text-sm font-normal text-texte-discret">
        <span className="sr-only">, </span>({n})
      </span>
    </span>
  );
}

// Le groupement de la v1 : projet (la pastille de son pôle), puis liste (ou « Table de cartes : colonne »), puis les lignes.
// Les rappels n'y passent pas : ils ont leurs post-it au-dessus.
function ParProjet({ lignes, date, nomDuHub }: { lignes: Ligne[]; date: string; nomDuHub: NomDuHub }) {
  const taches = lignes.filter((l): l is Extract<Ligne, { kind: "tache" }> => l.kind === "tache");
  const prioritaires = taches.filter((l) => l.t.prioritaire);
  const reste = taches.filter((l) => !l.t.prioritaire);
  if (lignes.length === 0) return <Vide>Aucune tâche ouverte ne correspond.</Vide>;
  return (
    <>
      <Groupe titre="Tâches prioritaires">
        {prioritaires.length === 0 ? (
          <p className={`${discret} py-3`} data-testid="up-next-blank">
            Étoile une tâche pour la placer dans tes tâches prioritaires.
          </p>
        ) : (
          <GroupesDeProjets lignes={prioritaires} date={date} nomDuHub={nomDuHub} />
        )}
      </Groupe>
      {reste.length > 0 && (
        <Groupe titre="Le reste de mes tâches">
          <GroupesDeProjets lignes={reste} date={date} nomDuHub={nomDuHub} />
        </Groupe>
      )}
    </>
  );
}

const sousGroupeDe = (t: Tache) => (t.carte ? (t.colonne ? `Table de cartes : ${t.colonne}` : "Table de cartes") : (t.lieu?.title ?? t.list ?? "Sans liste"));
const parNom = (a: string, b: string) => a.toLowerCase().localeCompare(b.toLowerCase(), "fr");
const echeanceTriee = (a: Tache, b: Tache) => (a.due_on ?? "9999").localeCompare(b.due_on ?? "9999") || a.id - b.id;

function GroupesDeProjets({ lignes, date, nomDuHub }: { lignes: Extract<Ligne, { kind: "tache" }>[]; date: string; nomDuHub: NomDuHub }) {
  const projets = new Map<string, { nom: string; t: Tache; sous: Map<string, Tache[]> }>();
  for (const { t } of lignes) {
    const cleProjet = String(t.project_id ?? t.project ?? "");
    const projet = projets.get(cleProjet) ?? { nom: t.project ?? "Sans projet", t, sous: new Map<string, Tache[]>() };
    const sous = sousGroupeDe(t);
    projet.sous.set(sous, [...(projet.sous.get(sous) ?? []), t]);
    projets.set(cleProjet, projet);
  }
  return (
    <>
      {[...projets.values()]
        .sort((a, b) => parNom(a.nom, b.nom))
        .map((projet) => (
          <div key={`${projet.t.project_id}-${projet.nom}`} className="mt-4 first:mt-2" data-testid="my-tasks-project">
            {projet.t.project_id ? (
              <a href={ouvrirProjet(projet.t.project_id)} className={`${pastillePole(projet.t.pole)} no-underline hover:underline`} style={styleDuPole(projet.t.pole)} data-testid="my-tasks-project-name" data-pole={projet.t.pole?.key ?? "default"}>
                {projet.nom}
              </a>
            ) : (
              <span className={pastillePole(projet.t.pole)}>{projet.nom}</span>
            )}
            {[...projet.sous.entries()]
              .sort(([a], [b]) => parNom(a, b))
              .map(([libelle, ts]) => {
                const url = ts[0]?.lieu?.url;
                return (
                  <div key={libelle} className="mt-2">
                    <h3 className="m-0 text-sm font-bold text-encre-douce" data-testid="my-tasks-sublist">
                      {url ? (
                        <Link to={url} className="text-encre-douce hover:underline" data-testid="my-tasks-sublist-link">
                          {libelle}
                        </Link>
                      ) : (
                        libelle
                      )}
                    </h3>
                    {[...ts].sort(echeanceTriee).map((t) => (
                      <LigneTache key={`t${t.id}`} ligne={{ kind: "tache", t }} date={date} hub={nomDuHub(t.hub_id)} sansProjet />
                    ))}
                  </div>
                );
              })}
          </div>
        ))}
    </>
  );
}

// La pastille d'un projet prend la teinte de son pôle (fond à 12 %, encre calculée pour être lue) ; prune sans pôle.
const pastillePole = (pole: PoleDeLigne | null | undefined) =>
  `inline-flex max-w-full items-center rounded-full px-3 py-1 text-sm font-semibold ${pole ? "" : "bg-encre/7 text-encre-douce"}`;
const styleDuPole = (pole: PoleDeLigne | null | undefined) => (pole ? { background: fondDuPole(pole.color), color: pole.ink } : undefined);
function fondDuPole(hex: string) {
  const n = /^#[0-9a-f]{6}$/i.test(hex) ? hex : "#5b5781";
  return `rgba(${parseInt(n.slice(1, 3), 16)},${parseInt(n.slice(3, 5), 16)},${parseInt(n.slice(5, 7), 16)},0.12)`;
}

function Chargement() {
  return (
    <p role="status" className="text-texte-discret">
      Chargement de tes tâches…
    </p>
  );
}

function Echec({ onRetry }: { onRetry: () => void }) {
  return (
    <div role="alert" className="flex flex-wrap items-center gap-3">
      <p className="m-0">Impossible de charger tes tâches.</p>
      <button type="button" onClick={onRetry} className="min-h-11 rounded-full bg-encre px-4 font-bold text-white">
        Réessayer
      </button>
    </div>
  );
}

function Vide({ children }: { children: ReactNode }) {
  return <p className={`${carte} m-0 py-5 text-texte-discret`}>{children}</p>;
}
