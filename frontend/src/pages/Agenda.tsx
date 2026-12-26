import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { SegmentedControl } from "../ui/Champs";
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
import { useAnnouncer } from "../lib/announce";
import { useEcranLarge } from "../lib/ecranLarge";
import { AVenir } from "./agenda/AVenir";
import { lireAdresse } from "./agenda/adresse";
import { GrilleSemaine } from "./agenda/GrilleSemaine";
import { PanneauNouvelEvenement, type OuvertureComposer } from "./agenda/PanneauNouvelEvenement";
import { FournisseurPanneau, PanneauEvenement } from "./agenda/PanneauEvenement";
import { LienEvenement } from "./agenda/LienEvenement";
import { Annee } from "./agenda/Annee";
import { messageSemaineVide, semaineVide } from "./agenda/vide";
import { projetsConnus } from "./agenda/Filtres";
import { Breadcrumb } from "../ui/Navigation";
import { useFocusALArrivee } from "./projet/annonceDArrivee";
import "../styles/espace-membre.css";

// L'Agenda v2 : tous les hubs réunis, deux vues (semaine et mois), les congés
// scolaires et les anniversaires. La barre de filtres (portée, hubs, pôles,
// projets) n'est pas affichée. Un lien peut encore arriver filtré (`?scope=`,
// `?poles=`, `?hub=`, `?projets=`, `?favoris=`, `?personne=`, `?q=`) : le bandeau
// « Vue filtrée » le dit, et « Tout afficher » l'enlève. L'adresse porte la vue
// (`?vue=mois`) et le jour (`?date=`). « Cette semaine » / « Ce mois-ci » et « Semaine » ôtent le
// paramètre : c'est le défaut. Sans `?show=`, l'API sert « Événements et tâches »
// (ou la préférence retenue) ; un choix de la bascule écrit `?show=` et se retient.

type Scope = "tout" | "moi";

// Styles from the Agenda mockups (DESIGN.md): compact white pills for the period controls, cards at 22 px.
const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-3 text-secondaire font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune md:min-h-[30px]";
const boutonBlanc = `${bouton} bg-surface text-encre ring-1 ring-inset ring-encre/14 hover:bg-canevas`;
// No background in `carte`: each use sets its own (bg-surface, or the warm card on a school holiday), so two
// background utilities never compete on one element.
const carte = "rounded-carte shadow-carte-douce";
const discret = "m-0 text-sm text-texte-discret";

export function Agenda() {
  const [params, setParams] = useSearchParams();
  const { vue, date, filtres, poles: polesLits } = lireAdresse(params);
  const scope: Scope = filtres.scope;

  // Le jour visé : celui de l'adresse, sinon aujourd'hui (à Bruxelles).
  const ancre = date ?? jourDe(new Date());
  const [debut, fin] =
    vue === "semaine"
      ? [lundiDe(ancre), ajouterJours(lundiDe(ancre), 6)]
      : vue === "annee"
        ? [`${ancre.slice(0, 4)}-01-01`, `${ancre.slice(0, 4)}-12-31`]
        : [lundiDe(premierDuMois(ancre)), ajouterJours(lundiDe(dernierDuMois(ancre)), 6)];
  const agenda = useAgenda(debut, fin, filtres, vue === "annee");
  const choix = useFiltresAgenda();
  const [annonce, annoncer] = useAnnouncer();
  // #381 : l'événement ouvert dans le panneau latéral (feuille plein écran au téléphone).
  const [ouvert, setOuvert] = useState<{ e: Evenement; origine: HTMLElement | null } | null>(null);
  const ouvrirPanneau = (e: Evenement, origine: HTMLElement | null) => setOuvert({ e, origine });
  const [composer, setComposer] = useState<OuvertureComposer | null>(null);
  const ouvrirComposer = (date: string | null, origine: HTMLElement | null, extra?: Pick<OuvertureComposer, "hubId" | "targetProjectId" | "nextFrom" | "retour">) => {
    setOuvert(null);
    setComposer({
      date,
      hubId: extra?.hubId ?? null,
      targetProjectId: extra?.targetProjectId ?? null,
      nextFrom: extra?.nextFrom ?? null,
      retour: extra?.retour ?? null,
      origine,
    });
  };
  const fermerComposer = () => setComposer(null);
  const ecranLarge = useEcranLarge();

  const [hubsEteints, setHubsEteints] = useState<Set<number>>(new Set());

  const changer = (modif: Record<string, string | null>) => {
    const suivant = new URLSearchParams(params);
    for (const [cle, valeur] of Object.entries(modif)) {
      if (valeur === null) suivant.delete(cle);
      else suivant.set(cle, valeur);
    }
    setParams(suivant, { replace: true });
  };
  // Stepping from year to year leaves the page where it is: the « next year » button must stay under the pointer
  // (and keep the focus) for the following step. Entering the view, or « Cette année », opens on the current month.
  const surLeMois = useRef(true);
  const decaler = (sens: number) => {
    surLeMois.current = false;
    changer({ date: vue === "semaine" ? ajouterJours(lundiDe(ancre), 7 * sens) : vue === "annee" ? `${Number(ancre.slice(0, 4)) + sens}-01-01` : ajouterMois(ancre, sens) });
  };

  // « Ce mois-ci » / « Cette semaine » is greyed out while that period is already on screen.
  const aujourdhuiIci = jourDe(new Date());
  const periodeCourante =
    vue === "semaine" ? lundiDe(ancre) === lundiDe(aujourdhuiIci) : vue === "annee" ? ancre.slice(0, 4) === aujourdhuiIci.slice(0, 4) : ancre.slice(0, 7) === aujourdhuiIci.slice(0, 7);
  const anneeVoisine = (sens: number) => String(Number(ancre.slice(0, 4)) + sens);

  const donnees = agenda.data;
  // #376: « Agenda » on a hub page opens the agenda on THAT hub (`?hub=`). The other hubs are switched off once, on
  // arrival; a hub that is not mine is ignored. « Tout afficher » les rallume.
  const requestedHub = /^\d{1,12}$/.test(params.get("hub") ?? "") ? Number(params.get("hub")) : null;
  const requestedHubApplied = useRef(false);
  useEffect(() => {
    if (requestedHubApplied.current || requestedHub === null || !donnees) return;
    requestedHubApplied.current = true;
    if (donnees.hubs.length > 1 && donnees.hubs.some((h) => h.id === requestedHub))
      setHubsEteints(new Set(donnees.hubs.filter((h) => h.id !== requestedHub).map((h) => h.id)));
  }, [donnees, requestedHub]);
  // `/events/new` et les anciens liens arrivent ici avec `nouveau=1`.
  useEffect(() => {
    if (params.get("nouveau") !== "1") return;
    const dateP = /^\d{4}-\d{2}-\d{2}$/.test(params.get("date") ?? "") ? params.get("date") : null;
    const hubP = /^\d{1,12}$/.test(params.get("hub") ?? "") ? Number(params.get("hub")) : null;
    const target = params.get("target_project_id");
    const nextFrom = /^\d+$/.test(params.get("next_from") ?? "") ? params.get("next_from") : null;
    ouvrirComposer(dateP, null, {
      hubId: hubP,
      targetProjectId: target,
      nextFrom,
      retour: params.get("retour"),
    });
    const suivant = new URLSearchParams(params);
    suivant.delete("nouveau");
    suivant.delete("target_project_id");
    suivant.delete("next_from");
    setParams(suivant, { replace: true });
  }, [params, setParams]);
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
  const afficheEvenements = (donnees?.show ?? "events_tasks") !== "tasks";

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

  const couleurDe = (cle: string) => donnees?.poles.find((p) => p.key === cle)?.color ?? "#5b5781";

  // While another period loads, the previous answer stays in `donnees`: under a new year's title it would read
  // « Rien de prévu » twelve times.
  const anneePrete = Boolean(donnees?.annee) && donnees?.debut.slice(0, 4) === ancre.slice(0, 4);
  // The current year opens on its current month, once its lines are there (a skeleton's heights would miss the spot).
  // Only when the year is shown, never on a refetch; a month already in the upper half of the screen stays put.
  // The focus follows, so that Tab goes on from there instead of jumping back to the top; it is left alone when the
  // person has moved it out of the page's title and toolbar (a panel, a field), and the page then stays put too.
  // Keep this AFTER useFocusALArrivee: focusing the title scrolls back to the top.
  const barre = useRef<HTMLDivElement>(null);
  const moisCourant = useRef<HTMLElement>(null);
  const anneeMontree = vue === "annee" && anneePrete ? ancre.slice(0, 4) : null;
  useEffect(() => {
    const el = moisCourant.current;
    if (!anneeMontree) return;
    const ouvrir = surLeMois.current;
    surLeMois.current = true;
    if (!ouvrir || !el || el.getBoundingClientRect().top <= window.innerHeight / 2) return;
    const actif = document.activeElement;
    const libre = !actif || actif === document.body || actif.id === "contenu" || actif === h1.current || barre.current?.contains(actif);
    if (!libre) return;
    el.scrollIntoView?.({ block: "start" });
    el.querySelector<HTMLElement>("h2")?.focus({ preventScroll: true });
  }, [anneeMontree]);
  // The clicked month is gone with the year: the title takes the focus (and the scroll), never BODY.
  const ouvrirMois = (date: string) => {
    changer({ vue: "mois", date });
    h1.current?.focus();
    // A title that already holds the focus does not scroll by itself.
    h1.current?.scrollIntoView?.({ block: "center" });
  };

  const apresCreation = (jour: string) => {
    fermerComposer();
    if (jour < debut || jour > fin) changer({ date: jour });
    annoncer("Événement ajouté.");
  };

  // 1068 px: the content width of the mockups (their 1180 px page minus 56 px on each side).
  return (
    <FournisseurPanneau value={ouvrirPanneau}>
      <div className="flex max-w-page flex-col gap-5 pb-10">
        <Breadcrumb items={[{ libelle: "Agenda" }]} />
        <header className="flex flex-wrap items-end justify-between gap-4">
          {/* Le titre est la période affichée ; « Agenda » reste le nom de la page (onglet, menu). */}
          <h1 ref={h1} tabIndex={-1} aria-live="polite" className="m-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre focus:outline-none">
            {vue === "semaine" ? plage(debut, fin) : vue === "annee" ? ancre.slice(0, 4) : moisAnnee(ancre)}
          </h1>
          <div data-page-actions="" className="flex flex-wrap items-center gap-2">
            <Link to="/decisions" className={`${boutonBlanc} no-underline`}>
              Décisions
            </Link>
            <Link to="/meetings" className={`${boutonBlanc} no-underline`}>
              Types de réunions
            </Link>
            <button
              type="button"
              onClick={(e) => ouvrirComposer(ancre, e.currentTarget)}
              className="inline-flex min-h-11 items-center gap-1.5 rounded-icone bg-vert-action px-3 text-secondaire font-bold text-white hover:bg-vert-action-fort focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune md:min-h-[29px]"
            >
              <span aria-hidden="true">+</span>Nouvel événement
            </button>
          </div>
        </header>

        <div ref={barre} className="flex flex-wrap items-center gap-3">
          <div className="flex min-w-0 flex-wrap items-center gap-2">
            <Bascule
              nom="Vue"
              options={[
                ["semaine", "Semaine"],
                ["mois", "Mois"],
                ["annee", "Année"],
              ]}
              valeur={vue}
              surChoix={(v) => {
                surLeMois.current = true;
                changer({ vue: v === "semaine" ? null : v });
              }}
            />
            <div role="group" aria-label="Période" className="flex flex-wrap items-center gap-1">
              {vue === "semaine" ? (
                <button type="button" onClick={() => decaler(-1)} aria-label="Semaine précédente" className={`${boutonBlanc} w-11 px-0 md:w-[30px]`}>
                  <span aria-hidden="true">‹</span>
                </button>
              ) : vue === "annee" ? (
                <button type="button" onClick={() => decaler(-1)} aria-label={`Année précédente, ${anneeVoisine(-1)}`} className={`${boutonBlanc} gap-1.5`}>
                  <span aria-hidden="true">‹</span>
                  {anneeVoisine(-1)}
                </button>
              ) : (
                <button type="button" onClick={() => decaler(-1)} aria-label={`Mois précédent, ${moisVoisin(ancre, -1, true)}`} className={`${boutonBlanc} gap-1.5`}>
                  <span aria-hidden="true">‹</span>
                  {moisVoisin(ancre, -1)}
                </button>
              )}
              <button
                type="button"
                onClick={() => {
                  surLeMois.current = true;
                  changer({ date: null });
                }}
                disabled={periodeCourante}
                className={`${boutonBlanc} disabled:cursor-default disabled:text-texte-discret disabled:hover:bg-surface`}
              >
                {vue === "semaine" ? "Cette semaine" : vue === "annee" ? "Cette année" : "Ce mois-ci"}
              </button>
              {vue === "semaine" ? (
                <button type="button" onClick={() => decaler(1)} aria-label="Semaine suivante" className={`${boutonBlanc} w-11 px-0 md:w-[30px]`}>
                  <span aria-hidden="true">›</span>
                </button>
              ) : vue === "annee" ? (
                <button type="button" onClick={() => decaler(1)} aria-label={`Année suivante, ${anneeVoisine(1)}`} className={`${boutonBlanc} gap-1.5`}>
                  {anneeVoisine(1)}
                  <span aria-hidden="true">›</span>
                </button>
              ) : (
                <button type="button" onClick={() => decaler(1)} aria-label={`Mois suivant, ${moisVoisin(ancre, 1, true)}`} className={`${boutonBlanc} gap-1.5`}>
                  {moisVoisin(ancre, 1)}
                  <span aria-hidden="true">›</span>
                </button>
              )}
              {vue !== "annee" && <AllerAuMois ancre={ancre} surChoix={(date) => changer({ date })} />}
            </div>
          </div>
          {/* The year view always reads events only (the API imposes it). */}
          {vue !== "annee" && (
            <div className="ml-auto">
              <Bascule<Affiche>
                nom="Afficher"
                options={[
                  ["events", "Événements"],
                  ["tasks", "Tâches"],
                  ["events_tasks", "Événements et tâches"],
                ]}
                // Default matches the API (AgendaPersonnel) when the URL omits `show`.
                valeur={donnees?.show ?? filtres.show ?? "events_tasks"}
                surChoix={(v) => changer({ show: v })}
              />
            </div>
          )}
        </div>

        <p role="status" className="sr-only">
          {annonce}
        </p>
        {filtresActifs.length > 0 && (
          <p role="status" data-testid="agenda-filtre" className="m-0 flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl border border-filet-champ bg-tuile-ble px-4 py-2 text-sm text-ton-attention">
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

        {vue === "annee" && !agenda.isError ? (
          <Annee annee={ancre.slice(0, 4)} donnees={anneePrete ? donnees! : null} evenements={anneePrete ? visibles : []} aujourdhui={aujourdhui} nomDuHub={nomDuHub} moisCourant={moisCourant} onOuvrirMois={ouvrirMois} />
        ) : agenda.isPending ? (
          <p role="status" className="text-texte-discret">
            Chargement de l'agenda…
          </p>
        ) : agenda.isError ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger l'agenda.</p>
            <button type="button" onClick={() => void agenda.refetch()} className={`${bouton} bg-prune px-4 text-white`}>
              Réessayer
            </button>
          </div>
        ) : vue === "semaine" && ecranLarge ? (
          <GrilleSemaine jours={joursEntre(debut, fin)} donnees={donnees!} evenements={visibles} taches={tachesVisibles} aujourdhui={aujourdhui} nomDuHub={nomDuHub} onAjouter={(jour, origine) => ouvrirComposer(jour, origine)} />
        ) : vue === "semaine" ? (
          <Semaine jours={joursEntre(debut, fin)} donnees={donnees!} evenements={visibles} taches={tachesVisibles} aujourdhui={aujourdhui} nomDuHub={nomDuHub} onAjouter={ouvrirComposer} />
        ) : (
          <Mois ancre={ancre} jours={joursEntre(debut, fin)} donnees={donnees!} evenements={visibles} taches={tachesVisibles} aujourdhui={aujourdhui} nomDuHub={nomDuHub} onAjouter={ouvrirComposer} />
        )}

        {donnees && <AVenir donnees={donnees} couleurDe={couleurDe} nomDuHub={nomDuHub} polesLits={polesLits} hubsEteints={hubsEteints} />}
        {ouvert && (
          <PanneauEvenement
            key={ouvert.e.id}
            e={ouvert.e}
            origine={ouvert.origine}
            nomDuHub={nomDuHub}
            libelleDuPole={(cle) => donnees?.poles.find((p) => p.key === cle)?.label}
            onFermer={() => setOuvert(null)}
            onSupprime={(message) => {
              setOuvert(null);
              annoncer(message);
            }}
          />
        )}
        {composer && (
          <PanneauNouvelEvenement
            key={`${composer.hubId ?? "h"}-${composer.date ?? "d"}-${composer.targetProjectId ?? "t"}-${composer.nextFrom ?? "n"}`}
            ouverture={composer}
            onFermer={fermerComposer}
            onCree={apresCreation}
            onHubChange={(hubId) => setComposer((c) => (c ? { ...c, hubId } : c))}
          />
        )}
      </div>
    </FournisseurPanneau>
  );
}

// A view switch: the kit's segmented control. `valeur` may be null (a person's agenda is shown): no segment is pressed.
function Bascule<T extends string>({ nom, options, valeur, surChoix }: { nom: string; options: [T, string][]; valeur: T | null; surChoix: (v: T) => void }) {
  return <SegmentedControl label={nom} valeur={valeur as T} onChange={surChoix} choix={options.map(([v, libelle]) => ({ valeur: v, libelle }))} />;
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

type AjouterEvenement = (date: string | null, origine: HTMLElement | null) => void;

function Semaine({ jours, donnees, evenements, taches, aujourdhui, nomDuHub, onAjouter }: { jours: string[]; onAjouter: AjouterEvenement } & Couche) {
  const map = parJour(evenements, jours);
  const parTache = tachesParJour(taches, jours);
  const vide = semaineVide(donnees, evenements, taches);
  return (
    <div className="flex flex-col gap-3" data-help="agenda-days">
      {vide && <p className={`${carte} m-0 bg-surface px-6 py-5 text-texte-discret`}>{messageSemaineVide(donnees)}</p>}
      {jours.map((j) => (
        <Jour key={j} jour={j} evenements={map.get(j)!} taches={parTache.get(j)!} donnees={donnees} aujourdhui={aujourdhui} nomDuHub={nomDuHub} masquerVide={vide} onAjouter={onAjouter} />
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
  onAjouter,
}: {
  jour: string;
  evenements: Evenement[];
  taches: TacheDatee[];
  donnees: AgendaData;
  aujourdhui: string;
  nomDuHub: NomDuHub;
  masquerVide?: boolean;
  onAjouter: AjouterEvenement;
}) {
  const anniversaires = donnees.anniversaires.filter((a) => a.date === jour);
  const conge = congeDu(donnees, jour);
  if (masquerVide && evenements.length === 0 && taches.length === 0 && anniversaires.length === 0) return null;
  const estAujourdhui = jour === aujourdhui;
  const rien = evenements.length === 0 && taches.length === 0 && anniversaires.length === 0;
  return (
    <section aria-label={dateLongue(jour)} className={`${carte} px-6 py-4 ${conge ? "bg-carte-journee" : "bg-surface"} ${estAujourdhui ? "ring-2 ring-prune" : ""}`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h3 className="m-0 flex flex-wrap items-baseline gap-2 text-h2 font-black text-encre">
          {dateLongue(jour)}
          {estAujourdhui && <span className="rounded-full bg-prune px-2 py-px text-pastille font-bold text-white">Aujourd'hui</span>}
          {conge && <span className="text-xs font-bold text-prune">{conge.label ? `Congé scolaire : ${conge.label}` : "Congé scolaire"}</span>}
        </h3>
        <button
          type="button"
          onClick={(e) => onAjouter(jour, e.currentTarget)}
          className="inline-flex min-h-11 items-center px-2 text-sm font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune"
        >
          <span aria-hidden="true">+&nbsp;</span>Ajouter<span className="sr-only"> un événement le {dateLongue(jour).toLowerCase()}</span>
        </button>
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

// Une tâche datée garde son registre propre (feuille et coche) : ce n'est pas un rendez-vous.
function LigneTache({ t, hub }: { t: TacheDatee; hub: string | null }) {
  return (
    <li className="flex items-center gap-3 border-t border-encre/10 bg-tuile-pousse px-2 py-2 first:border-t-0" data-testid="agenda-tache">
      <span aria-hidden="true" className="w-5 flex-none pl-1 text-ton-succes md:w-24">
        ✓
      </span>
      <a href={ouvrirRecording(t.id)} className="min-w-0 flex-1 truncate font-bold text-ton-succes no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune">
        <span className="sr-only">Tâche : </span>
        {t.title}
      </a>
      <span className="max-w-[40%] flex-none truncate text-xs text-texte-discret">{t.project}</span>
      {hub && <span className="flex-none rounded-full bg-encre/7 px-2 py-px text-xs font-bold text-encre-douce">{hub}</span>}
    </li>
  );
}

function LigneEvenement({ e, jour, couleur, pole, hub }: { e: Evenement; jour: string; couleur: string; pole: string; hub: string | null }) {
  // L'événement EN COURS ressort : fond feuille, anneau, mention (jamais la couleur seule).
  const enCours = e.en_cours && !e.cancelled;
  return (
    <li className={`flex items-start gap-3 border-t border-encre/10 py-2.5 first:border-t-0 ${enCours ? "rounded-lg bg-tuile-pousse px-2 ring-1 ring-vert-action" : ""}`} data-ongoing={enCours ? "true" : undefined}>
      <span className="w-24 flex-none pt-0.5 text-sm font-bold text-texte-discret tabular-nums">{horaire(e, jour)}</span>
      <span aria-hidden="true" className="mt-1.5 h-2.5 w-2.5 flex-none rounded-full" style={{ background: couleur }} />
      <div className="min-w-0 flex-1">
        <p className={`m-0 font-bold ${e.cancelled ? "text-texte-discret line-through" : e.archived ? "text-texte-discret" : ""}`}>
          {e.cancelled && <span className="sr-only">Annulé : </span>}
          <LienEvenement e={e} className={`${e.archived && !e.cancelled ? "text-texte-discret" : e.cancelled ? "text-texte-discret" : "text-encre"} no-underline hover:underline`}>
            {e.title}
          </LienEvenement>
        </p>
        <p className={`${discret} flex flex-wrap items-center gap-x-2`}>
          <span className="min-w-0 truncate">{[e.location, e.project].filter(Boolean).join(" · ")}</span>
          {e.organizers.length > 0 && <span className="min-w-0 truncate">{`organisé par ${e.organizers.join(", ")}`}</span>}
          {e.participants > 0 && <span className="flex-none">{e.participants === 1 ? "1 participant" : `${e.participants} participants`}</span>}
          <span className="sr-only">{`Pôle ${pole}.`}</span>
          {hub && <span className="flex-none rounded-full bg-encre/7 px-2 py-px text-xs font-bold text-encre-douce">{hub}</span>}
          {enCours && <span className="flex-none rounded-full bg-vert-action px-2 py-px text-xs font-bold text-white">En cours</span>}
          {e.cancelled && <span aria-hidden="true" className="flex-none rounded-full bg-tuile-rose px-2 py-px text-xs font-bold text-alerte">Annulé</span>}
          {e.archived && <span className="flex-none rounded-full bg-tuile-lavande px-2 py-px text-xs font-bold text-encre-douce">Projet archivé</span>}
          {e.mine && !e.cancelled && <span className="flex-none rounded-full bg-tuile-lavande px-2 py-px text-xs font-bold text-prune">Tu y participes</span>}
          {e.organizes && !e.mine && <span className="flex-none rounded-full bg-tuile-lavande px-2 py-px text-xs font-bold text-prune">Tu organises</span>}
        </p>
      </div>
    </li>
  );
}

const MAX_PAR_CASE = 3;

// One event inside a month cell. The title wraps in full (no ellipsis). A clickable one lifts on hover
// (white chip, soft shadow, Michael 2026-12-16). A plain click opens the same side
// panel as the week and the list; empty space and the day number stay on the day button underneath.
function LigneMois({ e, jour, passe, couleur }: { e: Evenement; jour: string; passe: boolean; couleur: string }) {
  const cliquable = e.openable || Boolean(e.website_url ?? e.mail_url);
  return (
    <LienEvenement
      e={e}
      className={`${cliquable ? "pointer-events-auto transition-[background-color,box-shadow] duration-150 hover:bg-white hover:shadow-[0_1px_4px_rgba(43,40,64,.14)] " : ""}flex min-w-0 items-start gap-1.5 rounded-md px-1 py-[3px] text-left text-[12.5px] no-underline focus-visible:outline-2 focus-visible:outline-offset-1 focus-visible:outline-prune ${e.cancelled ? "line-through opacity-60" : ""} ${e.en_cours && !e.cancelled ? "ring-1 ring-vert-action" : ""}`}
    >
      {/* A past event dims its dot only: DESIGN.md never dims text. */}
      <span className={`mt-1 h-2 w-2 flex-none rounded-full ${passe ? "opacity-50" : ""}`} style={{ background: couleur }} />
      <span className="min-w-0">
        {!e.all_day && jourDe(e.starts_at) === jour && <span className="block text-[11.5px] leading-tight text-texte-discret">{heure(e.starts_at)}</span>}
        <span className="block whitespace-normal font-bold leading-tight text-encre [overflow-wrap:anywhere]">{e.title}</span>
      </span>
    </LienEvenement>
  );
}

// La vue mois, « Carnet de saison » : des tuiles sur un fond doux, le chiffre du jour en Garamond, la tuile du
// jour foncée, une pastille de la couleur du pôle devant chaque ligne, les congés en bande avec leur libellé.
// A click on the day (its number or empty space) selects it. A click on an event opens the side panel.
// "+" (visible on hover and from the keyboard) creates an event.
// The neighbouring month named on the arrow pills (Weekly Academy 2026-12-16: with
// « ‹ Aujourd'hui › » people took the arrows for a day or a week step). « Janvier
// 2027 » carries its year when it changes; `complet` always does (screen readers).
function moisVoisin(ancre: string, sens: number, complet = false): string {
  const cible = ajouterMois(ancre, sens);
  const nom = NOMS_DES_MOIS[Number(cible.slice(5, 7)) - 1] ?? "";
  const annee = cible.slice(0, 4);
  if (complet) return `${nom} ${annee}`;
  const libelle = nom.charAt(0).toUpperCase() + nom.slice(1);
  return annee === ancre.slice(0, 4) ? libelle : `${libelle} ${annee}`;
}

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
  // macOS paints the native caret on the pill curve. Hide it and draw one inset from the edge.
  const caret =
    "url(\"data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='10' height='6' viewBox='0 0 10 6' fill='none'%3E%3Cpath d='M1 1.1 5 4.9 9 1.1' stroke='%232b2840' stroke-width='1.5' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E\")";
  const classe =
    "min-h-11 appearance-none rounded-full border border-filet-champ bg-surface bg-[length:10px_6px] bg-[position:right_10px_center] bg-no-repeat pl-2.5 pr-7 text-secondaire font-bold text-encre md:min-h-[30px] focus-visible:outline-2 focus-visible:outline-prune";
  const aller = (a: number, m: number) => surChoix(`${String(a).padStart(4, "0")}-${String(m).padStart(2, "0")}-01`);
  return (
    <div role="group" aria-label="Aller au mois" className="flex items-center gap-1.5 text-sm text-texte-discret">
      <label className="flex items-center gap-1.5">
        <span className="sr-only">Mois</span>
        <select value={mois} onChange={(e) => aller(annee, Number(e.target.value))} className={classe} style={{ backgroundImage: caret }}>
          {NOMS_DES_MOIS.map((nom, i) => (
            <option key={nom} value={i + 1}>
              {nom}
            </option>
          ))}
        </select>
      </label>
      <label className="flex items-center gap-1.5">
        <span className="sr-only">Année</span>
        <select value={annee} onChange={(e) => aller(Number(e.target.value), mois)} className={classe} style={{ backgroundImage: caret }}>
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

function Mois({ ancre, jours, donnees, evenements, taches, aujourdhui, nomDuHub, onAjouter }: { ancre: string; jours: string[]; onAjouter: AjouterEvenement } & Couche) {
  const map = parJour(evenements, jours);
  const parTache = tachesParJour(taches, jours);
  const mois = ancre.slice(0, 7);
  const [choisi, setChoisi] = useState<string>(aujourdhui.slice(0, 7) === mois ? aujourdhui : `${mois}-01`);
  const jourChoisi = choisi.slice(0, 7) === mois ? choisi : `${mois}-01`;
  const dateJour = (j: string) => dateLongue(j);
  return (
    <div className="flex flex-col gap-4">
      <div className={`${carte} overflow-hidden bg-surface`} data-testid="agenda-grille">
        <div className="grid grid-cols-7 border-b border-encre/8 bg-canevas/60" aria-hidden="true">
          {jours.slice(0, 7).map((j, i) => (
            <span key={j} className={`px-1.5 py-2.5 text-left text-xs font-bold sm:px-2.5 sm:text-secondaire ${aujourdhui.slice(0, 7) === mois && jours.indexOf(aujourdhui) % 7 === i ? "text-prune" : "text-encre-douce"}`}>
              {jourSemaineCourt(j)}
            </span>
          ))}
        </div>
        <div className="grid grid-cols-7">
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
            const nom = `${dateJour(j)}${estAujourdhui ? ", aujourd'hui" : ""}, ${total === 0 ? "rien de prévu" : `${total} événement${total > 1 ? "s" : ""}`}${tachesDuJour.length > 0 ? `, ${tachesDuJour.length} tâche${tachesDuJour.length > 1 ? "s" : ""}` : ""}${conge ? ", congé scolaire" : ""}${anniv ? ", anniversaire" : ""}`;
            const lignes = [...evenementsDuJour.map((e) => ({ cle: `e${e.id}`, e, t: null as TacheDatee | null })), ...tachesDuJour.map((t) => ({ cle: `t${t.id}`, e: null as Evenement | null, t }))];
            // As in the mockup: today gets a light prune tint and an ink disc on its number; only weekends are off-white,
            // days outside the month just have a paler number.
            // On a phone the holiday band is hidden, so the cell itself carries the holiday colour.
            const fond = `${estAujourdhui ? "bg-prune/7" : weekEnd ? "bg-case-weekend" : "bg-surface"} ${conge ? "max-sm:bg-bande-conge" : ""}`;
            // Le premier jour d'un congé, et chaque lundi : le libellé de la bande.
            const veille = congeDu(donnees, ajouterJours(j, -1));
            const debutDeBande = conge && (rang % 7 === 0 || !veille || veille.label !== conge.label);
            return (
              <div key={j} className={`group relative min-h-16 border-encre/7 sm:min-h-[147px] ${rang % 7 > 0 ? "border-l" : ""} ${rang >= 7 ? "border-t" : ""} ${fond} ${j === jourChoisi ? "outline-2 -outline-offset-2 outline-prune" : ""}`}>
                <button
                  type="button"
                  onClick={() => setChoisi(j)}
                  aria-pressed={j === jourChoisi}
                  aria-label={nom}
                  aria-current={estAujourdhui ? "date" : undefined}
                  className="absolute inset-0 z-0 hover:bg-canevas/60 focus-visible:outline-4 focus-visible:-outline-offset-4 focus-visible:outline-point-miel"
                />
                <div className="pointer-events-none relative z-[1] flex min-h-16 w-full flex-col items-stretch gap-1 p-1 text-left sm:min-h-[147px] sm:p-1.5">
                  <span className="flex h-6 items-center gap-1.5">
                    <span className={`inline-flex h-6 min-w-6 items-center justify-center rounded-full px-1 text-[13px] font-black leading-none tabular-nums sm:text-[15px] ${estAujourdhui ? "bg-encre text-white" : horsMois ? "text-texte-discret" : "text-encre"}`}>{numeroDuJour(j)}</span>
                  </span>
                  {conge && (
                    <span aria-hidden="true" className="-mx-1 hidden h-5 items-center gap-1 overflow-hidden bg-bande-conge px-1.5 text-xs leading-none text-encre-douce sm:flex sm:rounded-md sm:px-2">
                      {debutDeBande && <span className="truncate">{conge.label ?? "Congé scolaire"}</span>}
                    </span>
                  )}
                  {/* Mobile: dots. Wider screens: the lines, above the day button so an event can be opened. */}
                  <span aria-hidden="true" className="flex flex-wrap gap-0.5 sm:hidden">
                    {lignes.slice(0, 4).map((l) => (
                      <span key={l.cle} className="h-1.5 w-1.5 rounded-full" style={{ background: l.e ? couleurDe(donnees, l.e) : "#3d7d42" }} />
                    ))}
                  </span>
                  <span className="hidden min-w-0 flex-col gap-0.5 sm:flex">
                    {lignes.slice(0, MAX_PAR_CASE).map((l) =>
                      l.e ? (
                        <LigneMois key={l.cle} e={l.e} jour={j} passe={passe} couleur={couleurDe(donnees, l.e)} />
                      ) : (
                        <span key={l.cle} className="truncate rounded px-1 text-xs bg-tuile-pousse text-ton-succes">
                          ✓ {l.t!.title}
                        </span>
                      ),
                    )}
                    {lignes.length > MAX_PAR_CASE && <span className="px-1 text-xs font-bold text-texte-discret">+{lignes.length - MAX_PAR_CASE}</span>}
                  </span>
                </div>
                <button
                  type="button"
                  onClick={(e) => onAjouter(j, e.currentTarget)}
                  className="absolute bottom-1 right-1 z-[2] hidden min-h-11 min-w-11 items-center justify-center rounded-full bg-surface px-1.5 text-xs font-bold text-prune opacity-0 ring-1 ring-encre/14 transition focus:opacity-100 group-hover:opacity-100 sm:inline-flex"
                >
                  <span aria-hidden="true">+</span>
                  <span className="sr-only">Ajouter un événement le {dateJour(j).toLowerCase()}</span>
                </button>
              </div>
            );
          })}
        </div>
      </div>
      <Jour jour={jourChoisi} evenements={map.get(jourChoisi) ?? []} taches={parTache.get(jourChoisi) ?? []} donnees={donnees} aujourdhui={aujourdhui} nomDuHub={nomDuHub} onAjouter={onAjouter} />
    </div>
  );
}
