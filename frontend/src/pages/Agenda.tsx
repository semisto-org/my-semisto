import { useMemo, useRef, useState, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import { useAgenda, useFiltresAgenda, type Affiche, type Agenda as AgendaData, type Evenement, type TacheDatee } from "../api/agenda";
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
import { phraseDeSaison } from "../lib/saisons";
import { useAnnouncer } from "../lib/announce";
import { AVenir } from "./agenda/AVenir";
import { lireAdresse } from "./agenda/adresse";
import { ChoixDePersonne, ChoixDeProjets, FiltreTexte, projetsConnus } from "./agenda/Filtres";
import { useFocusALArrivee } from "./projet/annonceDArrivee";
import "../styles/espace-membre.css";

// L'Agenda v2, d'après la maquette : tous les hubs réunis, deux vues (semaine
// et mois), « Tout le collectif » (le défaut) ou « Ce qui me concerne », les
// congés scolaires et les anniversaires. Il porte tout ce que le calendrier v1
// savait faire : la couche des tâches datées, « Voir l'agenda de… » (une
// personne), le filtre texte, les projets et les favoris, les pastilles de pôle
// avec leur compteur, le bandeau « Vue filtrée », « À venir » avec l'abonnement
// iCal, l'événement en cours mis en avant, « + Ajouter » sur chaque jour, et la
// phrase de saison (« Carnet de saison »). Les pôles et les hubs se
// filtrent à l'écran ; tout le reste est dit au serveur, qui ne donne jamais plus
// que ce que la personne lit.
// La vue, la portée, les filtres et le jour visé vivent dans l'adresse (on peut
// partager « la semaine du 14 décembre, la semaine de Louis »).

type Scope = "tout" | "moi";

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-3 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const carte = "rounded-2xl border border-loam-900/10 bg-white shadow-sm";
const discret = "m-0 text-sm text-loam-500";
const garamond = "font-[family-name:var(--font-display)]";

export function Agenda() {
  const [params, setParams] = useSearchParams();
  const { vue, date, filtres, poles: polesLits } = lireAdresse(params);
  const scope: Scope = filtres.scope;

  // Le jour visé : celui de l'adresse, sinon aujourd'hui (à Bruxelles).
  const ancre = date ?? jourDe(new Date());
  const [debut, fin] =
    vue === "semaine" ? [lundiDe(ancre), ajouterJours(lundiDe(ancre), 6)] : [lundiDe(premierDuMois(ancre)), ajouterJours(lundiDe(dernierDuMois(ancre)), 6)];
  const agenda = useAgenda(debut, fin, filtres);
  const choix = useFiltresAgenda();
  const [annonce, annoncer] = useAnnouncer();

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
  const toutesLesCles = useMemo(() => (donnees?.poles ?? []).map((p) => p.key), [donnees]);
  const estLit = (cle: string) => polesLits === null || polesLits.includes(cle);
  const basculerPole = (cle: string) => {
    const lits = polesLits ?? toutesLesCles;
    const suivants = estLit(cle) ? lits.filter((k) => k !== cle) : [...lits, cle];
    // Aucune pastille éteinte, ou toutes éteintes : « tous les pôles ».
    const tous = suivants.length === 0 || toutesLesCles.every((k) => suivants.includes(k));
    changer({ poles: tous ? null : suivants.join(",") });
  };
  const visibles = useMemo(
    () => (donnees?.evenements ?? []).filter((e) => (polesLits === null || polesLits.includes(e.pole)) && !hubsEteints.has(e.hub_id)),
    [donnees, polesLits, hubsEteints],
  );
  const tachesVisibles = useMemo(
    () => (donnees?.taches ?? []).filter((t) => (polesLits === null || polesLits.includes(t.pole)) && !hubsEteints.has(t.hub_id)),
    [donnees, polesLits, hubsEteints],
  );
  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  const nomDuHub = (id: number) => (plusieursHubs ? (donnees?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const aujourdhui = donnees?.date ?? jourDe(new Date());
  const afficheEvenements = (donnees?.show ?? "events") !== "tasks";

  // Le compteur de chaque pastille : les événements de la période affichée (le mois, ou la semaine), sous tous les
  // filtres sauf celui des pôles.
  const [debutCompte, finCompte] = vue === "mois" ? [premierDuMois(ancre), dernierDuMois(ancre)] : [debut, fin];
  const compteurs = useMemo(() => {
    const n = new Map<string, number>();
    for (const e of donnees?.evenements ?? []) {
      if (hubsEteints.has(e.hub_id)) continue;
      const [du, au] = joursDe(e);
      if (au < debutCompte || du > finCompte) continue;
      n.set(e.pole, (n.get(e.pole) ?? 0) + 1);
    }
    return n;
  }, [donnees, hubsEteints, debutCompte, finCompte]);

  // Les filtres qui RETIRENT des événements, dits en clair : « Vue filtrée ».
  const filtresActifs: string[] = [];
  if (scope === "moi") filtresActifs.push("Ce qui me concerne");
  if (filtres.personne) {
    const nom = choix.data?.personnes.find((p) => String(p.id) === filtres.personne)?.name;
    filtresActifs.push(`Agenda de ${nom ?? "cette personne"}`);
  }
  if (polesLits) filtresActifs.push(`Pôles : ${polesLits.map((k) => donnees?.poles.find((p) => p.key === k)?.label ?? k).join(", ")}`);
  if (filtres.favoris) filtresActifs.push("Projets favoris");
  if (filtres.projets.length > 0) {
    const n = projetsConnus(filtres.projets, choix.data);
    filtresActifs.push(`${n} projet${n > 1 ? "s" : ""} sur ${choix.data?.projets.length ?? "…"}`);
  }
  if (filtres.q) filtresActifs.push(`Recherche « ${filtres.q} »`);
  if (hubsEteints.size > 0) filtresActifs.push(`Hubs : ${(donnees?.hubs ?? []).filter((h) => !hubsEteints.has(h.id)).map((h) => h.name).join(", ") || "aucun"}`);
  // Arrivée depuis le composer (créé, modifié, supprimé) ou par un lien : le
  // bouton cliqué a disparu, le focus irait sur BODY ; le H1 le prend.
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(donnees ? "agenda" : null, h1);

  const masques = donnees ? Math.max(donnees.total - visibles.length, 0) : 0;
  const toutAfficher = () => {
    setHubsEteints(new Set());
    changer({ scope: null, personne: null, q: null, projets: null, favoris: null, poles: null });
    annoncer("Tous les événements sont affichés.");
    // Le bandeau disparaît avec son bouton : le focus passe au titre, jamais sur BODY.
    h1.current?.focus();
  };

  const choisirProjets = (projets: number[], favoris: boolean) => changer({ projets: projets.length > 0 ? projets.join(",") : null, favoris: favoris ? "1" : null });

  // « Carnet de saison » : la saison du mois ou de la semaine affichés ; la période en cours lit le jour même.
  const refSaison = aujourdhui >= debutCompte && aujourdhui <= finCompte ? aujourdhui : vue === "mois" ? ajouterJours(premierDuMois(ancre), 14) : ajouterJours(debut, 3);
  const couleurDe = (cle: string) => donnees?.poles.find((p) => p.key === cle)?.color ?? "#5b5781";

  return (
    <div className="flex max-w-[1280px] flex-col gap-5 pb-10">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
          Agenda
        </h1>
        <div className="flex flex-wrap items-center gap-2">
          <Link to="/meetings" className={`${bouton} border border-loam-900/20 bg-white px-4 text-loam-900 no-underline`}>
            Types de réunions
          </Link>
          <Link to="/events/new" className={`${bouton} gap-2 bg-brand-600 px-4 text-white no-underline`}>
            <span aria-hidden="true">+</span>Nouvel événement
          </Link>
        </div>
      </header>

      <div className="flex flex-col gap-1">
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
              surChoix={(v) => changer({ vue: v === "mois" ? null : v })}
            />
            <Bascule<Affiche>
              nom="Afficher"
              options={[
                ["events", "Événements"],
                ["tasks", "Tâches"],
                ["events_tasks", "Événements et tâches"],
              ]}
              valeur={donnees?.show ?? filtres.show ?? "events"}
              surChoix={(v) => changer({ show: v })}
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
              <AllerAuMois ancre={ancre} surChoix={(date) => changer({ date })} />
            </div>
          </div>
        </div>
        <p className="m-0 flex items-center gap-1.5 text-sm text-loam-600" data-testid="agenda-saison">
          <span aria-hidden="true" className="text-humus-500">❦</span>
          {phraseDeSaison(refSaison)}
        </p>
      </div>

      <div className="flex flex-wrap items-center gap-2" role="group" aria-label="Filtres de l'agenda">
        <Bascule
          nom="Portée"
          options={[
            ["tout", "Tout le collectif"],
            ["moi", "Ce qui me concerne"],
          ]}
          valeur={filtres.personne ? (null as unknown as Scope) : scope}
          surChoix={(v) => changer({ scope: v === "tout" ? null : v, personne: null })}
        />
        {donnees && (
          <Legende
            donnees={donnees}
            plusieursHubs={plusieursHubs}
            estLit={estLit}
            compteurs={compteurs}
            hubsEteints={hubsEteints}
            basculerPole={basculerPole}
            basculerHub={(id) => setHubsEteints((s) => bascule(s, id))}
          />
        )}
        <ChoixDePersonne choix={choix.data} valeur={filtres.personne} surChoix={(id) => changer({ personne: id, scope: null })} />
        <FiltreTexte valeur={filtres.q} surChoix={(q) => changer({ q })} />
        <ChoixDeProjets choix={choix.data} donnees={donnees} filtres={filtres} plusieursHubs={plusieursHubs} nomDuHub={nomDuHub} surChoix={choisirProjets} />
      </div>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {filtresActifs.length > 0 && (
        <p role="status" data-testid="agenda-filtre" className="m-0 flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl border border-humus-300 bg-humus-100 px-4 py-2 text-sm text-humus-700">
          <span className="font-bold">Vue filtrée</span>
          <span>{filtresActifs.join(" · ")}</span>
          {afficheEvenements && donnees && (
            <span>({masques === 0 ? "aucun événement masqué" : masques === 1 ? "1 événement masqué" : `${masques} événements masqués`})</span>
          )}
          <button type="button" className="min-h-11 font-bold underline" onClick={toutAfficher}>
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
        <Semaine jours={joursEntre(debut, fin)} donnees={donnees!} evenements={visibles} taches={tachesVisibles} aujourdhui={aujourdhui} nomDuHub={nomDuHub} />
      ) : (
        <Mois ancre={ancre} jours={joursEntre(debut, fin)} donnees={donnees!} evenements={visibles} taches={tachesVisibles} aujourdhui={aujourdhui} nomDuHub={nomDuHub} />
      )}

      {donnees && <AVenir donnees={donnees} couleurDe={couleurDe} nomDuHub={nomDuHub} polesLits={polesLits} hubsEteints={hubsEteints} />}
    </div>
  );
}

function bascule<T>(s: Set<T>, v: T): Set<T> {
  const n = new Set(s);
  if (n.has(v)) n.delete(v);
  else n.add(v);
  return n;
}

function Bascule<T extends string>({ nom, options, valeur, surChoix }: { nom: string; options: [T, string][]; valeur: T | null; surChoix: (v: T) => void }) {
  return (
    <div role="group" aria-label={nom} className="flex flex-wrap gap-1 rounded-xl bg-loam-100 p-1">
      {options.map(([v, libelle]) => (
        <button
          key={v}
          type="button"
          aria-pressed={valeur === v}
          onClick={() => surChoix(v)}
          className={`${bouton} ${valeur === v ? "bg-white text-brand-800 shadow-sm" : "text-loam-600 hover:text-brand-800"}`}
        >
          {libelle}
        </button>
      ))}
    </div>
  );
}

// Hubs et pôles : des pastilles qui filtrent. Pleine = allumée, pointillée = éteinte ; le compteur d'un pôle dit
// ses événements de la période (une pastille éteinte garde son compteur : c'est ce qu'on rallumerait).
function Legende({
  donnees,
  plusieursHubs,
  estLit,
  compteurs,
  hubsEteints,
  basculerPole,
  basculerHub,
}: {
  donnees: AgendaData;
  plusieursHubs: boolean;
  estLit: (cle: string) => boolean;
  compteurs: Map<string, number>;
  hubsEteints: Set<number>;
  basculerPole: (k: string) => void;
  basculerHub: (id: number) => void;
}) {
  if (donnees.poles.length === 0 && !plusieursHubs) return null;
  const pastille = (allumee: boolean) =>
    `inline-flex min-h-11 items-center gap-2 rounded-full border px-3 text-sm font-bold ${allumee ? "border-loam-900/15 bg-white text-loam-800" : "border-dashed border-loam-400 bg-transparent text-loam-600 line-through"}`;
  return (
    <>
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
        <div role="group" aria-label="Pôles affichés" className="flex flex-wrap items-center gap-2" data-testid="agenda-poles">
          <span className="text-sm font-bold text-loam-600">Pôles</span>
          {donnees.poles.map((p) => {
            const n = compteurs.get(p.key) ?? 0;
            return (
              <button
                key={p.key}
                type="button"
                aria-pressed={estLit(p.key)}
                onClick={() => basculerPole(p.key)}
                title={`${p.label} : ${n} événement${n > 1 ? "s" : ""}`}
                className={pastille(estLit(p.key))}
              >
                <span aria-hidden="true" className="h-2.5 w-2.5 rounded-full" style={{ background: p.color }} />
                {p.label}
                <span className="font-normal text-loam-600" data-testid="agenda-pole-compte">
                  {n}
                </span>
              </button>
            );
          })}
        </div>
      )}
    </>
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

function tachesParJour(taches: TacheDatee[], jours: string[]) {
  const map = new Map<string, TacheDatee[]>(jours.map((j) => [j, []]));
  for (const t of taches) map.get(t.due_on)?.push(t);
  return map;
}

function couleurDe(donnees: AgendaData, e: { pole: string }) {
  return donnees.poles.find((p) => p.key === e.pole)?.color ?? "#5b5781";
}

// Le congé scolaire d'un jour, avec son libellé (« Vacances de Noël »).
function congeDu(donnees: AgendaData, jour: string) {
  return donnees.conges.find((c) => jour >= c.du && jour <= c.au) ?? null;
}

type Couche = { donnees: AgendaData; evenements: Evenement[]; taches: TacheDatee[]; aujourdhui: string; nomDuHub: NomDuHub };

function Semaine({ jours, donnees, evenements, taches, aujourdhui, nomDuHub }: { jours: string[] } & Couche) {
  const map = parJour(evenements, jours);
  const parTache = tachesParJour(taches, jours);
  const vide = evenements.length === 0 && taches.length === 0 && donnees.anniversaires.length === 0;
  const rien = donnees.show === "tasks" ? "Aucune tâche datée cette semaine." : donnees.show === "events_tasks" ? "Rien de prévu cette semaine." : "Aucun événement cette semaine.";
  return (
    <div className="flex flex-col gap-3">
      {vide && (
        <p className={`${carte} m-0 px-6 py-5 text-loam-600`}>
          {donnees.scope === "moi" ? "Rien à ton agenda cette semaine." : rien}
        </p>
      )}
      {jours.map((j) => (
        <Jour key={j} jour={j} evenements={map.get(j)!} taches={parTache.get(j)!} donnees={donnees} aujourdhui={aujourdhui} nomDuHub={nomDuHub} masquerVide={vide} />
      ))}
    </div>
  );
}

function Jour({
  jour,
  evenements,
  taches,
  donnees,
  aujourdhui,
  nomDuHub,
  masquerVide = false,
}: {
  jour: string;
  evenements: Evenement[];
  taches: TacheDatee[];
  donnees: AgendaData;
  aujourdhui: string;
  nomDuHub: NomDuHub;
  masquerVide?: boolean;
}) {
  const anniversaires = donnees.anniversaires.filter((a) => a.date === jour);
  const conge = congeDu(donnees, jour);
  if (masquerVide && evenements.length === 0 && taches.length === 0 && anniversaires.length === 0) return null;
  const estAujourdhui = jour === aujourdhui;
  const rien = evenements.length === 0 && taches.length === 0 && anniversaires.length === 0;
  return (
    <section aria-label={dateLongue(jour)} className={`${carte} px-5 py-3 ${conge ? "bg-brand-50/60" : ""} ${estAujourdhui ? "ring-2 ring-brand-600" : ""}`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h3 className="m-0 flex flex-wrap items-baseline gap-2 text-base font-black text-brand-800">
          {dateLongue(jour)}
          {estAujourdhui && <span className="rounded-full bg-brand-600 px-2 py-px text-xs font-bold text-white">Aujourd'hui</span>}
          {conge && <span className="text-xs font-bold text-brand-700">{conge.label ? `Congé scolaire : ${conge.label}` : "Congé scolaire"}</span>}
        </h3>
        <Link to={`/events/new?date=${jour}`} className="inline-flex min-h-11 items-center px-2 text-sm font-bold text-brand-700 no-underline hover:underline focus-visible:outline-2 focus-visible:outline-brand-600">
          <span aria-hidden="true">+&nbsp;</span>Ajouter<span className="sr-only"> un événement le {dateLongue(jour).toLowerCase()}</span>
        </Link>
      </div>
      {anniversaires.map((a) => (
        <p key={a.name} className={`${discret} pt-1`}>
          Anniversaire de {a.name}
        </p>
      ))}
      {rien && <p className={`${discret} pt-1`}>Rien de prévu.</p>}
      <ul className="m-0 list-none p-0">
        {evenements.map((e) => (
          <LigneEvenement key={e.id} e={e} jour={jour} couleur={couleurDe(donnees, e)} pole={donnees.poles.find((p) => p.key === e.pole)?.label ?? ""} hub={nomDuHub(e.hub_id)} />
        ))}
        {taches.map((t) => (
          <LigneTache key={`t${t.id}`} t={t} hub={nomDuHub(t.hub_id)} />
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

// Une tâche datée garde son registre propre (feuille et coche) : ce n'est pas un rendez-vous.
function LigneTache({ t, hub }: { t: TacheDatee; hub: string | null }) {
  return (
    <li className="flex items-center gap-3 border-t border-loam-900/10 bg-feuille-50 px-2 py-2 first:border-t-0" data-testid="agenda-tache">
      <span aria-hidden="true" className="w-24 flex-none pl-1 text-feuille-700">
        ✓
      </span>
      <a href={ouvrirRecording(t.id)} className="min-w-0 flex-1 truncate font-bold text-feuille-700 no-underline hover:underline focus-visible:outline-2 focus-visible:outline-brand-600">
        <span className="sr-only">Tâche : </span>
        {t.title}
      </a>
      <span className="flex-none truncate text-xs text-loam-600">{t.project}</span>
      {hub && <span className="flex-none rounded-full bg-loam-100 px-2 py-px text-xs font-bold text-loam-600">{hub}</span>}
    </li>
  );
}

function LigneEvenement({ e, jour, couleur, pole, hub }: { e: Evenement; jour: string; couleur: string; pole: string; hub: string | null }) {
  // L'événement EN COURS ressort : fond feuille, anneau, mention (jamais la couleur seule).
  const enCours = e.en_cours && !e.cancelled;
  return (
    <li className={`flex items-start gap-3 border-t border-loam-900/10 py-2.5 first:border-t-0 ${enCours ? "rounded-lg bg-feuille-50 px-2 ring-1 ring-feuille-500" : ""}`} data-ongoing={enCours ? "true" : undefined}>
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
          {e.organizers.length > 0 && <span className="min-w-0 truncate">{`organisé par ${e.organizers.join(", ")}`}</span>}
          {e.participants > 0 && <span className="flex-none">{e.participants === 1 ? "1 participant" : `${e.participants} participants`}</span>}
          <span className="sr-only">{`Pôle ${pole}.`}</span>
          {hub && <span className="flex-none rounded-full bg-loam-100 px-2 py-px text-xs font-bold text-loam-600">{hub}</span>}
          {enCours && <span className="flex-none rounded-full bg-feuille-500 px-2 py-px text-xs font-bold text-white">En cours</span>}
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

// La vue mois, « Carnet de saison » : des tuiles sur un fond doux, le chiffre du jour en Garamond, la tuile du
// jour foncée, une pastille de la couleur du pôle devant chaque ligne, les congés en bande avec leur libellé.
// Un clic sur une tuile détaille le jour ; « + » (visible au survol et au clavier) y crée un événement.
const NOMS_DES_MOIS = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"];

// Deux listes (mois, année) plutôt qu'un champ « month » : Safari et Firefox
// ordinateur le rendent en texte libre, et Chrome naviguerait à chaque chiffre
// tapé. L'année de l'ancre est toujours proposée, même hors de la plage.
function AllerAuMois({ ancre, surChoix }: { ancre: string; surChoix: (date: string) => void }) {
  const annee = Number(ancre.slice(0, 4));
  const mois = Number(ancre.slice(5, 7));
  const courante = new Date().getFullYear();
  const annees = Array.from({ length: 11 }, (_, i) => courante - 5 + i);
  if (!annees.includes(annee)) annees.push(annee);
  annees.sort((x, y) => x - y);
  const classe = "min-h-11 rounded-lg border border-loam-900/15 bg-white px-2 text-[15px] text-loam-800 focus-visible:outline-2 focus-visible:outline-brand-600";
  const aller = (a: number, m: number) => surChoix(`${String(a).padStart(4, "0")}-${String(m).padStart(2, "0")}-01`);
  return (
    <div role="group" aria-label="Aller au mois" className="flex items-center gap-1.5 text-sm text-loam-600">
      <label className="flex items-center gap-1.5">
        <span className="sr-only">Mois</span>
        <select value={mois} onChange={(e) => aller(annee, Number(e.target.value))} className={classe}>
          {NOMS_DES_MOIS.map((nom, i) => (
            <option key={nom} value={i + 1}>
              {nom}
            </option>
          ))}
        </select>
      </label>
      <label className="flex items-center gap-1.5">
        <span className="sr-only">Année</span>
        <select value={annee} onChange={(e) => aller(Number(e.target.value), mois)} className={classe}>
          {annees.map((a) => (
            <option key={a} value={a}>
              {a}
            </option>
          ))}
        </select>
      </label>
    </div>
  );
}

function Mois({ ancre, jours, donnees, evenements, taches, aujourdhui, nomDuHub }: { ancre: string; jours: string[] } & Couche) {
  const map = parJour(evenements, jours);
  const parTache = tachesParJour(taches, jours);
  const mois = ancre.slice(0, 7);
  const [choisi, setChoisi] = useState<string>(aujourdhui.slice(0, 7) === mois ? aujourdhui : `${mois}-01`);
  const jourChoisi = choisi.slice(0, 7) === mois ? choisi : `${mois}-01`;
  const dateJour = (j: string) => dateLongue(j);
  return (
    <div className="flex flex-col gap-4">
      <div className="rounded-2xl bg-loam-100/70 p-2" data-testid="agenda-grille">
        <div className="grid grid-cols-7 gap-1 pb-1.5 pt-0.5 sm:gap-2" aria-hidden="true">
          {jours.slice(0, 7).map((j, i) => (
            <span key={j} className={`px-1 text-left text-xs font-bold uppercase tracking-widest sm:px-2 ${aujourdhui.slice(0, 7) === mois && jours.indexOf(aujourdhui) % 7 === i ? "text-brand-600" : "text-loam-500"}`}>
              {jourSemaineCourt(j)}
            </span>
          ))}
        </div>
        <div className="grid grid-cols-7 gap-1 sm:gap-2">
          {jours.map((j, rang) => {
            const evenementsDuJour = map.get(j)!;
            const tachesDuJour = parTache.get(j)!;
            const horsMois = j.slice(0, 7) !== mois;
            const conge = congeDu(donnees, j);
            const anniv = donnees.anniversaires.some((a) => a.date === j);
            const estAujourdhui = j === aujourdhui;
            const passe = !horsMois && j < aujourdhui;
            const weekEnd = rang % 7 >= 5;
            const total = evenementsDuJour.length;
            const nom = `${dateJour(j)}, ${total === 0 ? "rien de prévu" : `${total} événement${total > 1 ? "s" : ""}`}${tachesDuJour.length > 0 ? `, ${tachesDuJour.length} tâche${tachesDuJour.length > 1 ? "s" : ""}` : ""}${conge ? ", congé scolaire" : ""}${anniv ? ", anniversaire" : ""}`;
            const lignes = [...evenementsDuJour.map((e) => ({ cle: `e${e.id}`, e, t: null as TacheDatee | null })), ...tachesDuJour.map((t) => ({ cle: `t${t.id}`, e: null as Evenement | null, t }))];
            const fond = estAujourdhui ? "bg-brand-800 text-white" : horsMois ? "bg-white/40" : conge ? "bg-humus-50 ring-1 ring-inset ring-humus-200" : weekEnd ? "bg-loam-50" : passe ? "bg-white/70" : "bg-white";
            // Le premier jour d'un congé, et chaque lundi : le libellé de la bande.
            const veille = congeDu(donnees, ajouterJours(j, -1));
            const debutDeBande = conge && (rang % 7 === 0 || !veille || veille.label !== conge.label);
            return (
              <div key={j} className={`group relative min-h-16 rounded-xl shadow-xs transition hover:shadow-md sm:min-h-28 ${fond} ${j === jourChoisi ? "outline-2 -outline-offset-2 outline-brand-600" : ""}`}>
                <button
                  type="button"
                  onClick={() => setChoisi(j)}
                  aria-pressed={j === jourChoisi}
                  aria-label={nom}
                  className="flex h-full min-h-16 w-full flex-col items-stretch gap-0.5 rounded-xl p-1 text-left align-top focus-visible:outline-4 focus-visible:-outline-offset-4 focus-visible:outline-humus-500 sm:min-h-28 sm:p-1.5"
                >
                  <span className="flex h-6 items-center gap-1.5">
                    <span className={`pl-1 ${garamond} text-xl leading-none tabular-nums sm:text-2xl ${estAujourdhui ? "text-white" : passe || horsMois ? "text-loam-400" : "text-loam-900"}`}>{numeroDuJour(j)}</span>
                    {estAujourdhui && <span className="hidden text-xs font-bold text-brand-200 sm:inline">Aujourd'hui</span>}
                  </span>
                  {conge && (
                    <span aria-hidden="true" className="-mx-1 hidden h-5 items-center gap-1 overflow-hidden bg-humus-100 px-1.5 text-xs leading-none text-humus-800 sm:flex sm:-mx-1.5">
                      {debutDeBande && <span className="truncate">{conge.label ?? "Congé scolaire"}</span>}
                    </span>
                  )}
                  {/* Mobile : des points ; plus large : les lignes. */}
                  <span aria-hidden="true" className="flex flex-wrap gap-0.5 sm:hidden">
                    {lignes.slice(0, 4).map((l) => (
                      <span key={l.cle} className="h-1.5 w-1.5 rounded-full" style={{ background: l.e ? couleurDe(donnees, l.e) : "#3d7d42" }} />
                    ))}
                  </span>
                  <span aria-hidden="true" className={`hidden flex-col gap-0.5 sm:flex ${passe ? "opacity-60" : ""}`}>
                    {lignes.slice(0, MAX_PAR_CASE).map((l) =>
                      l.e ? (
                        <span key={l.cle} className={`flex items-center gap-1 truncate rounded px-1 text-xs ${estAujourdhui ? "bg-white/15" : ""} ${l.e.cancelled ? "line-through opacity-60" : ""} ${l.e.en_cours && !l.e.cancelled ? "ring-1 ring-feuille-500" : ""}`} style={estAujourdhui ? undefined : { background: `${couleurDe(donnees, l.e)}1f` }}>
                          <span className="h-1.5 w-1.5 flex-none rounded-full" style={{ background: couleurDe(donnees, l.e) }} />
                          <span className="truncate">
                            {!l.e.all_day && jourDe(l.e.starts_at) === j && <span className="font-bold">{heure(l.e.starts_at)} </span>}
                            {l.e.title}
                          </span>
                        </span>
                      ) : (
                        <span key={l.cle} className={`truncate rounded px-1 text-xs ${estAujourdhui ? "bg-white/15" : "bg-feuille-50 text-feuille-700"}`}>
                          ✓ {l.t!.title}
                        </span>
                      ),
                    )}
                    {lignes.length > MAX_PAR_CASE && <span className="px-1 text-xs font-bold opacity-80">+{lignes.length - MAX_PAR_CASE}</span>}
                  </span>
                </button>
                <Link
                  to={`/events/new?date=${j}`}
                  className="absolute bottom-1 right-1 hidden min-h-11 min-w-11 items-center justify-center sm:inline-flex rounded-md bg-white px-1.5 text-xs font-bold text-brand-700 no-underline opacity-0 ring-1 ring-brand-200 transition focus:opacity-100 group-hover:opacity-100"
                >
                  <span aria-hidden="true">+</span>
                  <span className="sr-only">Ajouter un événement le {dateJour(j).toLowerCase()}</span>
                </Link>
              </div>
            );
          })}
        </div>
      </div>
      <Jour jour={jourChoisi} evenements={map.get(jourChoisi) ?? []} taches={parTache.get(jourChoisi) ?? []} donnees={donnees} aujourdhui={aujourdhui} nomDuHub={nomDuHub} />
    </div>
  );
}
