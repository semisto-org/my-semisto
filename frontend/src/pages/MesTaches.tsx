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
  type Rappel,
  type Tache,
} from "../api/myTasks";
import { useAccount, useSaveWeeklyTasksEmail } from "../api/account";
import { useAnnouncer } from "../lib/announce";
import { ecartEnJours, echeance } from "../lib/dates";
import { ouvrirProjet, ouvrirRecording } from "../lib/v1";
import { Echec as EchecPartage, echecInitial } from "../ui/Echec";
import { GestesDeLigne, NouvelleTache } from "./MesTachesGestes";

// « Mes tâches » v2, d'après la maquette du canevas. Tous hubs fusionnés :
// chaque ligne porte son hub quand on en a plusieurs. Quatre vues :
//   • Ma journée : en retard, aujourd'hui, puis ce que j'ai étoilé ;
//   • Toutes : par échéance ;
//   • Assignées par moi : par personne ;
//   • Terminées : les plus récentes.
// Cocher et étoiler passent par les gestes de la spine (api/myTasks.ts). Les
// gestes de la popup v1 (création rapide, déplacer, archiver) sont dans
// MesTachesGestes.tsx.

// Ce qui vient de se passer, lu par les lecteurs d'écran (une seule zone par page).
const Annonce = createContext<(message: string) => void>(() => {});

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

const carte = "rounded-2xl border border-loam-900/10 bg-white px-6 py-2 shadow-sm";
const discret = "m-0 text-sm text-loam-500";
const champ =
  "min-h-11 rounded-lg border border-loam-900/15 bg-white px-3 text-[15px] text-loam-900 focus-visible:outline-2 focus-visible:outline-brand-600";

export function MesTaches() {
  const [params, setParams] = useSearchParams();
  const vue = (VUES.find((v) => v.id === params.get("vue"))?.id ?? "jour") as Vue;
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

  const lignesOuvertes: Ligne[] = useMemo(
    () => [
      ...(ouvertes.data?.taches ?? []).map((t) => ({ kind: "tache" as const, t })),
      ...(ouvertes.data?.rappels ?? []).map((r) => ({ kind: "rappel" as const, r })),
    ],
    [ouvertes.data],
  );
  const filtrees = lignesOuvertes.filter(garde);
  const duJour = filtrees.filter((l) => estDuJour(l, date));

  const groupesConfies = useMemo(
    () => (confiees.data?.groupes ?? []).map((g) => ({ ...g, taches: g.taches.filter((t) => gardeTexte({ kind: "tache", t })) })).filter((g) => g.taches.length > 0),
    [confiees.data, gardeTexte],
  );
  const faitesConfiees = useMemo(
    () => (confiees.data?.terminees ?? []).map((g) => ({ ...g, taches: g.taches.filter((t) => gardeTexte({ kind: "tache", t })) })).filter((g) => g.taches.length > 0),
    [confiees.data, gardeTexte],
  );

  const projets = useMemo(
    () => [...new Set((ouvertes.data?.taches ?? []).map((t) => t.project).filter((p): p is string => !!p))].sort((a, b) => a.localeCompare(b, "fr")),
    [ouvertes.data],
  );
  const nomDuHub = (id: number | null) => (hubs.length > 1 && id ? (hubs.find((h) => h.id === id)?.name ?? null) : null);
  const listeProjets = useId();
  // Vidée puis reposée : une annonce identique à la précédente se redit.
  const [annonce, setAnnonce] = useAnnouncer();
  const [creation, setCreation] = useState(false);
  const formulaire = useId();
  const boutonNouvelle = useRef<HTMLButtonElement>(null);
  // Le formulaire refermé rend le focus à son bouton (effet à compteur).
  const [retourNouvelle, setRetourNouvelle] = useState(0);
  useEffect(() => {
    if (retourNouvelle) boutonNouvelle.current?.focus();
  }, [retourNouvelle]);

  return (
    <Annonce.Provider value={setAnnonce}>
    <div className="flex max-w-[1120px] flex-col gap-6 pb-10">
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <header className="flex flex-wrap items-center justify-between gap-3">
        <h1 id="titre-taches" tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600">Mes tâches</h1>
        <button
          ref={boutonNouvelle}
          type="button"
          aria-expanded={creation}
          aria-controls={creation ? formulaire : undefined}
          onClick={() => setCreation((x) => !x)}
          className="inline-flex min-h-11 items-center gap-2 rounded-lg bg-brand-600 px-4 font-bold text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600"
        >
          <span aria-hidden="true">+</span>Nouvelle tâche
        </button>
      </header>
      {creation && (
        <NouvelleTache
          id={formulaire}
          annoncer={setAnnonce}
          onFermer={() => {
            setCreation(false);
            setRetourNouvelle((n) => n + 1);
          }}
        />
      )}

      <div role="group" aria-label="Vues de mes tâches" className="flex flex-wrap gap-1 rounded-xl bg-loam-100 p-1">
        {VUES.map((v) => {
          const n = !ouvertes.data ? null : v.id === "jour" ? lignesOuvertes.filter((l) => estDuJour(l, date)).length : v.id === "toutes" ? lignesOuvertes.length : null;
          return (
            <button
              key={v.id}
              type="button"
              aria-pressed={vue === v.id}
              aria-label={n === null ? undefined : `${v.label}, ${n} ${n > 1 ? "tâches" : "tâche"}`}
              onClick={() => setParams(v.id === "jour" ? {} : { vue: v.id }, { replace: true })}
              className={`min-h-11 rounded-lg px-4 text-[15px] font-bold ${vue === v.id ? "bg-white text-brand-800 shadow-sm" : "text-loam-600 hover:text-brand-800"}`}
            >
              {v.label}
              {n !== null && <span className="ml-1.5 text-loam-500">{n}</span>}
            </button>
          );
        })}
      </div>

      <div className="flex flex-wrap gap-2" role="search">
          <label className="sr-only" htmlFor="filtre-texte">
            Filtrer
          </label>
          <input id="filtre-texte" type="search" placeholder="Filtrer" value={texte} onChange={(e) => setTexte(e.target.value)} className={`${champ} min-w-0 flex-1 basis-full sm:basis-0`} />
          {(vue === "jour" || vue === "toutes") && hubs.length > 1 && (
            <>
              <label className="sr-only" htmlFor="filtre-hub">
                Hub
              </label>
              <select id="filtre-hub" value={hub} onChange={(e) => setHub(e.target.value)} className={`${champ} min-w-0 flex-1 sm:flex-none`}>
                <option value="">Tous mes hubs</option>
                {hubs.map((h) => (
                  <option key={h.id} value={h.id}>
                    {h.name}
                  </option>
                ))}
              </select>
            </>
          )}
          {(vue === "jour" || vue === "toutes") && (
            <>
              <label className="sr-only" htmlFor="filtre-projet">
                Projet
              </label>
              <input id="filtre-projet" list={listeProjets} placeholder="Tous les projets" value={projet} onChange={(e) => setProjet(e.target.value)} className={`${champ} min-w-0 flex-1 sm:max-w-xs`} />
              <datalist id={listeProjets}>
                {projets.map((p) => (
                  <option key={p} value={p} />
                ))}
              </datalist>
            </>
          )}
      </div>

      <EmailDuLundi annoncer={setAnnonce} />

      {vue === "jour" || vue === "toutes" ? (
        ouvertes.isPending ? (
          <Chargement />
        ) : ouvertes.isError ? (
          <Echec onRetry={() => void ouvertes.refetch()} />
        ) : vue === "jour" ? (
          <MaJournee lignes={duJour} date={date} nomDuHub={nomDuHub} total={lignesOuvertes.length} />
        ) : (
          <Toutes lignes={filtrees} date={date} nomDuHub={nomDuHub} />
        )
      ) : vue === "confiees" ? (
        confiees.isPending ? (
          <Chargement />
        ) : confiees.isError ? (
          <Echec onRetry={() => void confiees.refetch()} />
        ) : (
          <>
            {groupesConfies.length === 0 ? (
              <Vide>{texte.trim() ? "Aucune tâche confiée ne correspond à ce filtre." : "Tu n'as confié aucune tâche en cours."}</Vide>
            ) : (
              groupesConfies.map((g) => (
                <Groupe key={g.person.id} titre={g.person.name}>
                  {g.taches.map((t) => (
                    <LigneTache key={`t${t.id}`} ligne={{ kind: "tache", t }} date={confiees.data.date} hub={nomDuHub(t.hub_id)} lectureSeule />
                  ))}
                </Groupe>
              ))
            )}
            {faitesConfiees.length > 0 && (
              <details className="flex flex-col gap-4">
                <summary className="min-h-11 cursor-pointer py-2 font-bold text-brand-700">Voir ce qui est fait</summary>
                <div className="mt-4 flex flex-col gap-6">
                  {faitesConfiees.map((g) => (
                    <Groupe key={g.person.id} titre={`${g.person.name}, fait`}>
                      {g.taches.map((t) => (
                        <LigneTache key={`t${t.id}`} ligne={{ kind: "tache", t }} date="" hub={nomDuHub(t.hub_id)} faite lectureSeule />
                      ))}
                    </Groupe>
                  ))}
                </div>
              </details>
            )}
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
    </div>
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
        className={`inline-flex min-h-11 items-center gap-2 self-start rounded-lg px-3 text-sm font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 aria-disabled:opacity-60 ${actif ? "text-brand-700" : "text-loam-600 hover:text-brand-700"}`}
      >
        {actif && <span aria-hidden="true">✓</span>}
        {actif ? "Tes tâches par e-mail chaque lundi" : "Recevoir tes tâches par e-mail chaque lundi"}
      </button>
      {refus && (
        <p role="alert" className="m-0 text-sm font-bold text-danger-700">
          {refus}
        </p>
      )}
    </div>
  );
}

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
    <section className={carte} aria-label="Ma journée">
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
    <div className="py-2">
      <h2 className="m-0 pt-3 text-lg font-black text-brand-800">{titre}</h2>
      {lignes.map((l) => (
        <LigneTache key={cle(l)} ligne={l} date={date} hub={nomDuHub(hubDe(l))} />
      ))}
    </div>
  );
}

function Groupe({ titre, children }: { titre: string; children: ReactNode }) {
  return (
    <section className={carte} aria-label={titre}>
      <h2 className="m-0 pt-4 text-lg font-black text-brand-800">{titre}</h2>
      <div className="pb-2">{children}</div>
    </section>
  );
}

function LigneTache({ ligne, date, hub, faite = false, lectureSeule = false }: { ligne: Ligne; date: string; hub: string | null; faite?: boolean; lectureSeule?: boolean }) {
  const cocher = useCocher();
  const cocherRappel = useCocherRappel();
  const journee = useMaJournee();
  const titre = titreDe(ligne);
  const due = echeanceDe(ligne);
  const enRetard = !faite && !!due && !!date && ecartEnJours(due, date) < 0;
  const enCours = cocher.isPending || cocherRappel.isPending;
  const cochee = faite || (enCours && !cocher.isError && !cocherRappel.isError);
  const t = ligne.kind === "tache" ? ligne.t : null;
  const peutCocher = !lectureSeule && (ligne.kind === "rappel" || !!t?.completable);
  const echec = cocher.isError || cocherRappel.isError || journee.isError;

  const annoncer = useContext(Annonce);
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
    annoncer(`« ${titre} » est faite.`);
  };

  const surCocher = () => {
    if (ligne.kind === "tache") cocher.mutate({ id: ligne.t.id, hubId: ligne.t.hub_id, fait: true }, { onSuccess: apresCocher });
    else cocherRappel.mutate({ id: ligne.r.id, hubId: ligne.r.hub_id, fait: true }, { onSuccess: apresCocher });
  };

  return (
    <div className="border-t border-loam-900/10 first:border-t-0 [h2+&]:border-t-0">
    {/* Sous sm, l'échéance et les gestes passent sous le titre : à 320 px, le
        titre gardait sinon une colonne de 39 px. */}
    <div className="flex flex-wrap items-center gap-x-3 gap-y-1 py-2.5 sm:flex-nowrap">
      {peutCocher ? (
        <button
          ref={caseRef}
          data-cocher
          type="button"
          onClick={surCocher}
          disabled={enCours}
          aria-label={`Marquer « ${titre} » comme faite`}
          className="-m-2.5 flex h-11 w-11 flex-none items-center justify-center"
        >
          <span aria-hidden="true" className={`h-5 w-5 rounded-md border-2 ${cochee ? "border-brand-600 bg-brand-600" : "border-loam-400"}`} />
        </button>
      ) : (
        <span aria-hidden="true" className={`h-5 w-5 flex-none rounded-md border-2 ${faite ? "border-brand-600 bg-brand-600" : "border-loam-300 border-dashed"}`} />
      )}
      <div className="min-w-0 flex-1 basis-[calc(100%-2.25rem)] sm:basis-0">
        <p className={`m-0 font-bold ${cochee ? "text-loam-500 line-through" : ""}`}>
          {t ? (
            t.in_todoset && t.project_id ? (
              <Link to={`/projets/${t.project_id}/todos/${t.id}`} className="text-loam-900 no-underline hover:underline">
                {titre}
              </Link>
            ) : (
              <a href={ouvrirRecording(t.id)} className="text-loam-900 no-underline hover:underline">
                {titre}
              </a>
            )
          ) : (
            titre
          )}
        </p>
        <p className={`${discret} flex min-w-0 flex-wrap items-center gap-x-1.5`}>
          {ligne.kind === "rappel" && <span className="flex-none rounded-full bg-humus-100 px-2 py-px text-xs font-bold text-humus-700">Rappel</span>}
          {(t?.project || t?.list) && (
            <span className="min-w-0 max-w-full truncate">
              {t?.project && t.project_id && (
                <a href={ouvrirProjet(t.project_id)} className="text-loam-500">
                  {t.project}
                </a>
              )}
              {t?.list ? ` · ${t.list}` : ""}
            </span>
          )}
          {hub && (
            <>
              {" "}
              <span className="flex-none rounded-full bg-loam-100 px-2 py-px text-xs font-bold text-loam-600">{hub}</span>
            </>
          )}
        </p>
        {echec && (
          <p role="alert" className="m-0 text-sm text-danger-700">
            Ça n'a pas marché. Réessaie.
          </p>
        )}
      </div>
      <div className="ml-9 flex flex-none items-center gap-3 sm:ml-0" data-testid="tache-gestes-ligne">
      {due && date && (
        <span className={`flex-none text-sm ${enRetard ? "font-bold text-danger-700" : "text-loam-500"}`}>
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
          className={`-m-2 flex h-11 w-11 flex-none items-center justify-center text-xl ${t.prioritaire ? "text-humus-500" : "text-loam-400 hover:text-humus-500"}`}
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
          className="-m-2 flex h-11 w-11 flex-none items-center justify-center text-xl text-loam-500 hover:text-brand-700"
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

function Chargement() {
  return (
    <p role="status" className="text-loam-500">
      Chargement de tes tâches…
    </p>
  );
}

function Echec({ onRetry }: { onRetry: () => void }) {
  return (
    <div role="alert" className="flex flex-wrap items-center gap-3">
      <p className="m-0">Impossible de charger tes tâches.</p>
      <button type="button" onClick={onRetry} className="min-h-11 rounded-lg bg-brand-600 px-4 font-bold text-white">
        Réessayer
      </button>
    </div>
  );
}

function Vide({ children }: { children: ReactNode }) {
  return <p className={`${carte} m-0 py-5 text-loam-600`}>{children}</p>;
}
