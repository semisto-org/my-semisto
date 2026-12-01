import { useId, useMemo, useState, type ReactNode } from "react";
import { useSearchParams } from "react-router";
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
import { ecartEnJours, echeance } from "../lib/dates";
import { ouvrirProjet, ouvrirRecording, V1 } from "../lib/v1";

// « Mes tâches » v2, d'après la maquette du canevas. Tous hubs fusionnés :
// chaque ligne porte son hub quand on en a plusieurs. Quatre vues :
//   • Ma journée : en retard, aujourd'hui, puis ce que j'ai étoilé ;
//   • Toutes : par échéance ;
//   • Assignées par moi : par personne ;
//   • Terminées : les plus récentes.
// Cocher et étoiler passent par les gestes de la spine (api/myTasks.ts).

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
  const [texte, setTexte] = useState("");
  const [hub, setHub] = useState<string>("");
  const [projet, setProjet] = useState("");

  const ouvertes = useOuvertes();
  const terminees = useTerminees(vue === "terminees");
  const confiees = useConfiees(vue === "confiees");

  const hubs: HubRef[] = ouvertes.data?.hubs ?? [];
  const date = ouvertes.data?.date ?? new Date().toISOString().slice(0, 10);

  const garde = useMemo(() => {
    const q = texte.trim().toLowerCase();
    const p = projet.trim().toLowerCase();
    return (l: Ligne) => {
      if (hub && String(hubDe(l)) !== hub) return false;
      const t = l.kind === "tache" ? l.t : null;
      if (p && !(t?.project ?? "").toLowerCase().includes(p)) return false;
      if (!q) return true;
      return [titreDe(l), t?.project, t?.list].some((s) => (s ?? "").toLowerCase().includes(q));
    };
  }, [texte, hub, projet]);

  const lignesOuvertes: Ligne[] = useMemo(
    () => [
      ...(ouvertes.data?.taches ?? []).map((t) => ({ kind: "tache" as const, t })),
      ...(ouvertes.data?.rappels ?? []).map((r) => ({ kind: "rappel" as const, r })),
    ],
    [ouvertes.data],
  );
  const filtrees = lignesOuvertes.filter(garde);
  const duJour = filtrees.filter((l) => estDuJour(l, date));

  const projets = useMemo(
    () => [...new Set((ouvertes.data?.taches ?? []).map((t) => t.project).filter((p): p is string => !!p))].sort((a, b) => a.localeCompare(b, "fr")),
    [ouvertes.data],
  );
  const nomDuHub = (id: number | null) => (hubs.length > 1 && id ? (hubs.find((h) => h.id === id)?.name ?? null) : null);
  const listeProjets = useId();

  return (
    <div className="flex max-w-[1120px] flex-col gap-6 pb-10">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600">Mes tâches</h1>
        <a href={V1.mesTaches} className="inline-flex min-h-11 items-center gap-2 rounded-lg bg-brand-600 px-4 font-bold text-white no-underline">
          <span aria-hidden="true">+</span>Nouvelle tâche
        </a>
      </header>

      <nav aria-label="Vues de mes tâches" className="flex flex-wrap gap-1 rounded-xl bg-loam-100 p-1">
        {VUES.map((v) => (
          <button
            key={v.id}
            type="button"
            aria-pressed={vue === v.id}
            onClick={() => setParams(v.id === "jour" ? {} : { vue: v.id }, { replace: true })}
            className={`min-h-11 rounded-lg px-4 text-[15px] font-bold ${vue === v.id ? "bg-white text-brand-800 shadow-sm" : "text-loam-600 hover:text-brand-800"}`}
          >
            {v.label}
            {v.id === "jour" && ouvertes.data && <span className="ml-1.5 text-loam-500">{lignesOuvertes.filter((l) => estDuJour(l, date)).length}</span>}
            {v.id === "toutes" && ouvertes.data && <span className="ml-1.5 text-loam-500">{lignesOuvertes.length}</span>}
          </button>
        ))}
      </nav>

      {(vue === "jour" || vue === "toutes") && (
        <div className="flex flex-wrap gap-2" role="search">
          <label className="sr-only" htmlFor="filtre-texte">
            Filtrer
          </label>
          <input id="filtre-texte" type="search" placeholder="Filtrer" value={texte} onChange={(e) => setTexte(e.target.value)} className={`${champ} min-w-0 flex-1 basis-full sm:basis-0`} />
          {hubs.length > 1 && (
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
          <label className="sr-only" htmlFor="filtre-projet">
            Projet
          </label>
          <input id="filtre-projet" list={listeProjets} placeholder="Tous les projets" value={projet} onChange={(e) => setProjet(e.target.value)} className={`${champ} min-w-0 flex-1 sm:max-w-xs`} />
          <datalist id={listeProjets}>
            {projets.map((p) => (
              <option key={p} value={p} />
            ))}
          </datalist>
        </div>
      )}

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
        ) : confiees.data.groupes.length === 0 ? (
          <Vide>Tu n'as confié aucune tâche en cours.</Vide>
        ) : (
          confiees.data.groupes.map((g) => (
            <Groupe key={g.person.id} titre={g.person.name}>
              {g.taches.map((t) => (
                <LigneTache key={`t${t.id}`} ligne={{ kind: "tache", t }} date={confiees.data.date} hub={nomDuHub(t.hub_id)} lectureSeule />
              ))}
            </Groupe>
          ))
        )
      ) : terminees.isPending ? (
        <Chargement />
      ) : terminees.isError ? (
        <Echec onRetry={() => void terminees.refetch()} />
      ) : (
        <Terminees taches={terminees.data.taches} rappels={terminees.data.rappels} nomDuHub={nomDuHub} />
      )}
    </div>
  );
}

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

function Terminees({ taches, rappels, nomDuHub }: { taches: Tache[]; rappels: Rappel[]; nomDuHub: NomDuHub }) {
  const lignes: Ligne[] = [...taches.map((t) => ({ kind: "tache" as const, t })), ...rappels.map((r) => ({ kind: "rappel" as const, r }))].sort((a, b) =>
    String((b.kind === "tache" ? b.t.completed_at : b.r.completed_at) ?? "").localeCompare(String((a.kind === "tache" ? a.t.completed_at : a.r.completed_at) ?? "")),
  );
  if (lignes.length === 0) return <Vide>Aucune tâche terminée pour l'instant.</Vide>;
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

  const surCocher = () => {
    if (ligne.kind === "tache") cocher.mutate({ id: ligne.t.id, hubId: ligne.t.hub_id, fait: true });
    else cocherRappel.mutate({ id: ligne.r.id, hubId: ligne.r.hub_id, fait: true });
  };

  return (
    <div className="flex items-center gap-3 border-t border-loam-900/10 py-2.5 first:border-t-0 [h2+&]:border-t-0">
      {peutCocher ? (
        <button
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
      <div className="min-w-0 flex-1">
        <p className={`m-0 font-bold ${cochee ? "text-loam-500 line-through" : ""}`}>
          {t ? (
            <a href={ouvrirRecording(t.id)} className="text-loam-900 no-underline hover:underline">
              {titre}
            </a>
          ) : (
            titre
          )}
        </p>
        <p className={`${discret} truncate`}>
          {ligne.kind === "rappel" && <span className="mr-1 rounded-full bg-humus-100 px-2 py-px text-xs font-bold text-humus-700">Rappel</span>}
          {t?.project && t.project_id && (
            <a href={ouvrirProjet(t.project_id)} className="text-loam-500">
              {t.project}
            </a>
          )}
          {t?.list ? ` · ${t.list}` : ""}
          {hub && (
            <>
              {" "}
              <span className="ml-1 rounded-full bg-loam-100 px-2 py-px text-xs font-bold text-loam-600">{hub}</span>
            </>
          )}
        </p>
        {echec && (
          <p role="alert" className="m-0 text-sm text-danger-700">
            Ça n'a pas marché. Réessaie.
          </p>
        )}
      </div>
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
          className={`-m-2 flex h-11 w-11 flex-none items-center justify-center text-xl ${t.prioritaire ? "text-humus-500" : "text-loam-300 hover:text-humus-500"}`}
        >
          <span aria-hidden="true">★</span>
        </button>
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
