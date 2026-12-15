import { createContext, useContext, useEffect, useId, useRef, useState, type FormEvent, type KeyboardEvent, type ReactNode, type RefObject } from "react";
import { Link, useLocation, useParams, useSearchParams } from "react-router";
import { Breadcrumb } from "../../ui/Navigation";
import { ApiError } from "../../api/client";
import {
  useAjouterTache,
  useCocherTache,
  useAbonnementOutil,
  useRetenirListesTerminees,
  useTachesDuProjet,
  type Conteneur,
  type PositionAjout,
  type ListeTaches,
  type TacheProjet,
  type TachesDuProjet,
  type TodosetProjet,
} from "../../api/projectTodoset";
import { deplacerDansLOrdre, useOrdonnerGroupes, useOrdonnerListes } from "../../api/projectTodoset";
import { useCreateTodolist } from "../../api/projectTodolist";
import { useNavigate } from "react-router";
import { ecartEnJours, echeance } from "../../lib/dates";
import { completingClasses, useTaskCheckOff } from "../../lib/taskCompletion";
import { ouvrirRecording } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { type EditeurHandle } from "../messagerie/EditeurRiche";
import { DEPUIS_ACADEMY } from "./depuisAcademy";
import { COLLECTIF, estCollectif, pagesDuSeau, seauDeLaRoute } from "./seauDesTaches";
import { Corps, champ } from "./ecriture";
import { BarreGroupee } from "./TachesGestesGroupes";
import { useFocusApres } from "./cartes";
import { copierTexte } from "./GestesDeLElement";
import { AjouterGroupe, DeplacerLesListes } from "./OrganisationTaches";
import { Empreinte, GlisserDeposer, useGlisser } from "./TachesGlisser";
import { MenuContextuel, itemMenuContextuel } from "./MenuContextuel";
import { useArchiveTodo, useMoveTodo, useTodoDestinations, useTrashTodo, useUpdateTodo } from "../../api/projectTodo";
import { useUpdateTodolist } from "../../api/projectTodolist";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { AssignerTache, TransformerEnGroupe, usePromouvoir } from "./TachesGroupes";
import { useArchiverGroupe, useRenommerGroupe, type GroupeTaches } from "../../api/projectTodoset";
import { EmptyState } from "../../ui/Retours";

// L'onglet « Tâches » d'un projet v2 : son todoset, comme l'écran v1
// (todosets/show) : les tâches libres en tête, puis les listes dans l'ordre v1,
// leurs groupes, les accomplies repliées au pied de chaque liste, les listes
// entièrement terminées repliées sous les autres.
// « Filtrer les tâches » (?q=, fait au serveur ; pas dans la section du collectif), gestes d'outil derrière ··· (« Me notifier… », « Copier le lien »)
// et gestes groupés (cocher : assigner, échéance, décaler, déplacer, archiver, corbeille) sont portés (racines d'outil, 2/3).
// Gestes portés : cocher, décocher, ajouter une tâche (titre seul) en fin de
// liste, de groupe ou en tâche libre, créer une liste ; chaque liste a sa page
// (TodolistPage). Les modèles ont leur page ; déplacer ou copier une liste est sur sa page ; les groupes, l'ordre des listes et le déplacement de l'outil sont ici (onglet du projet).

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";
const focusable = "focus-visible:outline-2 focus-visible:outline-prune";
// Un titre qui reçoit le focus par le code le montre, clavier ou pas.
const titreFocus = "rounded focus:outline-2 focus:outline-offset-2 focus:outline-prune";

// Ce qui touche à l'écran entier, partagé par les lignes et les champs d'ajout.
type Ecran = {
  date: string;
  hubId: number;
  lectureSeule: boolean;
  todosetId: number;
  projetId: string;
  annoncer: (message: string) => void;
  occupe: boolean;
  enCours: { id: number; fait: boolean } | null;
  echec: number | null;
  basculer: (t: TacheProjet, voisines: TacheProjet[], replis: string[], focusAtClick?: Element | null) => void;
  // Le niveau du titre d'une liste ; ses groupes sont un cran plus bas.
  niveau: 2 | 3;
  // Le chemin d'une tâche : la page React sous l'onglet du projet, la v1 ailleurs.
  versTache: (id: number) => string;
  // Le chemin de la page d'une liste (avec `?depuis=academy` quand l'outil est monté sous Academy › Tâches).
  versListe: (id: number) => string;
  enReact: boolean;
  deplacerLOutil: boolean;
  // La section « Tâches » du collectif (hors projet) : ni modèles, ni déplacement de l'outil, ni « Déplacer vers Tâches ».
  collectif: boolean;
  // Une liste d'un projet peut rejoindre la section « Tâches » (le geste vit sur la page de la liste).
  migrable: boolean;
  // Les tâches cochées pour un geste groupé (v1 #791) ; null quand l'écran n'en offre pas (lecture seule, page d'une liste, lentille Academy).
  selection: number[] | null;
  basculerSelection: (id: number) => void;
  // Les personnes à qui assigner une tâche depuis sa ligne (vide en lecture seule).
  personnes: { id: number; name: string }[];
  // Les listes de l'outil (pour « Transformer en groupe d'une autre liste »).
  autresListes: { id: number; title: string }[];
};
const EcranCtx = createContext<Ecran | null>(null);
const useEcran = () => useContext(EcranCtx)!;

// « 2026-11-28 » → « 28/11 », la date d'une accomplie en v1.
const jjmm = (iso: string) => `${iso.slice(8, 10)}/${iso.slice(5, 7)}`;

// Les tâches cochables d'un bloc, de la plus proche à la plus lointaine
// (la suivante d'abord à distance égale) ; une série récurrente est sautée.
function proches(voisines: TacheProjet[], id: number): TacheProjet[] {
  const i = voisines.findIndex((v) => v.id === id);
  const ordre: TacheProjet[] = [];
  for (let d = 1; d < voisines.length; d++) {
    for (const v of [voisines[i + d], voisines[i - d]]) if (v && v.completable) ordre.push(v);
  }
  return ordre;
}

// Une tâche née en tête ou sous une autre : le focus rentre d'abord au déclencheur (le formulaire vient de
// partir), puis suit la nouvelle tâche dès que l'onglet rechargé la montre, sauf si l'on est allé ailleurs.
function suivreLaTache(id: number | undefined, declencheur: RefObject<HTMLElement | null>) {
  if (!id) return;
  let essais = 0;
  const tenter = () => {
    const el = document.getElementById(`case-${id}`);
    const actif = document.activeElement;
    if (el) {
      if (!actif || actif === document.body || actif === declencheur.current) el.focus();
    } else if (++essais < 20) window.setTimeout(tenter, 50);
  };
  window.setTimeout(tenter, 0);
}

// Une cible de focus doit être visible : pas dans un repli fermé (sauf son résumé).
function atteignable(el: HTMLElement | null): el is HTMLElement {
  if (!el) return false;
  const repli = el.closest("details");
  return !repli || repli.open || el.tagName === "SUMMARY";
}

export function Taches() {
  // Sans `id` dans la route (/tasks) : la section « Tâches » du collectif, hors projet.
  const { id: idDeRoute } = useParams();
  const id = seauDeLaRoute(idDeRoute);
  const collectif = estCollectif(id);
  // Le « Filtrer… » vit dans l'adresse (?q=) : on le partage, on y revient ; la frappe attend 300 ms.
  const [params, setParams] = useSearchParams();
  // La section « Tâches » du collectif n'a pas de filtre : un ?q= resté dans l'adresse y est ignoré.
  const q = collectif ? "" : (params.get("q") ?? "").trim();
  const [saisie, setSaisie] = useState(params.get("q") ?? "");
  useEffect(() => {
    if (collectif) return;
    const t = window.setTimeout(() => {
      const voulu = saisie.trim();
      if (voulu === q) return;
      setParams(
        (p) => {
          const n = new URLSearchParams(p);
          if (voulu) n.set("q", voulu);
          else n.delete("q");
          return n;
        },
        { replace: true },
      );
    }, 300);
    return () => window.clearTimeout(t);
  }, [collectif, saisie, q, setParams]);
  const requete = useTachesDuProjet(id, q);
  const champFiltre = useRef<HTMLInputElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  const introuvable = requete.error instanceof ApiError && requete.error.status === 404;
  const reservee = collectif && requete.error instanceof ApiError && requete.error.status === 403;
  // Ce qu'a dit la page d'une tâche en y renvoyant (la tâche mise à la corbeille).
  const lieu = useLocation();
  const [retour, setRetour] = useState("");
  useEffect(() => {
    const dit = (lieu.state as { annonce?: string } | null)?.annonce;
    if (!dit) return;
    const t = window.setTimeout(() => setRetour(dit), 50);
    titre.current?.focus();
    return () => window.clearTimeout(t);
  }, [lieu.key, lieu.state]);

  return (
    <div className="flex max-w-[1008px] flex-col gap-5 pb-10">
      {collectif ? <EnTeteDuCollectif donnees={donnees} titre={titre} /> : <EnTete donnees={donnees} titre={titre} />}

      {requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des tâches…
        </p>
      ) : reservee ? (
        <p className="m-0 text-encre-douce">Les tâches du collectif sont réservées à ses membres actifs.</p>
      ) : introuvable ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projets" className={`font-bold text-prune underline ${focusable}`}>
            Voir mes projets
          </Link>
        </p>
      ) : requete.isError || !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les tâches.</p>
          <button
            type="button"
            onClick={() => {
              titre.current?.focus();
              void requete.refetch();
            }}
            className={`${bouton} bg-encre px-4 text-white hover:bg-encre-douce focus-visible:outline-offset-2`}
          >
            Réessayer
          </button>
        </div>
      ) : donnees.todoset === null ? (
        <p className="m-0 text-encre-douce">Ce projet n'a pas d'outil Tâches.</p>
      ) : (
        <>
          {!collectif && (
            <div role="search" className="flex flex-wrap items-end gap-2">
              <label className="flex min-w-0 flex-1 flex-col gap-1 text-sm font-bold text-encre sm:max-w-sm">
                Filtrer les tâches
                <input
                  ref={champFiltre}
                  id="filtre-taches"
                  type="search"
                  value={saisie}
                  onChange={(e) => setSaisie(e.target.value)}
                  placeholder="Titre, liste ou notes"
                  className={champ}
                />
              </label>
              {saisie && (
                <button
                  type="button"
                  onClick={() => {
                    setSaisie("");
                    champFiltre.current?.focus();
                  }}
                  className={`${bouton} border border-encre/20 bg-white text-encre`}
                >
                  Effacer le filtre
                </button>
              )}
            </div>
          )}
          <OutilTaches donnees={donnees} projetId={id} titre={titre} pageTache />
        </>
      )}
      <div role="status" className="sr-only">
        {retour}
      </div>
    </div>
  );
}

// L'outil Tâches d'un projet, avec ses gestes (cocher, ajouter) : l'onglet du
// projet le monte sous son en-tête, Academy › Tâches une fois par projet. Le
// focus retombe sur `titre` quand rien de plus proche ne reste.
// `niveau` : le niveau de titre des listes, 2 sous le titre de la page (onglet
// Tâches d'un projet), 3 quand l'outil est monté sous un titre de niveau 2
// (Academy › Tâches, un bloc par projet).
// `pageTache` : une tâche (et une liste) s'ouvre sur sa page React (onglet
// Tâches du projet) ; sans lui, sur la page v1.
// `pageListe` : la page d'une liste, dont le titre est le H1 de la page ; seule
// sa liste est montrée, accomplies visibles comme en v1 (todolists/show).
export function OutilTaches({
  donnees,
  projetId,
  titre,
  niveau = 2,
  pageTache = false,
  pageListe = false,
  deplacerLOutil = true,
  depuisAcademy = false,
}: {
  donnees: TachesDuProjet;
  projetId: string;
  titre: RefObject<HTMLElement | null>;
  niveau?: 2 | 3;
  pageTache?: boolean;
  pageListe?: boolean;
  // « Déplacer les listes » (tout l'outil vers un autre projet) : l'onglet Tâches d'un projet l'offre, l'écran
  // Tâches de l'Academy, qui empile les outils de plusieurs projets, non (la v1 ne l'y offrait pas).
  deplacerLOutil?: boolean;
  // Monté sous Academy › Tâches : les pages d'une liste et d'une tâche portent `?depuis=academy`, pour y revenir.
  depuisAcademy?: boolean;
}) {
  const cocher = useCocherTache(projetId);
  const [annonce, setAnnonce] = useState("");
  const [echec, setEchec] = useState<number | null>(null);
  // Où rendre le focus une fois l'onglet rechargé : la première cible présente.
  const [cibles, setCibles] = useState<string[] | null>(null);
  // L'élément qui avait le focus au clic : si on est allé ailleurs depuis (un
  // champ d'ajout, un lien), le rechargement ne le reprend pas.
  const depart = useRef<Element | null>(null);
  const avantLeGeste = useRef<TachesDuProjet | null>(null);
  const minuteur = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const todosetId = donnees.todoset!.id;
  // La sélection des gestes groupés : seulement sur l'onglet du projet, en écriture.
  const groupes = pageTache && !pageListe && !depuisAcademy && !donnees.projet.read_only;
  const [selection, setSelection] = useState<number[]>([]);
  // Une tâche qui a quitté l'écran (archivée, déplacée ailleurs, filtrée) n'est plus sélectionnée.
  useEffect(() => {
    const t = donnees.todoset!;
    const presentes = new Set<number>();
    const ajouter = (l: TacheProjet[]) => l.forEach((x) => presentes.add(x.id));
    ajouter(t.libres.taches);
    ajouter(t.libres.terminees);
    for (const l of t.listes) {
      ajouter(l.taches);
      ajouter(l.terminees);
      l.groupes.forEach((g) => ajouter(g.taches));
    }
    setSelection((s) => {
      const reste = s.filter((i) => presentes.has(i));
      return reste.length === s.length ? s : reste;
    });
  }, [donnees]);
  const basculerSelection = (id: number) => setSelection((s) => (s.includes(id) ? s.filter((i) => i !== id) : [...s, id]));

  // Vider puis réécrire : un message identique au précédent est relu.
  const annoncer = (message: string) => {
    setAnnonce("");
    clearTimeout(minuteur.current);
    minuteur.current = setTimeout(() => setAnnonce(message), 50);
  };
  useEffect(() => () => clearTimeout(minuteur.current), []);

  useEffect(() => {
    if (cibles === null || cocher.isPending) return;
    // La matière vient du parent : après un geste réussi, on attend qu'elle
    // soit relue (une case cochée la change toujours) avant de chercher la cible.
    if (!cocher.isError && donnees === avantLeGeste.current) return;
    const actif = document.activeElement;
    const libre = actif === depart.current || actif === null || actif === document.body || !actif.isConnected;
    // L'appel a échoué : la ligne reste là, le focus aussi.
    if (!cocher.isError && libre) {
      const el = [...cibles, `listes-terminees-${todosetId}`].map((c) => document.getElementById(c)).find(atteignable);
      (el ?? titre.current)?.focus();
    }
    setCibles(null);
  }, [cibles, cocher.isPending, cocher.isError, donnees]);

  const basculer = (t: TacheProjet, voisines: TacheProjet[], replis: string[], focusAtClick?: Element | null) => {
    if (cocher.isPending) return;
    const fait = !t.completed;
    // Prefer the focus from the click (before the flourish delay); otherwise the
    // user may have moved elsewhere and we must not steal that caret back.
    depart.current = focusAtClick !== undefined ? focusAtClick : document.activeElement;
    avantLeGeste.current = donnees;
    // Cochée, la tâche rejoint les accomplies repliées : le focus passe à la
    // case cochable la plus proche du même bloc (suivante d'abord, en
    // s'éloignant), sinon à l'ajout du bloc, à son repli, puis à son titre.
    // Décochée, elle revient parmi les tâches à faire : le focus la suit.
    if (fait) {
      setCibles([...proches(voisines, t.id).map((v) => `case-${v.id}`), ...replis]);
    } else {
      setCibles([`case-${t.id}`, ...replis]);
    }
    setEchec(null);
    cocher.mutate(
      { id: t.id, hubId: donnees.projet.hub_id, fait },
      {
        onSuccess: () => annoncer(fait ? `« ${t.title} » est accomplie.` : `« ${t.title} » est de nouveau à faire.`),
        onError: () => {
          setEchec(t.id);
          annoncer(`Impossible de modifier « ${t.title} ». Réessaie.`);
        },
      },
    );
  };

  return (
    <EcranCtx.Provider
      value={{
        date: donnees.date,
        hubId: donnees.projet.hub_id,
        lectureSeule: donnees.projet.read_only,
        todosetId,
        projetId,
        annoncer,
        occupe: cocher.isPending,
        enCours: cocher.isPending && cocher.variables ? { id: cocher.variables.id, fait: cocher.variables.fait } : null,
        echec,
        basculer,
        niveau,
        versTache: (tache: number) => (pageTache ? `${pagesDuSeau(projetId)}/todos/${tache}${depuisAcademy ? DEPUIS_ACADEMY : ""}` : ouvrirRecording(tache)),
        versListe: (liste: number) => `${pagesDuSeau(projetId)}/todolists/${liste}${depuisAcademy ? DEPUIS_ACADEMY : ""}`,
        enReact: pageTache,
        deplacerLOutil: deplacerLOutil && !estCollectif(projetId),
        collectif: estCollectif(projetId),
        migrable: pageTache && !estCollectif(projetId) && !depuisAcademy && !donnees.projet.read_only,
        selection: groupes ? selection : null,
        basculerSelection,
        personnes: donnees.projet.read_only ? [] : (donnees.todoset!.personnes ?? []),
        autresListes: donnees.todoset!.listes.filter((l) => !l.terminee).map((l) => ({ id: l.id, title: l.title })),
      }}
    >
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <GlisserDeposer donnees={donnees} projetId={projetId} actif={pageTache && !donnees.projet.read_only && !donnees.todoset!.filtre} annoncer={annoncer}>
        {pageListe ? <ListeSeule liste={donnees.todoset!.listes[0]!} /> : <Tableau donnees={donnees} onVider={() => setSelection([])} titre={titre} />}
      </GlisserDeposer>
    </EcranCtx.Provider>
  );
}

// L'en-tête de la section « Tâches » du collectif : pas de projet, pas d'onglets.
function EnTeteDuCollectif({ donnees, titre }: { donnees: TachesDuProjet | undefined; titre: RefObject<HTMLHeadingElement | null> }) {
  const p = donnees?.projet;
  const todoset = donnees?.todoset;
  const [annonce, setAnnonce] = useState("");
  const minuteur = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const annoncer = (message: string) => {
    setAnnonce("");
    clearTimeout(minuteur.current);
    minuteur.current = setTimeout(() => setAnnonce(message), 50);
  };
  useEffect(() => () => clearTimeout(minuteur.current), []);
  return (
    <header className="flex flex-col gap-2">
      <h1 ref={titre} tabIndex={-1} className={`m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre ${titreFocus}`}>
        {p?.name ?? "Tâches"}
      </h1>
      <p className="m-0 max-w-[60ch] text-encre-douce">Les listes et les tâches du collectif, hors projet. Tous les membres actifs y ont accès et peuvent s'y assigner.</p>
      {p && todoset && <GestesDeLOutil todoset={todoset} hubId={p.hub_id} projetId={COLLECTIF} lectureSeule={p.read_only} annoncer={annoncer} />}
      {annonce !== "" && (
        <p role="status" className="sr-only">
          {annonce}
        </p>
      )}
    </header>
  );
}

function EnTete({ donnees, titre }: { donnees: TachesDuProjet | undefined; titre: RefObject<HTMLHeadingElement | null> }) {
  const p = donnees?.projet;
  const todoset = donnees?.todoset;
  const [annonce, setAnnonce] = useState("");
  const minuteur = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const annoncer = (message: string) => {
    setAnnonce("");
    clearTimeout(minuteur.current);
    minuteur.current = setTimeout(() => setAnnonce(message), 50);
  };
  useEffect(() => () => clearTimeout(minuteur.current), []);
  const onglet =
    "-mb-px inline-flex min-h-11 items-center border-b-[3px] px-0 text-corps font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
  // ··· sits in the header band (title / tabs), top-right, same placement as Messages GestesDeLOutil.
  return (
    <header className="flex flex-col gap-3">
      <Breadcrumb items={[{ libelle: "Projets", to: "/projets" }, ...(p ? [{ libelle: p.name, to: `/projets/${p.id}` }] : [])]} />
      <div className="flex flex-wrap items-center gap-3">
        <h1 id="titre-projet" ref={titre} tabIndex={-1} className={`m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre [overflow-wrap:anywhere] ${titreFocus}`}>
          {p?.name ?? "Tâches"}
        </h1>
        {p?.read_only && <span className="rounded-full bg-tuile-ble px-2.5 py-0.5 text-pastille font-bold text-ton-attention">Lecture seule</span>}
        {p?.archived && <span className="rounded-full bg-tuile-lavande px-2.5 py-0.5 text-pastille font-bold text-encre-douce">Archivé</span>}
      </div>
      {p && (
        <nav aria-label="Onglets du projet" className="mt-2 flex flex-wrap items-end gap-x-7 border-b border-encre/12">
          <Link to={`/projets/${p.id}`} className={`${onglet} border-transparent text-texte-discret hover:text-encre`}>
            Accueil du projet
          </Link>
          {p.outils.messages && (
            <Link to={`/projets/${p.id}/messages`} className={`${onglet} border-transparent text-texte-discret hover:text-encre`}>
              Messages
            </Link>
          )}
          <Link to={`/projets/${p.id}/taches`} aria-current="page" className={`${onglet} border-prune text-encre`}>
            Tâches
          </Link>
          {p.outils.documents && (
            <Link to={`/projets/${p.id}/documents`} className={`${onglet} border-transparent text-texte-discret hover:text-encre`}>
              Documents
            </Link>
          )}
        </nav>
      )}
      {p && todoset && (
        <GestesDeLOutil
          todoset={todoset}
          hubId={p.hub_id}
          projetId={String(p.id)}
          lectureSeule={p.read_only}
          annoncer={annoncer}
        />
      )}
      {annonce !== "" && (
        <p role="status" className="sr-only">
          {annonce}
        </p>
      )}
    </header>
  );
}

function Tableau({ donnees, onVider, titre }: { donnees: TachesDuProjet; onVider: () => void; titre: RefObject<HTMLElement | null> }) {
  const ecran = useEcran();
  const todoset = donnees.todoset!;
  // #792 : les listes entièrement terminées se replient ; l'état de départ est
  // la préférence retenue par l'écran v1. Dépliées, elles reprennent leur
  // place dans l'ordre v1, sans être mises à part.
  const [afficherTerminees, setAfficherTerminees] = useState(todoset.listes_terminees_affichees);
  // Le choix est retenu par personne (PATCH …/todoset) ; s'il n'a pas pu l'être, la vue revient en arrière et le dit.
  const retenir = useRetenirListesTerminees(ecran.projetId);
  const [erreurTerminees, setErreurTerminees] = useState<string | null>(null);
  const basculerTerminees = () => {
    if (retenir.isPending) return;
    const voulu = !afficherTerminees;
    setErreurTerminees(null);
    setAfficherTerminees(voulu);
    retenir.mutate(
      { affichees: voulu, hubId: ecran.hubId },
      {
        onError: (e) => {
          // En prise d'identité le serveur refuse de retenir le choix (403) : la vue bascule quand même, sans rien retenir (v1).
          if (e instanceof ApiError && e.code === "impersonation_refused") return;
          setAfficherTerminees(!voulu);
          setErreurTerminees("Ton choix n'a pas pu être retenu. Réessaie.");
        },
      },
    );
  };
  // Sous un filtre, les listes terminées ne se replient plus (v1) : on montre ce qui correspond.
  const filtre = !!todoset.filtre;
  const nbTerminees = filtre ? 0 : todoset.listes.filter((l) => l.terminee).length;
  const visibles = afficherTerminees || filtre ? todoset.listes : todoset.listes.filter((l) => !l.terminee);
  const libres = todoset.libres;
  const avecLibres = libres.taches.length > 0 || libres.terminees.length > 0;
  const rien = todoset.listes.length === 0 && !avecLibres && !filtre;
  // L'ordre des listes (v1 #738) : monter ou descendre parmi celles qu'on voit ;
  // les listes terminées repliées gardent leur place relative.
  const ordonner = useOrdonnerListes(ecran.projetId);
  const [erreurOrdre, setErreurOrdre] = useState<string | null>(null);
  const bouger = (liste: ListeTaches, vers: "haut" | "bas") => {
    if (ordonner.isPending) return;
    const ids = visibles.map((l) => l.id);
    const nouveau = deplacerDansLOrdre(
      todoset.listes.map((l) => l.id),
      ids,
      liste.id,
      vers,
    );
    if (!nouveau) return;
    const rang = ids.indexOf(liste.id) + (vers === "haut" ? -1 : 1);
    setErreurOrdre(null);
    ordonner.mutate(
      { todosetId: todoset.id, ids: nouveau, hubId: ecran.hubId },
      {
        onSuccess: () => {
          ecran.annoncer(`Liste « ${liste.title} » déplacée : ${rang + 1} sur ${ids.length}.`);
          window.setTimeout(() => document.getElementById(`ordre-liste-${liste.id}-${vers === "haut" ? "haut" : "bas"}`)?.focus());
        },
        onError: (e) => setErreurOrdre(e instanceof ApiError && e.code === "read_only_project" ? "Tu lis ce projet sans pouvoir y écrire." : "L'ordre n'a pas pu être changé. Rien n'a été modifié."),
      },
    );
  };

  return (
    <>
      {!ecran.lectureSeule && !ecran.collectif && (
        <div className="flex flex-wrap items-center gap-x-4 text-sm">
          <Link to={`/projets/${ecran.projetId}/taches/modeles`} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focusable}`}>
            Utiliser un modèle de liste
          </Link>
        </div>
      )}
      {ecran.selection && ecran.selection.length > 0 && (
        <BarreGroupee
          ids={ecran.selection}
          todoset={todoset}
          hubId={ecran.hubId}
          projetId={ecran.projetId}
          annoncer={ecran.annoncer}
          onVider={onVider}
          apres={() => window.setTimeout(() => titre.current?.focus())}
        />
      )}
      {filtre && todoset.listes.length === 0 && !avecLibres && (
        <p role="status" className="m-0 text-encre-douce">
          Aucune tâche ne correspond à « {todoset.filtre} ».
        </p>
      )}
      {ecran.enReact && ecran.deplacerLOutil && !ecran.lectureSeule && (
        <DeplacerLesListes
          todosetId={todoset.id}
          hubId={ecran.hubId}
          projetId={ecran.projetId}
          nbListes={todoset.listes.length}
          destinations={todoset.destinations ?? []}
          annoncer={ecran.annoncer}
        />
      )}
      {erreurOrdre && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreurOrdre}
        </p>
      )}
      {!ecran.lectureSeule && <NouvelleListe donnees={todoset} vide={rien} />}

      {avecLibres && (
        <section aria-label="Tâches libres" className="flex flex-col">
          <Lignes taches={libres.taches} replis={[`ajout-libres-${todoset.id}`, `pli-libres-${todoset.id}`]} conteneurId={libres.list_id ?? undefined} />
          <Accomplies bloc={`libres-${todoset.id}`} taches={libres.terminees} replis={[`ajout-libres-${todoset.id}`]} />
        </section>
      )}
      {!ecran.lectureSeule && <Ajout conteneur={{ kind: "libre", todosetId: todoset.id }} nom="les tâches libres" />}

      {rien && ecran.lectureSeule && (
        <EmptyState titre="Pas encore de tâche" phrase={ecran.collectif ? "Les tâches du collectif apparaîtront ici." : "Les tâches de ce projet apparaîtront ici."} />
      )}

      {nbTerminees > 0 && (
        <div>
          <button
            id={`listes-terminees-${todoset.id}`}
            type="button"
            aria-expanded={afficherTerminees}
            aria-describedby={erreurTerminees ? `erreur-terminees-${todoset.id}` : undefined}
            onClick={basculerTerminees}
            className={`${bouton} rounded-full border border-encre/14 bg-white text-sm font-normal text-encre-douce hover:text-encre`}
          >
            {afficherTerminees
              ? nbTerminees > 1
                ? `Masquer les ${nbTerminees} listes terminées`
                : "Masquer la liste terminée"
              : nbTerminees > 1
                ? `Afficher les ${nbTerminees} listes terminées`
                : "Afficher la liste terminée"}
          </button>
          {erreurTerminees && (
            <p id={`erreur-terminees-${todoset.id}`} role="alert" className="m-0 text-sm font-bold text-alerte">
              {erreurTerminees}
            </p>
          )}
        </div>
      )}

      {visibles.map((l, i) => (
        <Liste key={l.id} liste={l} rang={i} sur={visibles.length} occupe={ordonner.isPending} onBouger={(vers) => bouger(l, vers)} />
      ))}
    </>
  );
}

// « Me notifier… » (v1 ISC-890) and « Copier le lien » behind ···, same pattern as Messages GestesDeLOutil.
const itemMenu = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focusable}`;

function GestesDeLOutil({
  todoset,
  hubId,
  projetId,
  lectureSeule,
  annoncer,
}: {
  todoset: TodosetProjet;
  hubId: number;
  projetId: string;
  lectureSeule: boolean;
  annoncer: (message: string) => void;
}) {
  const suivre = useAbonnementOutil(projetId);
  const [abonne, setAbonne] = useState(todoset.abonne ?? false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [ouvert, setOuvert] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const liste = useRef<HTMLDivElement>(null);
  const idMenu = useId();
  useEffect(() => setAbonne(todoset.abonne ?? false), [todoset.abonne]);

  useEffect(() => {
    if (!ouvert) return;
    const dehors = (e: MouseEvent) => {
      const cible = e.target as Node;
      if (!liste.current?.contains(cible) && !declencheur.current?.contains(cible)) setOuvert(false);
    };
    document.addEventListener("mousedown", dehors);
    return () => document.removeEventListener("mousedown", dehors);
  }, [ouvert]);

  useEffect(() => {
    if (!ouvert) return;
    liste.current?.querySelector<HTMLElement>('[role="menuitem"]')?.focus();
  }, [ouvert]);

  const fermer = () => {
    setOuvert(false);
    declencheur.current?.focus();
  };

  const items = () => [...(liste.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  const surTouche = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const aller = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown") aller(i + 1);
    else if (e.key === "ArrowUp") aller(i - 1);
    else if (e.key === "Home") aller(0);
    else if (e.key === "End") aller(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      fermer();
    }
  };

  const basculer = () => {
    if (suivre.isPending) return;
    const voulu = !abonne;
    setErreur(null);
    setOuvert(false);
    declencheur.current?.focus();
    suivre.mutate(
      { todosetId: todoset.id, suivre: voulu, hubId },
      {
        onSuccess: () => {
          setAbonne(voulu);
          annoncer(voulu ? "Tu seras notifié·e quand des tâches sont ajoutées." : "Tu ne seras plus notifié·e quand des tâches sont ajoutées.");
        },
        onError: () => setErreur("Ton choix n'a pas pu être retenu. Réessaie."),
      },
    );
  };

  const copier = () => {
    setOuvert(false);
    declencheur.current?.focus();
    copierTexte(window.location.href, annoncer);
  };

  return (
    <div className="flex flex-col items-end gap-2">
      <div className="relative">
        <button
          ref={declencheur}
          type="button"
          aria-haspopup="menu"
          aria-expanded={ouvert}
          aria-controls={ouvert ? idMenu : undefined}
          aria-label="Plus d'actions"
          title="Plus d'actions"
          onClick={() => setOuvert((o) => !o)}
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste ${focusable}`}
        >
          <span aria-hidden="true">···</span>
        </button>
        {ouvert && (
          <div
            ref={liste}
            id={idMenu}
            role="menu"
            aria-label="Plus d'actions"
            onKeyDown={surTouche}
            className="absolute right-0 top-full z-20 mt-1 w-72 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg"
          >
            {!lectureSeule && (
              <button type="button" role="menuitem" aria-pressed={abonne} aria-disabled={suivre.isPending || undefined} onClick={basculer} className={itemMenu}>
                {abonne ? "Ne plus me notifier quand des tâches sont ajoutées" : "Me notifier quand des tâches sont ajoutées"}
              </button>
            )}
            <button type="button" role="menuitem" onClick={copier} className={itemMenu}>
              Copier le lien
            </button>
          </div>
        )}
      </div>
      {erreur && (
        <p role="alert" className="m-0 w-full text-right text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}

// List-card ··· : move/copy, add group, reorder, same keyboard menu pattern as tool GestesDeLOutil.
function MenuActionsListe({
  declencheurRef,
  ariaLabel,
  liste,
  rang,
  sur,
  occupe,
  onBouger,
  onAjouterGroupe,
  onTransformer,
}: {
  declencheurRef: RefObject<HTMLButtonElement | null>;
  ariaLabel: string;
  liste: ListeTaches;
  rang: number;
  sur: number;
  occupe: boolean;
  onBouger: (vers: "haut" | "bas") => void;
  onAjouterGroupe: () => void;
  onTransformer?: () => void;
}) {
  const ecran = useEcran();
  const [ouvert, setOuvert] = useState(false);
  const menu = useRef<HTMLDivElement>(null);
  const idMenu = useId();
  const premier = rang === 0;
  const dernier = rang === sur - 1;
  const avecOrdre = sur >= 2;

  useEffect(() => {
    if (!ouvert) return;
    const dehors = (e: MouseEvent) => {
      const cible = e.target as Node;
      if (!menu.current?.contains(cible) && !declencheurRef.current?.contains(cible)) setOuvert(false);
    };
    document.addEventListener("mousedown", dehors);
    return () => document.removeEventListener("mousedown", dehors);
  }, [ouvert, declencheurRef]);

  useEffect(() => {
    if (!ouvert) return;
    menu.current?.querySelector<HTMLElement>('[role="menuitem"]')?.focus();
  }, [ouvert]);

  const fermer = () => {
    setOuvert(false);
    declencheurRef.current?.focus();
  };

  const items = () => [...(menu.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  const surTouche = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const aller = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown") aller(i + 1);
    else if (e.key === "ArrowUp") aller(i - 1);
    else if (e.key === "Home") aller(0);
    else if (e.key === "End") aller(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      fermer();
    }
  };

  return (
    <div className="relative flex-none">
      <button
        ref={declencheurRef}
        type="button"
        aria-haspopup="menu"
        aria-expanded={ouvert}
        aria-controls={ouvert ? idMenu : undefined}
        aria-label={ariaLabel}
        title={ariaLabel}
        onClick={() => setOuvert((o) => !o)}
        className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste ${focusable}`}
      >
        <span aria-hidden="true">···</span>
      </button>
      {ouvert && (
        <div
          ref={menu}
          id={idMenu}
          role="menu"
          aria-label={ariaLabel}
          onKeyDown={surTouche}
          className="absolute right-0 top-full z-20 mt-1 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg"
        >
          <Link
            role="menuitem"
            to={`${ecran.versListe(liste.id)}#gestes-de-l-element`}
            onClick={() => setOuvert(false)}
            className={`${itemMenu} no-underline`}
          >
            Déplacer ou copier <span className="sr-only">la liste {liste.title}</span>
          </Link>
          {ecran.migrable && (
            <Link role="menuitem" to={`${ecran.versListe(liste.id)}#deplacer-vers-taches`} onClick={() => setOuvert(false)} className={`${itemMenu} no-underline`}>
              Déplacer vers Tâches <span className="sr-only">la liste {liste.title}</span>
            </Link>
          )}
          <button
            type="button"
            role="menuitem"
            onClick={() => {
              setOuvert(false);
              onAjouterGroupe();
            }}
            className={itemMenu}
          >
            Ajouter un groupe <span className="sr-only">à la liste {liste.title}</span>
          </button>
          {onTransformer && (
            <button
              type="button"
              role="menuitem"
              onClick={() => {
                setOuvert(false);
                onTransformer();
              }}
              className={itemMenu}
            >
              Transformer en groupe d'une autre liste
            </button>
          )}
          {avecOrdre && (
            <>
              <button
                id={`ordre-liste-${liste.id}-haut`}
                type="button"
                role="menuitem"
                aria-disabled={premier || occupe || undefined}
                aria-label={`Monter la liste ${liste.title}`}
                onClick={() => {
                  if (premier || occupe) return;
                  onBouger("haut");
                }}
                className={`${itemMenu} aria-disabled:opacity-40`}
              >
                Monter
              </button>
              <button
                id={`ordre-liste-${liste.id}-bas`}
                type="button"
                role="menuitem"
                aria-disabled={dernier || occupe || undefined}
                aria-label={`Descendre la liste ${liste.title}`}
                onClick={() => {
                  if (dernier || occupe) return;
                  onBouger("bas");
                }}
                className={`${itemMenu} aria-disabled:opacity-40`}
              >
                Descendre
              </button>
            </>
          )}
        </div>
      )}
    </div>
  );
}

function Liste({
  liste,
  rang,
  sur,
  occupe,
  onBouger,
}: {
  liste: ListeTaches;
  rang: number;
  sur: number;
  occupe: boolean;
  onBouger: (vers: "haut" | "bas") => void;
}) {
  const ecran = useEcran();
  // Les gestes d'organisation (groupes, ordre) vivent dans l'onglet du projet.
  const organiser = ecran.enReact && !ecran.lectureSeule;
  const titreId = `liste-${liste.id}`;
  const avecGroupes = liste.groupes.length > 0;
  const ajout = !ecran.lectureSeule && <Ajout conteneur={{ kind: "liste", id: liste.id }} nom={`la liste « ${liste.title} »`} />;
  const [groupeOuvert, setGroupeOuvert] = useState(false);
  const [transformation, setTransformation] = useState(false);
  const autres = (ecran.autresListes ?? []).filter((l) => l.id !== liste.id);
  // Double clic sur le nom : on le change sur place.
  const [renommage, setRenommage] = useState(false);
  const renommerListe = useUpdateTodolist(ecran.projetId, liste.id);
  const declencheurMenu = useRef<HTMLButtonElement>(null);
  const TitreListe = ecran.niveau === 3 ? "h3" : "h2";
  const TitreGroupe = ecran.niveau === 3 ? "h4" : "h3";
  const libelleMenu = `Actions de la liste ${liste.title}`;
  return (
    <section aria-labelledby={titreId} className="flex flex-col rounded-2xl border border-encre/10 bg-white px-4 py-3 shadow-sm sm:px-6">
      <div className="flex items-start justify-between gap-2">
        <TitreListe id={titreId} tabIndex={-1} className={`m-0 min-w-0 flex-1 text-xl font-black text-encre [overflow-wrap:anywhere] ${titreFocus}`}>
          {ecran.enReact && renommage ? (
            <TitreEnEdition
              valeur={liste.title}
              libelle={`Nom de la liste ${liste.title}`}
              className="text-xl font-black"
              onFermer={() => setRenommage(false)}
              enregistrer={(title, fin) =>
                renommerListe.mutate(
                  { hubId: ecran.hubId, title },
                  { onSuccess: () => ecran.annoncer(`Liste renommée « ${title} ».`), onError: () => ecran.annoncer("La liste n'a pas pu être renommée."), onSettled: fin },
                )
              }
            />
          ) : ecran.enReact ? (
            <LienDoubleClic
              to={ecran.versListe(liste.id)}
              onDoubleClic={ecran.lectureSeule ? undefined : () => setRenommage(true)}
              className={`inline-flex min-h-11 items-center text-encre no-underline hover:underline ${focusable}`}
            >
              {liste.title}
            </LienDoubleClic>
          ) : (
            <a href={ouvrirRecording(liste.id)} className={`inline-flex min-h-11 items-center text-encre no-underline hover:underline ${focusable}`}>
              {liste.title}
            </a>
          )}
        </TitreListe>
        {organiser && (
          <MenuActionsListe
            declencheurRef={declencheurMenu}
            ariaLabel={libelleMenu}
            liste={liste}
            rang={rang}
            sur={sur}
            occupe={occupe}
            onBouger={onBouger}
            onAjouterGroupe={() => setGroupeOuvert(true)}
            onTransformer={autres.length > 0 ? () => setTransformation(true) : undefined}
          />
        )}
      </div>
      {liste.description && <p className="m-0 mt-1 text-sm text-texte-discret [overflow-wrap:anywhere]">{liste.description}</p>}
      {organiser && (
        <AjouterGroupe
          listeId={liste.id}
          listeTitre={liste.title}
          hubId={ecran.hubId}
          projetId={ecran.projetId}
          annoncer={ecran.annoncer}
          ouvert={groupeOuvert}
          onOuvertChange={setGroupeOuvert}
          sansBouton
          focusRetour={declencheurMenu}
        />
      )}
      {organiser && transformation && (
        <TransformerEnGroupe
          liste={liste}
          autres={autres}
          avecDescription={!!liste.description}
          hubId={ecran.hubId}
          projetId={ecran.projetId}
          annoncer={ecran.annoncer}
          onFermer={() => {
            setTransformation(false);
            window.setTimeout(() => declencheurMenu.current?.focus());
          }}
          onFait={(cible) => {
            setTransformation(false);
            window.setTimeout(() => document.getElementById(`liste-${cible}`)?.focus());
          }}
        />
      )}
      <Lignes taches={liste.taches} replis={[`ajout-${liste.id}`, `pli-${liste.id}`, titreId]} conteneurId={liste.id} />
      {/* Comme la v1 : avec des groupes, l'ajout de la liste remonte sous ses tâches non groupées. */}
      {avecGroupes && ajout}
      {liste.groupes.map((g) => (
        <div key={g.id} className="mt-3 flex flex-col">
          <EnTeteGroupe g={g} listeId={liste.id} freres={liste.groupes} Titre={TitreGroupe} />
          <Lignes taches={g.taches} replis={[`ajout-${g.id}`, `ajout-${liste.id}`, `pli-${liste.id}`, `groupe-${g.id}`]} conteneurId={g.id} />
          {!ecran.lectureSeule && <Ajout conteneur={{ kind: "liste", id: g.id }} nom={`le groupe « ${g.title} »`} />}
        </div>
      ))}
      <Accomplies bloc={String(liste.id)} taches={liste.terminees} replis={[`ajout-${liste.id}`, titreId]} />
      {!avecGroupes && ajout}
    </section>
  );
}

// L'en-tête d'un groupe : son nom (double clic pour le changer) et son menu
// (renommer, monter, descendre, transformer en liste, archiver).
function EnTeteGroupe({ g, listeId, freres, Titre }: { g: GroupeTaches; listeId: number; freres: GroupeTaches[]; Titre: "h2" | "h3" | "h4" }) {
  const ecran = useEcran();
  const organiser = ecran.enReact && !ecran.lectureSeule;
  const [renommage, setRenommage] = useState(false);
  const [ouvert, setOuvert] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const idMenu = useId();
  const renommer = useRenommerGroupe(ecran.projetId);
  const archiver = useArchiverGroupe(ecran.projetId);
  const ordonner = useOrdonnerGroupes(ecran.projetId);
  const promouvoir = usePromouvoir(ecran.projetId, ecran.hubId, ecran.annoncer);
  const ids = freres.map((x) => x.id);
  const rang = ids.indexOf(g.id);
  const libelle = `Actions du groupe ${g.title}`;
  const fermer = (rendre: boolean) => {
    setOuvert(false);
    if (rendre) window.setTimeout(() => declencheur.current?.focus());
  };
  const versLaListe = () => window.setTimeout(() => (document.getElementById(`liste-${listeId}`) ?? document.querySelector<HTMLElement>("h1"))?.focus());
  const bouger = (vers: "haut" | "bas") => {
    if (ordonner.isPending) return;
    const nouveau = deplacerDansLOrdre(ids, ids, g.id, vers);
    if (!nouveau) return;
    ordonner.mutate(
      { listeId, ids: nouveau, hubId: ecran.hubId },
      {
        onSuccess: () => ecran.annoncer(`Groupe « ${g.title} » déplacé : ${nouveau.indexOf(g.id) + 1} sur ${ids.length}.`),
        onError: () => ecran.annoncer("L'ordre des groupes n'a pas pu être changé. Rien n'a été modifié."),
      },
    );
  };
  return (
    <div className="flex items-center justify-between gap-2">
      <Titre id={`groupe-${g.id}`} tabIndex={-1} className={`m-0 min-w-0 flex-1 text-base font-bold text-encre [overflow-wrap:anywhere] ${titreFocus}`}>
        {renommage ? (
          <TitreEnEdition
            valeur={g.title}
            libelle={`Nom du groupe ${g.title}`}
            className="text-base font-bold"
            onFermer={() => setRenommage(false)}
            enregistrer={(title, fin) =>
              renommer.mutate(
                { groupeId: g.id, title, hubId: ecran.hubId },
                { onSuccess: () => ecran.annoncer(`Groupe renommé « ${title} ».`), onError: () => ecran.annoncer("Le groupe n'a pas pu être renommé."), onSettled: fin },
              )
            }
          />
        ) : (
          <span onDoubleClick={organiser ? () => setRenommage(true) : undefined} className="inline-flex min-h-11 items-center">
            {g.title}
          </span>
        )}
      </Titre>
      {organiser && (
        <div className="relative flex-none">
          <button
            ref={declencheur}
            type="button"
            aria-haspopup="menu"
            aria-expanded={ouvert}
            aria-controls={ouvert ? idMenu : undefined}
            aria-label={libelle}
            title={libelle}
            onClick={() => setOuvert((o) => !o)}
            className={`inline-flex h-9 w-9 items-center justify-center rounded-lg text-lg leading-none text-texte-discret hover:bg-survol-liste ${focusable}`}
          >
            <span aria-hidden="true">···</span>
          </button>
          <MenuContextuel id={idMenu} ouvert={ouvert} libelle={libelle} declencheurRef={declencheur} onFermer={fermer}>
            <button
              type="button"
              role="menuitem"
              className={itemMenuContextuel}
              onClick={() => {
                fermer(false);
                setRenommage(true);
              }}
            >
              Renommer le groupe
            </button>
            {ids.length > 1 && (
              <>
                <button
                  type="button"
                  role="menuitem"
                  aria-disabled={rang === 0 || ordonner.isPending || undefined}
                  className={itemMenuContextuel}
                  onClick={() => {
                    if (rang === 0) return;
                    fermer(true);
                    bouger("haut");
                  }}
                >
                  Monter
                </button>
                <button
                  type="button"
                  role="menuitem"
                  aria-disabled={rang === ids.length - 1 || ordonner.isPending || undefined}
                  className={itemMenuContextuel}
                  onClick={() => {
                    if (rang === ids.length - 1) return;
                    fermer(true);
                    bouger("bas");
                  }}
                >
                  Descendre
                </button>
              </>
            )}
            <button
              type="button"
              role="menuitem"
              aria-disabled={promouvoir.enCours || undefined}
              className={itemMenuContextuel}
              onClick={() => {
                fermer(false);
                promouvoir.lancer(g, versLaListe);
              }}
            >
              Transformer en liste
            </button>
            <button
              type="button"
              role="menuitem"
              aria-disabled={archiver.isPending || undefined}
              className={itemMenuContextuel}
              onClick={() => {
                if (archiver.isPending) return;
                fermer(false);
                archiver.mutate(
                  { groupeId: g.id, hubId: ecran.hubId },
                  {
                    onSuccess: () => {
                      ecran.annoncer(`Groupe « ${g.title} » archivé.`);
                      versLaListe();
                    },
                    onError: () => ecran.annoncer(`Le groupe « ${g.title} » n'a pas pu être archivé.`),
                  },
                );
              }}
            >
              Archiver le groupe
            </button>
          </MenuContextuel>
        </div>
      )}
    </div>
  );
}

// La liste seule, sous le H1 de sa page : ses tâches, ses groupes (titres de
// niveau 2), l'ajout, puis les accomplies VISIBLES, sans pli (v1 todolists/show).
function ListeSeule({ liste }: { liste: ListeTaches }) {
  const ecran = useEcran();
  const avecGroupes = liste.groupes.length > 0;
  const ajout = !ecran.lectureSeule && <Ajout conteneur={{ kind: "liste", id: liste.id }} nom={`la liste « ${liste.title} »`} />;
  return (
    <div className="flex flex-col">
      <Lignes taches={liste.taches} replis={[`ajout-${liste.id}`]} conteneurId={liste.id} />
      {avecGroupes && ajout}
      {liste.groupes.map((g) => (
        <section key={g.id} aria-labelledby={`groupe-${g.id}`} className="mt-3 flex flex-col">
          <EnTeteGroupe g={g} listeId={liste.id} freres={liste.groupes} Titre="h2" />
          <Lignes taches={g.taches} replis={[`ajout-${g.id}`, `ajout-${liste.id}`, `groupe-${g.id}`]} conteneurId={g.id} />
          {!ecran.lectureSeule && <Ajout conteneur={{ kind: "liste", id: g.id }} nom={`le groupe « ${g.title} »`} />}
        </section>
      ))}
      {!avecGroupes && ajout}
      {liste.terminees.length > 0 && (
        <section aria-labelledby={`accomplies-${liste.id}`} className="mt-4 flex flex-col">
          <h2 id={`accomplies-${liste.id}`} tabIndex={-1} className={`m-0 text-sm font-bold uppercase tracking-wide text-ton-succes ${titreFocus}`}>
            Accomplies
          </h2>
          <Lignes taches={liste.terminees} replis={[`accomplies-${liste.id}`, `ajout-${liste.id}`]} />
        </section>
      )}
    </div>
  );
}

// « Nouvelle liste » (v1 todosets/_new_list_form) : un nom, une description
// facultative. Créée, la liste prend sa place dans l'onglet, et le focus son titre.
// `vide` : rien à montrer encore, le déclencheur est alors l'état vide du design system.
function NouvelleListe({ donnees, vide }: { donnees: TodosetProjet; vide: boolean }) {
  const ecran = useEcran();
  const creer = useCreateTodolist(ecran.projetId);
  const ids = useId();
  const [ouvert, setOuvert] = useState(false);
  const [nom, setNom] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const [cible, setCible] = useState<string | null>(null);
  const declencheur = useRef<HTMLDivElement>(null);
  const champ = useRef<HTMLInputElement>(null);
  const editeur = useRef<EditeurHandle>(null);
  const refermer = useRef(false);

  useEffect(() => {
    if (ouvert) champ.current?.focus();
    else if (refermer.current) {
      refermer.current = false;
      declencheur.current?.querySelector("button")?.focus();
    }
  }, [ouvert]);

  // La liste créée apparaît au rechargement de l'onglet : son titre prend le
  // focus dès qu'il est rendu.
  useEffect(() => {
    if (cible === null) return;
    const el = document.getElementById(cible);
    if (!el) return;
    el.focus();
    setCible(null);
  }, [cible, donnees]);

  const fermer = () => {
    refermer.current = true;
    setOuvert(false);
    setNom("");
    setErreur(null);
  };

  const echouer = (texte: string) => {
    setErreur(texte);
    setNErreur((n) => n + 1);
    champ.current?.focus();
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    const titre = nom.trim();
    if (!titre) return echouer("Donne un nom à la liste.");
    setErreur(null);
    creer.mutate(
      { todosetId: donnees.id, hubId: ecran.hubId, title: titre, description: editeur.current?.html() ?? "" },
      {
        onSuccess: (r) => {
          setOuvert(false);
          setNom("");
          ecran.annoncer(`Liste « ${titre} » créée.`);
          setCible(`liste-${r.recording.id}`);
        },
        onError: (err) =>
          echouer(
            err instanceof ApiError && err.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire."
              : "La liste n'a pas pu être créée. Réessaie.",
          ),
      },
    );
  };

  if (!ouvert && vide) {
    return (
      <div ref={declencheur}>
        <EmptyState
          titre="Pas encore de tâche"
          phrase="Et si tu créais la première liste ? Tu peux aussi ajouter une tâche seule, juste en dessous."
          action={{ libelle: "Nouvelle liste", onClick: () => setOuvert(true) }}
        />
      </div>
    );
  }

  if (!ouvert) {
    return (
      <div ref={declencheur}>
        <button
          type="button"
          onClick={() => setOuvert(true)}
          className={`${bouton.replace("rounded-full", "rounded-icone")} bg-vert-action px-4 text-white hover:bg-vert-action-fort focus-visible:outline-offset-2`}
        >
          Nouvelle liste
        </button>
      </div>
    );
  }

  return (
    <form
      noValidate
      onSubmit={envoyer}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          fermer();
        }
      }}
      aria-label="Nouvelle liste"
      className="flex flex-col gap-4 rounded-2xl border border-encre/10 bg-white px-4 py-4 shadow-sm sm:px-6"
    >
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className="text-sm font-bold text-encre">
          Nom de la liste
        </label>
        <input
          ref={champ}
          id={`${ids}-nom`}
          type="text"
          value={nom}
          autoComplete="off"
          maxLength={500}
          readOnly={creer.isPending}
          aria-invalid={erreur ? true : undefined}
          aria-describedby={erreur ? `${ids}-erreur` : undefined}
          onChange={(e) => setNom(e.target.value)}
          className={`min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base font-bold text-encre sm:text-[15px] ${focusable}`}
        />
        {erreur && (
          <p key={nErreur} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {erreur}
          </p>
        )}
      </div>
      <Corps ids={ids} editeur={editeur} initial="" libelle="Description (facultative)" />
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="submit"
          aria-disabled={creer.isPending || undefined}
          className={`${bouton} bg-vert-action px-4 text-white focus-visible:outline-offset-2 aria-disabled:cursor-wait aria-disabled:opacity-70`}
        >
          {creer.isPending ? "Création…" : "Créer la liste"}
        </button>
        <button type="button" onClick={fermer} className={`${bouton} border border-encre/14 bg-white text-encre-douce`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// `conteneurId` : la liste ou le groupe où vivent ces tâches, pour « Insérer une tâche » sous l'une d'elles
// (absent des accomplies repliées : une tâche née « à faire » n'a pas sa place sous une accomplie).
// Sous le glisser-déposer, la liste est aussi une zone de dépôt (`data-depot`), même vide pendant le geste.
function Lignes({ taches, replis, conteneurId }: { taches: TacheProjet[]; replis: string[]; conteneurId?: number }) {
  const g = useGlisser();
  const depot = g.actif && conteneurId !== undefined;
  const tenu = depot && g.ordre?.[conteneurId!];
  let affichees = tenu ? tenu.map((id) => g.parId.get(id)).filter((t): t is TacheProjet => Boolean(t)) : taches;
  if (depot && g.glisse) affichees = affichees.filter((t) => t.id !== g.glisse!.tache.id);
  const empreinte = depot && g.glisse && g.cible?.conteneurId === conteneurId ? Math.min(g.cible.index, affichees.length) : -1;
  if (affichees.length === 0 && !(depot && g.glisse)) return null;
  const lignes = affichees.map((t) => <Ligne key={t.id} t={t} voisines={affichees} replis={replis} conteneurId={conteneurId} />);
  if (empreinte >= 0) lignes.splice(empreinte, 0, <Empreinte key="empreinte" hauteur={g.glisse!.hauteur} />);
  return (
    <ul
      data-depot={depot ? conteneurId : undefined}
      className={`m-0 list-none p-0 ${depot && g.glisse && affichees.length === 0 && empreinte < 0 ? "min-h-11 rounded-xl border-2 border-dashed border-encre/10" : ""}`}
    >
      {lignes}
    </ul>
  );
}

// Les accomplies d'un bloc, repliées par défaut (v1 : « N accomplies »).
function Accomplies({ bloc, taches, replis }: { bloc: string; taches: TacheProjet[]; replis: string[] }) {
  const [ouvert, setOuvert] = useState(false);
  if (taches.length === 0) return null;
  const compte = taches.length > 1 ? `les ${taches.length} accomplies` : "l'accomplie";
  return (
    <details className="group mt-1" open={ouvert} onToggle={(e) => setOuvert(e.currentTarget.open)}>
      <summary id={`pli-${bloc}`} className={`inline-flex min-h-11 cursor-pointer items-center gap-2 text-texte-discret hover:text-encre ${focusable}`}>
        <span aria-hidden="true" className="inline-flex w-11 justify-center text-ton-succes transition-transform group-open:rotate-90">
          ›
        </span>
        {ouvert ? `Masquer ${compte}` : `Afficher ${compte}`}
      </summary>
      <Lignes taches={taches} replis={[`pli-${bloc}`, ...replis]} />
    </details>
  );
}

function Ligne({ t, voisines, replis, conteneurId }: { t: TacheProjet; voisines: TacheProjet[]; replis: string[]; conteneurId?: number }) {
  const ecran = useEcran();
  const glisser = useGlisser();
  const ligne = useRef<HTMLLIElement>(null);
  const poignee = useRef<HTMLButtonElement>(null);
  // La poignée : glisser la ligne, ou cliquer pour son menu (modifier, déplacer, archiver, supprimer).
  const avecPoignee = glisser.actif && conteneurId !== undefined && !t.completed;
  const [renommage, setRenommage] = useState(false);
  const [panneau, setPanneau] = useState<"deplacer" | "supprimer" | "assigner" | null>(null);
  const renommer = useUpdateTodo(ecran.projetId, t.id);
  // « Insérer une tâche » sous celle-ci (v1 `apres`) : le formulaire s'ouvre juste dessous.
  const [insertion, setInsertion] = useState(false);
  const declencheurInsertion = useRef<HTMLButtonElement>(null);
  const apresInsertion = useFocusApres();
  const { completing, begin, cancel } = useTaskCheckOff();
  const flourish = completingClasses(completing, !t.completed);
  const peutInserer = conteneurId !== undefined && !ecran.lectureSeule && !t.completed;
  const enCours = ecran.enCours?.id === t.id;
  const cochee = completing || (enCours ? ecran.enCours!.fait : t.completed);
  const enRetard = !t.completed && !!t.due_on && ecartEnJours(t.due_on, ecran.date) < 0;
  useEffect(() => {
    if (ecran.echec === t.id) cancel();
  }, [ecran.echec, t.id, cancel]);
  const boite = (
    <span
      aria-hidden="true"
      className={`flex h-5 w-5 items-center justify-center rounded-md border-2 text-xs font-black ${cochee ? "border-ton-succes/40 bg-ton-succes text-white" : "border-filet-champ"} ${flourish.box}`}
    >
      {cochee ? "✓" : ""}
    </span>
  );
  const cocher = () => {
    if (ecran.occupe || completing) return;
    const focusAtClick = document.activeElement;
    if (t.completed) ecran.basculer(t, voisines, replis, focusAtClick);
    else begin(() => ecran.basculer(t, voisines, replis, focusAtClick));
  };

  const fermerPanneau = () => {
    const depuis = panneau;
    setPanneau(null);
    window.setTimeout(() => (depuis === "assigner" && boutonAssigner.current ? boutonAssigner.current : poignee.current)?.focus());
  };
  const boutonAssigner = useRef<HTMLButtonElement>(null);
  const peutAssigner = ecran.enReact && !ecran.lectureSeule && !t.completed && ecran.personnes.length > 0;

  return (
    <li ref={ligne} data-tache={conteneurId !== undefined ? t.id : undefined} className={`group/ligne relative flex flex-wrap items-start gap-2 py-0.5 ${flourish.row}`}>
      {avecPoignee && (
        <PoigneeTache
          t={t}
          poignee={poignee}
          onPointerDown={(e) => ligne.current && glisser.commencer(e, t, conteneurId!, ligne.current)}
          aGlisse={glisser.aGlisse}
          onModifier={() => setRenommage(true)}
          onPanneau={setPanneau}
        />
      )}
      {t.completable && !ecran.lectureSeule ? (
        <button
          id={`case-${t.id}`}
          type="button"
          role="checkbox"
          aria-checked={cochee}
          aria-label={t.title}
          aria-disabled={ecran.occupe || completing || undefined}
          aria-describedby={ecran.echec === t.id ? `erreur-${t.id}` : undefined}
          onClick={cocher}
          className={`-ml-3 flex h-11 w-11 flex-none items-center justify-center rounded-lg aria-disabled:cursor-wait ${focusable}`}
        >
          {boite}
        </button>
      ) : t.completable ? (
        <span role="img" aria-label={t.completed ? "Tâche accomplie" : "Tâche à faire"} className="-ml-3 flex h-11 w-11 flex-none items-center justify-center">
          {boite}
        </span>
      ) : (
        // Une série : ↻ à la place de la case, nommé par sa règle (v1 `recurrence_label`).
        <span
          role="img"
          aria-label={t.recurrence?.label ?? "Tâche récurrente"}
          title={t.recurrence?.label ?? "Tâche récurrente"}
          className="-ml-3 flex h-11 w-11 flex-none items-center justify-center text-lg text-encre"
        >
          ↻
        </span>
      )}
      <div className="flex min-w-0 flex-1 flex-col gap-x-2 pb-1 sm:flex-row sm:flex-wrap sm:items-center sm:pb-0">
        {renommage ? (
          <TitreEnEdition
            valeur={t.title}
            libelle={`Titre de la tâche ${t.title}`}
            onFermer={() => setRenommage(false)}
            enregistrer={(title, fin) =>
              renommer.mutate(
                { hubId: ecran.hubId, fields: { title } },
                { onSuccess: () => ecran.annoncer(`Tâche renommée « ${title} ».`), onError: () => ecran.annoncer("La tâche n'a pas pu être renommée."), onSettled: fin },
              )
            }
          />
        ) : (
          <LienTache
            id={t.id}
            onDoubleClic={ecran.lectureSeule || !ecran.enReact ? undefined : () => setRenommage(true)}
            className={`inline-flex min-h-11 min-w-0 items-center py-1 leading-snug [overflow-wrap:anywhere] hover:underline ${t.completed || completing ? "text-texte-discret" : "text-encre"} no-underline ${focusable} ${flourish.title}`}
          >
            {t.title}
          </LienTache>
        )}
        <Badges t={t} enRetard={enRetard} />
        {ecran.echec === t.id && (
          <p id={`erreur-${t.id}`} className="m-0 basis-full text-sm text-alerte">
            Ça n'a pas marché. Réessaie.
          </p>
        )}
      </div>
      {ecran.selection && (
        <label className="inline-flex h-11 w-11 flex-none cursor-pointer items-center justify-center">
          <input
            type="checkbox"
            checked={ecran.selection.includes(t.id)}
            onChange={() => ecran.basculerSelection(t.id)}
            aria-label={`Sélectionner « ${t.title} »`}
            className={`h-5 w-5 rounded border-encre/20 text-encre ${focusable}`}
          />
        </label>
      )}
      {peutAssigner && (
        <button
          ref={boutonAssigner}
          type="button"
          aria-expanded={panneau === "assigner"}
          onClick={() => setPanneau((p) => (p === "assigner" ? null : "assigner"))}
          title="Assigner"
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret transition-opacity hover:text-encre md:opacity-0 md:group-hover/ligne:opacity-100 md:focus-visible:opacity-100 md:aria-expanded:opacity-100 ${focusable}`}
        >
          <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
            <circle cx="9" cy="8" r="4" />
            <path d="M2 21a7 7 0 0 1 14 0" />
            <path d="M19 8v6M16 11h6" />
          </svg>
          <span className="sr-only">Assigner « {t.title} »</span>
        </button>
      )}
      {peutInserer && (
        <button
          ref={declencheurInsertion}
          type="button"
          aria-expanded={insertion}
          onClick={() => setInsertion((v) => !v)}
          title="Insérer une tâche dessous"
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-lg font-bold text-texte-discret hover:text-encre ${focusable}`}
        >
          <span aria-hidden="true">+</span>
          <span className="sr-only">Insérer une tâche sous « {t.title} »</span>
        </button>
      )}
      {panneau === "deplacer" && (
        <div className="basis-full pl-8">
          <DeplacerTache t={t} onFermer={fermerPanneau} />
        </div>
      )}
      {panneau === "supprimer" && <SupprimerTache t={t} onFermer={fermerPanneau} />}
      {panneau === "assigner" && (
        <div className="basis-full pl-8">
          <AssignerTache t={t} personnes={ecran.personnes} hubId={ecran.hubId} projetId={ecran.projetId} annoncer={ecran.annoncer} onFermer={fermerPanneau} />
        </div>
      )}
      {insertion && peutInserer && (
        <div className="basis-full pl-8">
          <FormulaireAjout
            conteneur={{ kind: "liste", id: conteneurId }}
            nom={`sous « ${t.title} »`}
            champId={`insertion-${t.id}`}
            position={{ apres: t.id }}
            onFermer={(nouvelle) => {
              setInsertion(false);
              apresInsertion(() => declencheurInsertion.current);
              suivreLaTache(nouvelle, declencheurInsertion);
            }}
          />
        </div>
      )}
    </li>
  );
}

function LienTache({ id, className, title, children, onDoubleClic }: { id: number; className: string; title?: string; children: ReactNode; onDoubleClic?: () => void }) {
  const ecran = useEcran();
  return ecran.enReact ? (
    <LienDoubleClic to={ecran.versTache(id)} title={title} className={className} onDoubleClic={onDoubleClic}>
      {children}
    </LienDoubleClic>
  ) : (
    <a href={ecran.versTache(id)} title={title} className={className}>
      {children}
    </a>
  );
}

function Badges({ t, enRetard }: { t: TacheProjet; enRetard: boolean }) {
  const ecran = useEcran();
  const visibles = t.assignees.slice(0, 2);
  const reste = t.assignees.length - visibles.length;
  const occurrence = t.recurrence?.role === "instance" && t.recurrence.series_id ? t.recurrence : null;
  if (!t.due_on && t.assignees.length === 0 && !t.sous_taches && !occurrence && t.commentaires === 0 && !t.notes) return null;
  return (
    <span className="flex flex-wrap items-center gap-1.5 text-xs">
      {occurrence && (
        // Une occurrence mène à sa série, comme le ↻ de la v1.
        <LienTache
          id={occurrence.series_id!}
          title="Voir la série"
          className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded text-sm text-texte-discret no-underline hover:text-encre ${focusable}`}
        >
          <span aria-hidden="true">↻</span>
          <span className="sr-only">Voir la série{occurrence.label ? ` (${occurrence.label})` : ""}</span>
        </LienTache>
      )}
      {t.commentaires > 0 && (
        <span className="rounded-full bg-vert-action px-1.5 font-bold leading-5 text-white">
          <span aria-hidden="true">{t.commentaires}</span>
          <span className="sr-only">
            {t.commentaires} commentaire{t.commentaires > 1 ? "s" : ""}
          </span>
        </span>
      )}
      {t.notes && (
        <span role="img" aria-label="A des notes" title="A des notes" className="inline-flex text-texte-discret">
          <svg aria-hidden="true" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
            <path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z" />
            <path d="M14 2v6h6" />
          </svg>
        </span>
      )}
      {t.assignees.length > 0 && (
        <span role="img" aria-label={`Assignée à ${t.assignees.map((a) => a.name).join(", ")}`} className="inline-flex items-center gap-1">
          <span className="flex -space-x-1">
            {visibles.map((a) => (
              <Avatar key={a.id} name={a.name} size={22} />
            ))}
          </span>
          {reste > 0 && <span className="font-bold text-texte-discret">+{reste}</span>}
        </span>
      )}
      {t.due_on && (
        <span className={`rounded px-1.5 py-0.5 font-bold ${enRetard ? "bg-tuile-rose text-ton-erreur" : "bg-tuile-ble text-ton-attention"}`}>
          <span className="sr-only">{enRetard ? "En retard, échéance : " : "Échéance : "}</span>
          {/* Une accomplie garde sa date telle quelle (jj/mm, comme la v1), sans « il y a ». */}
          {t.completed ? jjmm(t.due_on) : echeance(t.due_on, ecran.date)}
        </span>
      )}
      {t.sous_taches && (
        <span className="rounded-full bg-tuile-lavande px-2 py-0.5 tabular-nums text-encre-douce">
          <span aria-hidden="true">
            ✓ {t.sous_taches.done}/{t.sous_taches.total}
          </span>
          <span className="sr-only">
            {t.sous_taches.done} sous-tâche{t.sous_taches.done > 1 ? "s" : ""} accomplie{t.sous_taches.done > 1 ? "s" : ""} sur {t.sous_taches.total}
          </span>
        </span>
      )}
    </span>
  );
}

// L'ajout rapide : un titre, Entrée. Le champ reste ouvert pour une saisie en
// rafale ; Échap ou « Annuler » le referme et rend le focus au déclencheur.
function Ajout({ conteneur, nom }: { conteneur: Conteneur; nom: string }) {
  const [ouvert, setOuvert] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const refermer = useRef(false);
  const cle = conteneur.kind === "libre" ? `libres-${conteneur.todosetId}` : String(conteneur.id);

  useEffect(() => {
    if (!ouvert && refermer.current) {
      refermer.current = false;
      declencheur.current?.focus();
    }
  }, [ouvert]);

  if (!ouvert) {
    return (
      <div>
        <button
          ref={declencheur}
          id={`ajout-${cle}`}
          type="button"
          onClick={() => setOuvert(true)}
          aria-label={`Ajouter une tâche dans ${nom}`}
          className={`-ml-3 inline-flex min-h-11 items-center gap-2 rounded-lg pr-3 text-[15px] text-prune underline ${focusable}`}
        >
          <span aria-hidden="true" className="flex h-11 w-11 items-center justify-center">
            <span className="h-5 w-5 rounded-md border-2 border-dashed border-encre/20" />
          </span>
          Ajouter une tâche
        </button>
      </div>
    );
  }

  return (
    <FormulaireAjout
      conteneur={conteneur}
      nom={nom}
      champId={`nouvelle-tache-${cle}`}
      onFermer={() => {
        refermer.current = true;
        setOuvert(false);
      }}
    />
  );
}

// Le formulaire d'ajout : un titre, Entrée. Sans `position` (ajout en fin), le champ reste ouvert pour la
// suivante ; avec (en tête, ou sous une tâche), la tâche née referme le formulaire et `onFermer` reçoit son id,
// pour que le focus la suive. Le champ prend le focus à l'ouverture.
function FormulaireAjout({
  conteneur,
  nom,
  champId,
  position,
  onFermer,
}: {
  conteneur: Conteneur;
  nom: string;
  champId: string;
  position?: PositionAjout;
  onFermer: (nouvelle?: number) => void;
}) {
  const ecran = useEcran();
  const ajouter = useAjouterTache(ecran.projetId);
  const [titre, setTitre] = useState("");
  const [erreur, setErreur] = useState(false);
  const champ = useRef<HTMLInputElement>(null);

  useEffect(() => {
    champ.current?.focus();
  }, []);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    const texte = titre.trim();
    if (ajouter.isPending || !texte) return;
    setErreur(false);
    ajouter.mutate(
      { conteneur, title: texte, hubId: ecran.hubId, position },
      {
        onSuccess: (r) => {
          ecran.annoncer(`« ${texte} » ajoutée.`);
          if (position) onFermer(r?.recording?.id);
          else setTitre("");
        },
        onError: () => {
          setErreur(true);
          ecran.annoncer(`Impossible d'ajouter « ${texte} ». Réessaie.`);
          champ.current?.focus();
        },
      },
    );
  };

  return (
    <form
      onSubmit={envoyer}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onFermer();
        }
      }}
      className="flex flex-col gap-1 py-1"
    >
      {/* Le libellé visible est court ; le nom accessible garde la liste visée. */}
      <label htmlFor={champId} className="text-sm font-bold text-encre-douce">
        Nouvelle tâche
      </label>
      <div className="flex flex-wrap items-center gap-2">
        <input
          ref={champ}
          id={champId}
          type="text"
          value={titre}
          autoComplete="off"
          maxLength={500}
          aria-label={`Nouvelle tâche dans ${nom}`}
          aria-invalid={erreur}
          aria-describedby={erreur ? `${champId}-erreur` : undefined}
          placeholder="Une tâche à ne pas oublier…"
          onChange={(e) => setTitre(e.target.value)}
          className={`min-h-11 min-w-0 flex-1 basis-56 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focusable}`}
        />
        <button
          type="submit"
          aria-disabled={ajouter.isPending}
          className={`${bouton} bg-vert-action px-4 text-white focus-visible:outline-offset-2 aria-disabled:cursor-wait aria-disabled:opacity-70`}
        >
          Ajouter
        </button>
        <button type="button" onClick={() => onFermer()} className={`${bouton} border border-encre/14 bg-white text-encre-douce`}>
          Annuler
        </button>
      </div>
      {erreur && (
        <p id={`${champId}-erreur`} className="m-0 text-sm text-alerte">
          La tâche n'a pas pu être ajoutée. Réessaie.
        </p>
      )}
    </form>
  );
}

// Un lien qu'un double clic met en édition : le simple clic attend un instant
// qu'un second ne suive pas avant d'ouvrir la page. Au clavier (Entrée), il ouvre tout de suite.
const DELAI_DOUBLE_CLIC = 250;
function LienDoubleClic({
  to,
  className,
  title,
  children,
  onDoubleClic,
}: {
  to: string;
  className: string;
  title?: string;
  children: ReactNode;
  onDoubleClic?: () => void;
}) {
  const navigate = useNavigate();
  const minuteur = useRef<number | undefined>(undefined);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  return (
    <Link
      to={to}
      title={title ?? (onDoubleClic ? "Double clic pour renommer" : undefined)}
      className={className}
      onClick={(e) => {
        if (!onDoubleClic || e.detail === 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.button !== 0) return;
        e.preventDefault();
        window.clearTimeout(minuteur.current);
        if (e.detail > 1) return;
        minuteur.current = window.setTimeout(() => navigate(to), DELAI_DOUBLE_CLIC);
      }}
      onDoubleClick={(e) => {
        if (!onDoubleClic) return;
        e.preventDefault();
        window.clearTimeout(minuteur.current);
        onDoubleClic();
      }}
    >
      {children}
    </Link>
  );
}

// Le titre changé sur place : Entrée ou un clic ailleurs enregistre, Échap renonce.
export function TitreEnEdition({
  valeur,
  libelle,
  className = "",
  enregistrer,
  onFermer,
}: {
  valeur: string;
  libelle: string;
  className?: string;
  enregistrer: (titre: string, fin: () => void) => void;
  onFermer: () => void;
}) {
  const [texte, setTexte] = useState(valeur);
  const [envoi, setEnvoi] = useState(false);
  const champ = useRef<HTMLInputElement>(null);
  const fait = useRef(false);
  useEffect(() => {
    champ.current?.focus();
    champ.current?.select();
  }, []);
  const valider = () => {
    if (fait.current) return;
    const titre = texte.trim();
    fait.current = true;
    if (!titre || titre === valeur) return onFermer();
    setEnvoi(true);
    enregistrer(titre, onFermer);
  };
  return (
    <input
      ref={champ}
      type="text"
      aria-label={libelle}
      value={texte}
      maxLength={500}
      readOnly={envoi}
      onChange={(e) => setTexte(e.target.value)}
      onBlur={valider}
      onKeyDown={(e) => {
        if (e.key === "Enter") {
          e.preventDefault();
          valider();
        } else if (e.key === "Escape") {
          e.preventDefault();
          e.stopPropagation();
          fait.current = true;
          onFermer();
        }
      }}
      className={`min-h-11 w-full min-w-0 flex-1 rounded-lg border border-prune/40 bg-white px-2 text-encre shadow-sm focus:outline-2 focus:outline-prune ${className}`}
    />
  );
}

// La poignée d'une tâche : on la saisit pour glisser la ligne, on la clique pour son menu.
function PoigneeTache({
  t,
  poignee,
  onPointerDown,
  aGlisse,
  onModifier,
  onPanneau,
}: {
  t: TacheProjet;
  poignee: RefObject<HTMLButtonElement | null>;
  onPointerDown: (e: React.PointerEvent<HTMLElement>) => void;
  aGlisse: () => boolean;
  onModifier: () => void;
  onPanneau: (p: "deplacer" | "supprimer" | "assigner") => void;
}) {
  const ecran = useEcran();
  const [ouvert, setOuvert] = useState(false);
  const idMenu = useId();
  const archiver = useArchiveTodo(ecran.projetId, t.id);
  const fermer = (rendre: boolean) => {
    setOuvert(false);
    if (rendre) window.setTimeout(() => poignee.current?.focus());
  };
  const libelle = `Actions de la tâche ${t.title}`;
  return (
    <div className="relative -ml-2 flex-none">
      <button
        ref={poignee}
        type="button"
        aria-haspopup="menu"
        aria-expanded={ouvert}
        aria-controls={ouvert ? idMenu : undefined}
        aria-label={libelle}
        title="Glisser pour déplacer, cliquer pour le menu"
        onPointerDown={onPointerDown}
        onClick={() => {
          if (aGlisse()) return;
          setOuvert((o) => !o);
        }}
        className={`flex h-11 w-6 touch-none cursor-grab items-center justify-center rounded-md text-texte-discret transition-opacity hover:bg-survol-liste hover:text-encre active:cursor-grabbing md:opacity-0 md:group-hover/ligne:opacity-100 md:focus-visible:opacity-100 md:aria-expanded:opacity-100 ${focusable}`}
      >
        <svg aria-hidden="true" width="10" height="16" viewBox="0 0 10 16" fill="currentColor">
          <circle cx="2.5" cy="3" r="1.4" />
          <circle cx="7.5" cy="3" r="1.4" />
          <circle cx="2.5" cy="8" r="1.4" />
          <circle cx="7.5" cy="8" r="1.4" />
          <circle cx="2.5" cy="13" r="1.4" />
          <circle cx="7.5" cy="13" r="1.4" />
        </svg>
      </button>
      <MenuContextuel id={idMenu} ouvert={ouvert} libelle={libelle} declencheurRef={poignee} onFermer={fermer} aGauche>
        <button
          type="button"
          role="menuitem"
          className={itemMenuContextuel}
          onClick={() => {
            fermer(false);
            onModifier();
          }}
        >
          Modifier
        </button>
        <button
          type="button"
          role="menuitem"
          className={itemMenuContextuel}
          onClick={() => {
            fermer(false);
            onPanneau("deplacer");
          }}
        >
          Déplacer dans une autre liste
        </button>
        {ecran.personnes.length > 0 && (
          <button
            type="button"
            role="menuitem"
            className={itemMenuContextuel}
            onClick={() => {
              fermer(false);
              onPanneau("assigner");
            }}
          >
            Assigner
          </button>
        )}
        <button
          type="button"
          role="menuitem"
          aria-disabled={archiver.isPending || undefined}
          className={itemMenuContextuel}
          onClick={() => {
            if (archiver.isPending) return;
            fermer(true);
            archiver.mutate(
              { hubId: ecran.hubId, archiver: true },
              {
                onSuccess: () => ecran.annoncer(`« ${t.title} » est archivée.`),
                onError: () => ecran.annoncer(`« ${t.title} » n'a pas pu être archivée.`),
              },
            );
          }}
        >
          Archiver
        </button>
        <button
          type="button"
          role="menuitem"
          className={itemMenuContextuel.replace("text-encre", "text-alerte")}
          onClick={() => {
            fermer(false);
            onPanneau("supprimer");
          }}
        >
          Supprimer
        </button>
      </MenuContextuel>
    </div>
  );
}

// « Déplacer dans une autre liste » : les listes où ranger la tâche, ici et ailleurs, à chercher.
function DeplacerTache({ t, onFermer }: { t: TacheProjet; onFermer: () => void }) {
  const ecran = useEcran();
  const id = useId();
  const destinations = useTodoDestinations(ecran.projetId, t.id, true);
  const deplacer = useMoveTodo(ecran.projetId, t.id);
  const [choix, setChoix] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const groupes = destinations.data?.move ?? [];
  const options = [
    { valeur: "", libelle: "Choisis une liste" },
    ...groupes.flatMap((g) => g.entries.map((e) => ({ valeur: String(e.id), libelle: e.label, groupe: g.project.name }))),
  ];
  useEffect(() => {
    if (destinations.data) document.getElementById(`${id}-champ`)?.focus();
  }, [destinations.data, id]);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (deplacer.isPending) return;
    if (!choix) return setErreur("Choisis une liste.");
    const nom = options.find((o) => o.valeur === choix)?.libelle ?? "";
    setErreur(null);
    deplacer.mutate(
      { hubId: ecran.hubId, destinationId: Number(choix) },
      {
        onSuccess: () => {
          ecran.annoncer(`« ${t.title} » déplacée dans ${nom}.`);
          onFermer();
        },
        onError: () => setErreur("La tâche n'a pas pu être déplacée."),
      },
    );
  };
  return (
    <form
      noValidate
      onSubmit={envoyer}
      onKeyDown={(e) => {
        if (e.key === "Escape" && !e.defaultPrevented) {
          e.preventDefault();
          onFermer();
        }
      }}
      aria-label={`Déplacer « ${t.title} » dans une autre liste`}
      className="my-2 flex flex-col gap-3 rounded-xl border border-encre/10 bg-canevas/60 p-3"
    >
      {destinations.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des listes…
        </p>
      ) : destinations.isError ? (
        <p role="alert" className="m-0 font-bold text-alerte">
          Les listes n'ont pas pu être chargées.
        </p>
      ) : groupes.length === 0 ? (
        <p className="m-0 text-encre-douce">Aucune autre liste où la déplacer.</p>
      ) : (
        <ListeCherchable
          etiquette="Déplacer dans"
          etiquetteVisible="text-sm font-bold text-encre"
          options={options}
          valeur={choix}
          onChoisir={(v) => {
            setChoix(v);
            setErreur(null);
          }}
          inputId={`${id}-champ`}
          invalid={erreur ? true : undefined}
          describedBy={erreur ? `${id}-erreur` : undefined}
          className="sm:max-w-md"
          compact
        />
      )}
      {erreur && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        {groupes.length > 0 && (
          <button
            type="submit"
            aria-disabled={deplacer.isPending || undefined}
            className={`${bouton} bg-vert-action text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}
          >
            {deplacer.isPending ? "Déplacement…" : "Déplacer"}
          </button>
        )}
        <button type="button" onClick={onFermer} className={`${bouton} border border-encre/14 bg-white text-encre`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// « Supprimer » : la tâche part à la corbeille, après confirmation.
function SupprimerTache({ t, onFermer }: { t: TacheProjet; onFermer: () => void }) {
  const ecran = useEcran();
  const supprimer = useTrashTodo(ecran.projetId);
  return (
    <div className="basis-full pl-8">
      <ConfirmationEnLigne
        texte={`Supprimer la tâche « ${t.title} » ?`}
        libelle="Supprimer"
        nommeeParLaQuestion
        danger
        envoi={supprimer.isPending}
        onConfirmer={() => {
          if (supprimer.isPending) return;
          supprimer.mutate(
            { hubId: ecran.hubId, id: t.id },
            {
              onSuccess: () => ecran.annoncer(`« ${t.title} » est supprimée.`),
              onError: () => {
                ecran.annoncer(`« ${t.title} » n'a pas pu être supprimée.`);
                onFermer();
              },
            },
          );
        }}
        onAnnuler={onFermer}
      />
    </div>
  );
}
