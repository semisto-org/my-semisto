import { useMemo, useRef, useState, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import { useAgenda, type Agenda as AgendaData, type Evenement } from "../api/agenda";
import {
  ajouterJours,
  ajouterMois,
  dateLongue,
  dernierDuMois,
  heure,
  jourDe,
  jourSemaineCourt,
  joursEntre,
  lundiDe,
  moisAnnee,
  numeroDuJour,
  plage,
  premierDuMois,
} from "../lib/dates";
import { ouvrirRecording } from "../lib/v1";
import { useFocusALArrivee } from "./projet/annonceDArrivee";

// L'Agenda v2, d'après la maquette : tous les hubs réunis, deux vues (semaine
// et mois), « Tout Semisto » ou « Mon agenda », la légende en deux groupes
// (Hubs, Pôles) qui sert aussi de filtre, et les congés scolaires toujours
// affichés en bandeau. La barre : la période à gauche ; à droite la vue, la
// portée, puis « < Aujourd'hui > » en dernier.
// La vue, la portée et le jour visé vivent dans l'adresse (on peut partager
// « la semaine du 14 décembre, mon agenda »).

type Vue = "semaine" | "mois";
type Scope = "tout" | "moi";

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-3 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const carte = "rounded-2xl border border-loam-900/10 bg-white shadow-sm";
const discret = "m-0 text-sm text-loam-500";

export function Agenda() {
  const [params, setParams] = useSearchParams();
  const vue: Vue = params.get("vue") === "mois" ? "mois" : "semaine";
  const scope: Scope = params.get("scope") === "moi" ? "moi" : "tout";
  const date = /^\d{4}-\d{2}-\d{2}$/.test(params.get("date") ?? "") ? params.get("date")! : null;

  // Le jour visé : celui de l'adresse, sinon aujourd'hui (à Bruxelles).
  const ancre = date ?? jourDe(new Date());
  const [debut, fin] =
    vue === "semaine" ? [lundiDe(ancre), ajouterJours(lundiDe(ancre), 6)] : [lundiDe(premierDuMois(ancre)), ajouterJours(lundiDe(dernierDuMois(ancre)), 6)];
  const agenda = useAgenda(debut, fin, scope);

  const [polesEteints, setPolesEteints] = useState<Set<string>>(new Set());
  const [hubsEteints, setHubsEteints] = useState<Set<number>>(new Set());

  const changer = (modif: Record<string, string | null>) => {
    const suivant = new URLSearchParams(params);
    for (const [cle, valeur] of Object.entries(modif)) {
      if (valeur === null) suivant.delete(cle);
      else suivant.set(cle, valeur);
    }
    setParams(suivant, { replace: true });
  };
  const decaler = (sens: number) =>
    changer({ date: vue === "semaine" ? ajouterJours(lundiDe(ancre), 7 * sens) : ajouterMois(ancre, sens) });

  const donnees = agenda.data;
  const visibles = useMemo(
    () => (donnees?.evenements ?? []).filter((e) => !polesEteints.has(e.pole) && !hubsEteints.has(e.hub_id)),
    [donnees, polesEteints, hubsEteints],
  );
  const filtre = polesEteints.size + hubsEteints.size > 0;
  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  const nomDuHub = (id: number) => (plusieursHubs ? (donnees?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const aujourdhui = donnees?.date ?? jourDe(new Date());
  // Arrivée depuis le composer (créé, modifié, supprimé) ou par un lien : le
  // bouton cliqué a disparu, le focus irait sur BODY ; le H1 le prend.
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(donnees ? "agenda" : null, h1);

  return (
    <div className="flex max-w-[1280px] flex-col gap-5 pb-10">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
          Agenda
        </h1>
        <div className="flex flex-wrap items-center gap-2">
          <Link to="/meetings" className={`${bouton} border border-loam-900/20 bg-white px-4 text-loam-900 no-underline`}>
            Réunions
          </Link>
          <Link to="/events/new" className={`${bouton} gap-2 bg-brand-600 px-4 text-white no-underline`}>
            <span aria-hidden="true">+</span>Nouvel événement
          </Link>
        </div>
      </header>

      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 className="m-0 text-2xl font-black text-brand-800" aria-live="polite">
          {vue === "semaine" ? plage(debut, fin) : moisAnnee(ancre)}
        </h2>
        <div className="flex flex-wrap items-center gap-2">
          <Bascule
            nom="Vue"
            options={[
              ["semaine", "Semaine"],
              ["mois", "Mois"],
            ]}
            valeur={vue}
            surChoix={(v) => changer({ vue: v === "semaine" ? null : v })}
          />
          <Bascule
            nom="Portée"
            options={[
              ["tout", "Tout Semisto"],
              ["moi", "Mon agenda"],
            ]}
            valeur={scope}
            surChoix={(v) => changer({ scope: v === "tout" ? null : v })}
          />
          <div role="group" aria-label="Période" className="flex items-center gap-1">
            <button type="button" onClick={() => decaler(-1)} aria-label={vue === "semaine" ? "Semaine précédente" : "Mois précédent"} className={`${bouton} w-11 border border-loam-900/15 bg-white text-loam-700`}>
              <span aria-hidden="true">‹</span>
            </button>
            <button type="button" onClick={() => changer({ date: null })} className={`${bouton} border border-loam-900/15 bg-white text-loam-700`}>
              Aujourd'hui
            </button>
            <button type="button" onClick={() => decaler(1)} aria-label={vue === "semaine" ? "Semaine suivante" : "Mois suivant"} className={`${bouton} w-11 border border-loam-900/15 bg-white text-loam-700`}>
              <span aria-hidden="true">›</span>
            </button>
          </div>
        </div>
      </div>

      {donnees && (
        <Legende
          donnees={donnees}
          plusieursHubs={plusieursHubs}
          polesEteints={polesEteints}
          hubsEteints={hubsEteints}
          basculerPole={(k) => setPolesEteints((s) => bascule(s, k))}
          basculerHub={(id) => setHubsEteints((s) => bascule(s, id))}
        />
      )}
      {filtre && (
        <p role="status" className="m-0 flex flex-wrap items-center gap-2 rounded-xl bg-humus-100 px-4 py-2 text-sm text-humus-700">
          Vue filtrée : {donnees ? donnees.evenements.length - visibles.length : 0} événement(s) masqué(s).
          <button type="button" className="min-h-11 font-bold underline" onClick={() => (setPolesEteints(new Set()), setHubsEteints(new Set()))}>
            Tout afficher
          </button>
        </p>
      )}

      {donnees?.conges.map((c) => (
        <p key={`${c.hub_id}-${c.du}`} className="m-0 rounded-xl bg-brand-50 px-4 py-2 text-sm font-bold text-brand-800">
          {c.label ?? "Congé scolaire"}, {c.du === c.au ? `le ${dateLongue(c.du).toLowerCase()}` : `du ${plage(c.du, c.au)}`}
          {nomDuHub(c.hub_id) && <span className="font-normal"> ({nomDuHub(c.hub_id)})</span>}
        </p>
      ))}

      {agenda.isPending ? (
        <p role="status" className="text-loam-500">
          Chargement de l'agenda…
        </p>
      ) : agenda.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger l'agenda.</p>
          <button type="button" onClick={() => void agenda.refetch()} className={`${bouton} bg-brand-600 px-4 text-white`}>
            Réessayer
          </button>
        </div>
      ) : vue === "semaine" ? (
        <Semaine jours={joursEntre(debut, fin)} donnees={donnees!} evenements={visibles} aujourdhui={aujourdhui} nomDuHub={nomDuHub} />
      ) : (
        <Mois ancre={ancre} jours={joursEntre(debut, fin)} donnees={donnees!} evenements={visibles} aujourdhui={aujourdhui} nomDuHub={nomDuHub} />
      )}
    </div>
  );
}

function bascule<T>(s: Set<T>, v: T): Set<T> {
  const n = new Set(s);
  if (n.has(v)) n.delete(v);
  else n.add(v);
  return n;
}

function Bascule<T extends string>({ nom, options, valeur, surChoix }: { nom: string; options: [T, string][]; valeur: T; surChoix: (v: T) => void }) {
  return (
    <div role="group" aria-label={nom} className="flex gap-1 rounded-xl bg-loam-100 p-1">
      {options.map(([v, libelle]) => (
        <button
          key={v}
          type="button"
          aria-pressed={valeur === v}
          onClick={() => surChoix(v)}
          className={`${bouton} min-h-10 ${valeur === v ? "bg-white text-brand-800 shadow-sm" : "text-loam-600 hover:text-brand-800"}`}
        >
          {libelle}
        </button>
      ))}
    </div>
  );
}

function Legende({
  donnees,
  plusieursHubs,
  polesEteints,
  hubsEteints,
  basculerPole,
  basculerHub,
}: {
  donnees: AgendaData;
  plusieursHubs: boolean;
  polesEteints: Set<string>;
  hubsEteints: Set<number>;
  basculerPole: (k: string) => void;
  basculerHub: (id: number) => void;
}) {
  if (donnees.poles.length === 0 && !plusieursHubs) return null;
  const pastille = (allumee: boolean) =>
    `inline-flex min-h-11 items-center gap-2 rounded-full border px-3 text-sm font-bold ${allumee ? "border-loam-900/15 bg-white text-loam-800" : "border-dashed border-loam-400 bg-transparent text-loam-600 line-through"}`;
  return (
    <div className="flex flex-wrap items-center gap-x-6 gap-y-2">
      {plusieursHubs && (
        <div role="group" aria-label="Hubs affichés" className="flex flex-wrap items-center gap-2">
          <span className="text-sm font-bold text-loam-600">Hubs</span>
          {donnees.hubs.map((h) => (
            <button key={h.id} type="button" aria-pressed={!hubsEteints.has(h.id)} onClick={() => basculerHub(h.id)} className={pastille(!hubsEteints.has(h.id))}>
              {h.name}
            </button>
          ))}
        </div>
      )}
      {donnees.poles.length > 0 && (
        <div role="group" aria-label="Pôles affichés" className="flex flex-wrap items-center gap-2">
          <span className="text-sm font-bold text-loam-600">Pôles</span>
          {donnees.poles.map((p) => (
            <button key={p.key} type="button" aria-pressed={!polesEteints.has(p.key)} onClick={() => basculerPole(p.key)} className={pastille(!polesEteints.has(p.key))}>
              <span aria-hidden="true" className="h-2.5 w-2.5 rounded-full" style={{ background: p.color }} />
              {p.label}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

type NomDuHub = (id: number) => string | null;

// Les jours couverts par un événement (un stage de trois jours tombe sur les trois).
function joursDe(e: Evenement): [string, string] {
  const du = jourDe(e.starts_at);
  const au = e.ends_at ? jourDe(e.ends_at) : du;
  return [du, au < du ? du : au];
}

function parJour(evenements: Evenement[], jours: string[]) {
  const map = new Map<string, Evenement[]>(jours.map((j) => [j, []]));
  for (const e of evenements) {
    const [du, au] = joursDe(e);
    for (const j of jours) if (j >= du && j <= au) map.get(j)!.push(e);
  }
  for (const liste of map.values()) liste.sort((a, b) => Number(b.all_day) - Number(a.all_day) || a.starts_at.localeCompare(b.starts_at));
  return map;
}

function couleurDe(donnees: AgendaData, e: Evenement) {
  return donnees.poles.find((p) => p.key === e.pole)?.color ?? "#5b5781";
}

function Semaine({ jours, donnees, evenements, aujourdhui, nomDuHub }: { jours: string[]; donnees: AgendaData; evenements: Evenement[]; aujourdhui: string; nomDuHub: NomDuHub }) {
  const map = parJour(evenements, jours);
  const vide = evenements.length === 0 && donnees.anniversaires.length === 0;
  return (
    <div className="flex flex-col gap-3">
      {vide && <p className={`${carte} m-0 px-6 py-5 text-loam-600`}>{donnees.scope === "moi" ? "Rien à ton agenda cette semaine." : "Aucun événement cette semaine."}</p>}
      {jours.map((j) => (
        <Jour key={j} jour={j} evenements={map.get(j)!} donnees={donnees} aujourdhui={aujourdhui} nomDuHub={nomDuHub} masquerVide={vide} />
      ))}
    </div>
  );
}

function Jour({
  jour,
  evenements,
  donnees,
  aujourdhui,
  nomDuHub,
  masquerVide = false,
}: {
  jour: string;
  evenements: Evenement[];
  donnees: AgendaData;
  aujourdhui: string;
  nomDuHub: NomDuHub;
  masquerVide?: boolean;
}) {
  const anniversaires = donnees.anniversaires.filter((a) => a.date === jour);
  const conge = donnees.conges.some((c) => jour >= c.du && jour <= c.au);
  if (masquerVide && evenements.length === 0 && anniversaires.length === 0) return null;
  const estAujourdhui = jour === aujourdhui;
  return (
    <section aria-label={dateLongue(jour)} className={`${carte} px-5 py-3 ${conge ? "bg-brand-50/60" : ""} ${estAujourdhui ? "ring-2 ring-brand-600" : ""}`}>
      <h3 className="m-0 flex flex-wrap items-baseline gap-2 text-base font-black text-brand-800">
        {dateLongue(jour)}
        {estAujourdhui && <span className="rounded-full bg-brand-600 px-2 py-px text-xs font-bold text-white">Aujourd'hui</span>}
        {conge && <span className="text-xs font-bold text-brand-700">Congé scolaire</span>}
      </h3>
      {anniversaires.map((a) => (
        <p key={a.name} className={`${discret} pt-1`}>
          Anniversaire de {a.name}
        </p>
      ))}
      {evenements.length === 0 && anniversaires.length === 0 && <p className={`${discret} pt-1`}>Rien de prévu.</p>}
      <ul className="m-0 list-none p-0">
        {evenements.map((e) => (
          <LigneEvenement key={e.id} e={e} jour={jour} couleur={couleurDe(donnees, e)} pole={donnees.poles.find((p) => p.key === e.pole)?.label ?? ""} hub={nomDuHub(e.hub_id)} />
        ))}
      </ul>
    </section>
  );
}

function horaire(e: Evenement, jour: string): string {
  const [du, au] = joursDe(e);
  if (e.all_day) return "Journée";
  if (jour > du && jour < au) return "Journée";
  if (jour > du) return e.ends_at ? `Jusqu'à ${heure(e.ends_at)}` : "Suite";
  if (au > du) return heure(e.starts_at);
  return e.ends_at ? `${heure(e.starts_at)} à ${heure(e.ends_at)}` : heure(e.starts_at);
}

function LienEvenement({ e, children, className }: { e: Evenement; children: ReactNode; className?: string }) {
  if (e.openable) {
    return (
      <a href={ouvrirRecording(e.id)} className={className}>
        {children}
      </a>
    );
  }
  if (e.website_url) {
    return (
      <a href={e.website_url} className={className} target="_blank" rel="noreferrer noopener">
        {children}
        <span className="sr-only"> (page de l'activité, nouvel onglet)</span>
      </a>
    );
  }
  return <span className={className}>{children}</span>;
}

function LigneEvenement({ e, jour, couleur, pole, hub }: { e: Evenement; jour: string; couleur: string; pole: string; hub: string | null }) {
  return (
    <li className={`flex items-start gap-3 border-t border-loam-900/10 py-2.5 first:border-t-0`}>
      <span className="w-24 flex-none pt-0.5 text-sm font-bold text-loam-600 tabular-nums">{horaire(e, jour)}</span>
      <span aria-hidden="true" className="mt-1.5 h-2.5 w-2.5 flex-none rounded-full" style={{ background: couleur }} />
      <div className="min-w-0 flex-1">
        <p className={`m-0 font-bold ${e.cancelled ? "text-loam-500 line-through" : e.archived ? "text-loam-600" : ""}`}>
          {e.cancelled && <span className="sr-only">Annulé : </span>}
          <LienEvenement e={e} className={`${e.archived && !e.cancelled ? "text-loam-600" : e.cancelled ? "text-loam-500" : "text-loam-900"} no-underline hover:underline`}>
            {e.title}
          </LienEvenement>
        </p>
        <p className={`${discret} flex flex-wrap items-center gap-x-2`}>
          <span className="min-w-0 truncate">{[e.location, e.project].filter(Boolean).join(" · ")}</span>
          <span className="sr-only">{`Pôle ${pole}.`}</span>
          {hub && <span className="flex-none rounded-full bg-loam-100 px-2 py-px text-xs font-bold text-loam-600">{hub}</span>}
          {e.cancelled && <span aria-hidden="true" className="flex-none rounded-full bg-danger-100 px-2 py-px text-xs font-bold text-danger-700">Annulé</span>}
          {e.archived && <span className="flex-none rounded-full bg-loam-100 px-2 py-px text-xs font-bold text-loam-700">Projet archivé</span>}
          {e.mine && !e.cancelled && <span className="flex-none rounded-full bg-brand-100 px-2 py-px text-xs font-bold text-brand-800">Tu y participes</span>}
          {e.organizes && !e.mine && <span className="flex-none rounded-full bg-brand-100 px-2 py-px text-xs font-bold text-brand-800">Tu organises</span>}
        </p>
      </div>
    </li>
  );
}

const MAX_PAR_CASE = 3;

function Mois({
  ancre,
  jours,
  donnees,
  evenements,
  aujourdhui,
  nomDuHub,
}: {
  ancre: string;
  jours: string[];
  donnees: AgendaData;
  evenements: Evenement[];
  aujourdhui: string;
  nomDuHub: NomDuHub;
}) {
  const map = parJour(evenements, jours);
  const mois = ancre.slice(0, 7);
  const [choisi, setChoisi] = useState<string>(aujourdhui.slice(0, 7) === mois ? aujourdhui : `${mois}-01`);
  const jourChoisi = choisi.slice(0, 7) === mois ? choisi : `${mois}-01`;
  return (
    <div className="flex flex-col gap-4">
      <div className={`${carte} overflow-hidden`}>
        <div className="grid grid-cols-7 border-b border-loam-900/10 bg-loam-50" aria-hidden="true">
          {jours.slice(0, 7).map((j) => (
            <span key={j} className="px-2 py-2 text-center text-xs font-bold uppercase text-loam-500">
              {jourSemaineCourt(j)}
            </span>
          ))}
        </div>
        <div className="grid grid-cols-7">
          {jours.map((j) => {
            const liste = map.get(j)!;
            const horsMois = j.slice(0, 7) !== mois;
            const conge = donnees.conges.some((c) => j >= c.du && j <= c.au);
            const anniv = donnees.anniversaires.some((a) => a.date === j);
            const total = liste.length;
            const nom = `${dateLongue(j)}, ${total === 0 ? "rien de prévu" : `${total} événement${total > 1 ? "s" : ""}`}${conge ? ", congé scolaire" : ""}${anniv ? ", anniversaire" : ""}`;
            return (
              <button
                key={j}
                type="button"
                onClick={() => setChoisi(j)}
                aria-pressed={j === jourChoisi}
                aria-label={nom}
                className={`flex min-h-16 flex-col items-stretch gap-0.5 border-b border-r border-loam-900/10 p-1 text-left align-top focus-visible:outline-4 focus-visible:-outline-offset-4 focus-visible:outline-humus-500 sm:min-h-28 sm:p-1.5 ${conge ? "bg-brand-50/70" : "bg-white"} ${j === jourChoisi ? "outline-2 -outline-offset-2 outline-brand-600" : ""}`}
              >
                <span
                  className={`inline-flex h-6 w-6 items-center justify-center self-start rounded-full text-xs font-bold ${j === aujourdhui ? "bg-encre text-white" : horsMois ? "text-loam-400" : "text-loam-800"}`}
                >
                  {numeroDuJour(j)}
                </span>
                {/* Mobile : des points ; plus large : les titres. */}
                <span aria-hidden="true" className="flex flex-wrap gap-0.5 sm:hidden">
                  {liste.slice(0, 4).map((e) => (
                    <span key={e.id} className="h-1.5 w-1.5 rounded-full" style={{ background: couleurDe(donnees, e) }} />
                  ))}
                </span>
                <span aria-hidden="true" className="hidden flex-col gap-0.5 sm:flex">
                  {liste.slice(0, MAX_PAR_CASE).map((e) => (
                    <span key={e.id} className={`truncate rounded px-1 text-xs ${e.cancelled ? "line-through opacity-60" : ""}`} style={{ background: `${couleurDe(donnees, e)}1f` }}>
                      {!e.all_day && jourDe(e.starts_at) === j && <span className="font-bold">{heure(e.starts_at)} </span>}
                      {e.title}
                    </span>
                  ))}
                  {total > MAX_PAR_CASE && <span className="px-1 text-xs font-bold text-loam-600">+{total - MAX_PAR_CASE}</span>}
                </span>
              </button>
            );
          })}
        </div>
      </div>
      <Jour jour={jourChoisi} evenements={map.get(jourChoisi) ?? []} donnees={donnees} aujourdhui={aujourdhui} nomDuHub={nomDuHub} />
    </div>
  );
}
