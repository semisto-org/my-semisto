import { createContext, useContext, useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useAjouterTache,
  useCocherTache,
  useTachesDuProjet,
  type Conteneur,
  type ListeTaches,
  type TacheProjet,
  type TachesDuProjet,
} from "../../api/projectTodoset";
import { ecartEnJours, echeance } from "../../lib/dates";
import { ouvrirProjet, ouvrirRecording } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";

// L'onglet « Tâches » d'un projet v2 : son todoset, comme l'écran v1
// (todosets/show) : les tâches libres en tête, puis les listes dans l'ordre v1,
// leurs groupes, les accomplies repliées au pied de chaque liste, les listes
// entièrement terminées repliées sous les autres.
// Gestes portés : cocher, décocher, ajouter une tâche (titre seul) en fin de
// liste, de groupe ou en tâche libre. Le reste s'ouvre dans la v1.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-3 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const focusable = "focus-visible:outline-2 focus-visible:outline-brand-600";

// Ce qui touche à l'écran entier, partagé par les lignes et les champs d'ajout.
type Ecran = {
  date: string;
  hubId: number;
  lectureSeule: boolean;
  todosetId: number;
  annoncer: (message: string) => void;
  occupe: boolean;
  enCours: { id: number; fait: boolean } | null;
  echec: number | null;
  basculer: (t: TacheProjet, voisines: TacheProjet[], repli: string) => void;
};
const EcranCtx = createContext<Ecran | null>(null);
const useEcran = () => useContext(EcranCtx)!;

// Une cible de focus doit être visible : pas dans un repli fermé (sauf son résumé).
function atteignable(el: HTMLElement | null): el is HTMLElement {
  if (!el) return false;
  const repli = el.closest("details");
  return !repli || repli.open || el.tagName === "SUMMARY";
}

export function Taches() {
  const { id = "" } = useParams();
  const requete = useTachesDuProjet(id);
  const cocher = useCocherTache(id);
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, setAnnonce] = useState("");
  const [echec, setEchec] = useState<number | null>(null);
  // Où rendre le focus une fois l'onglet rechargé : la première cible présente.
  const [cibles, setCibles] = useState<string[] | null>(null);

  const donnees = requete.data;

  useEffect(() => {
    if (cibles === null || cocher.isPending) return;
    // L'appel a échoué : la ligne reste là, le focus aussi.
    if (!cocher.isError) {
      const el = [...cibles, "listes-terminees"].map((c) => document.getElementById(c)).find(atteignable);
      (el ?? titre.current)?.focus();
    }
    setCibles(null);
  }, [cibles, cocher.isPending, cocher.isError, donnees]);

  const basculer = (t: TacheProjet, voisines: TacheProjet[], repli: string) => {
    if (cocher.isPending || !donnees) return;
    const fait = !t.completed;
    // Cochée, la tâche rejoint les accomplies repliées : le focus passe à la
    // case suivante du même bloc, sinon à la précédente, sinon au titre du bloc.
    // Décochée, elle revient parmi les tâches à faire : le focus la suit.
    if (fait) {
      const i = voisines.findIndex((v) => v.id === t.id);
      const autour = [voisines[i + 1], voisines[i - 1]].filter((v): v is TacheProjet => !!v && v.completable);
      setCibles([...autour.map((v) => `case-${v.id}`), repli]);
    } else {
      setCibles([`case-${t.id}`, repli]);
    }
    setEchec(null);
    cocher.mutate(
      { id: t.id, hubId: donnees.projet.hub_id, fait },
      {
        onSuccess: () => setAnnonce(fait ? `« ${t.title} » est accomplie.` : `« ${t.title} » est de nouveau à faire.`),
        onError: () => {
          setEchec(t.id);
          setAnnonce(`Impossible de modifier « ${t.title} ». Réessaie.`);
        },
      },
    );
  };

  const introuvable = requete.error instanceof ApiError && requete.error.status === 404;

  return (
    <div className="flex max-w-[960px] flex-col gap-5 pb-10">
      <p role="status" className="sr-only">
        {annonce}
      </p>

      <EnTete donnees={donnees} titre={titre} />

      {requete.isPending ? (
        <p role="status" className="m-0 text-loam-500">
          Chargement des tâches…
        </p>
      ) : introuvable ? (
        <p className="m-0 text-loam-700">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projets" className={`font-bold text-brand-700 underline ${focusable}`}>
            Voir mes projets
          </Link>
        </p>
      ) : requete.isError || !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les tâches.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 px-4 text-white`}>
            Réessayer
          </button>
        </div>
      ) : donnees.todoset === null ? (
        <p className="m-0 text-loam-700">Ce projet n'a pas d'outil Tâches.</p>
      ) : (
        <EcranCtx.Provider
          value={{
            date: donnees.date,
            hubId: donnees.projet.hub_id,
            lectureSeule: donnees.projet.read_only,
            todosetId: donnees.todoset.id,
            annoncer: setAnnonce,
            occupe: cocher.isPending,
            enCours: cocher.isPending && cocher.variables ? { id: cocher.variables.id, fait: cocher.variables.fait } : null,
            echec,
            basculer,
          }}
        >
          <Tableau donnees={donnees} />
        </EcranCtx.Provider>
      )}
    </div>
  );
}

function EnTete({ donnees, titre }: { donnees: TachesDuProjet | undefined; titre: RefObject<HTMLHeadingElement | null> }) {
  const p = donnees?.projet;
  const onglet = `${bouton} min-h-11 rounded-none border-b-2 px-3 no-underline`;
  return (
    <header className="flex flex-col gap-3">
      <Link to="/projets" className={`inline-flex min-h-11 items-center gap-1 self-start text-sm font-bold text-brand-700 no-underline hover:underline ${focusable}`}>
        <span aria-hidden="true">‹</span> Projets
      </Link>
      <div className="flex flex-wrap items-center gap-3">
        <h1 id="titre-projet" ref={titre} tabIndex={-1} className="m-0 min-w-0 text-[clamp(1.75rem,5vw,2.5rem)] font-black leading-tight text-brand-600 [overflow-wrap:anywhere] focus:outline-none">
          {p?.name ?? "Tâches"}
        </h1>
        {p?.read_only && <span className="rounded-full bg-humus-100 px-2 py-0.5 text-xs font-bold text-humus-700">Lecture seule</span>}
        {p?.archived && <span className="rounded-full bg-loam-100 px-2 py-0.5 text-xs font-bold text-loam-700">Archivé</span>}
      </div>
      {p && (
        <nav aria-label="Onglets du projet" className="flex flex-wrap items-end gap-1 border-b border-loam-900/10">
          {p.outils.messages && (
            <a href={ouvrirRecording(p.outils.messages)} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
              Messages
            </a>
          )}
          <Link to={`/projets/${p.id}/taches`} aria-current="page" className={`${onglet} border-brand-600 text-brand-800`}>
            Tâches
          </Link>
          {p.outils.documents && (
            <a href={ouvrirRecording(p.outils.documents)} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
              Documents
            </a>
          )}
          <a href={ouvrirProjet(p.id)} className={`${onglet} ml-auto border-transparent text-sm font-normal text-loam-600 underline`}>
            Page du projet
          </a>
        </nav>
      )}
    </header>
  );
}

function Tableau({ donnees }: { donnees: TachesDuProjet }) {
  const ecran = useEcran();
  const todoset = donnees.todoset!;
  const actives = todoset.listes.filter((l) => !l.terminee);
  const terminees = todoset.listes.filter((l) => l.terminee);
  const libres = todoset.libres;
  const rien = todoset.listes.length === 0 && libres.taches.length === 0 && libres.terminees.length === 0;

  return (
    <>
      <p className="m-0 text-sm text-loam-600">
        Renommer, déplacer, créer une liste ou gérer les sous-tâches :{" "}
        <a href={ouvrirRecording(todoset.id)} className={`font-bold text-brand-700 underline ${focusable}`}>
          ouvrir dans l'ancienne version
        </a>
        .
      </p>

      {rien && ecran.lectureSeule ? (
        <p className="m-0 text-loam-700">Aucune tâche dans ce projet.</p>
      ) : (
        <section aria-label="Tâches libres" className="flex flex-col">
          <Lignes taches={libres.taches} repli="titre-projet" />
          <Accomplies taches={libres.terminees} />
          {!ecran.lectureSeule && <Ajout conteneur={{ kind: "libre", todosetId: todoset.id }} nom="les tâches libres" />}
        </section>
      )}

      {rien && !ecran.lectureSeule && <p className="m-0 text-loam-700">Aucune liste pour l'instant. Tu peux jeter une tâche ci-dessus, ou créer une liste dans l'ancienne version.</p>}

      {actives.map((l) => (
        <Liste key={l.id} liste={l} />
      ))}

      {terminees.length > 0 && (
        <details className="group">
          <summary id="listes-terminees" className={`inline-flex min-h-11 cursor-pointer items-center gap-2 font-bold text-brand-700 ${focusable}`}>
            <span aria-hidden="true" className="transition-transform group-open:rotate-90">
              ›
            </span>
            {terminees.length > 1 ? `Afficher les ${terminees.length} listes terminées` : "Afficher la liste terminée"}
          </summary>
          <div className="mt-4 flex flex-col gap-5">
            {terminees.map((l) => (
              <Liste key={l.id} liste={l} />
            ))}
          </div>
        </details>
      )}
    </>
  );
}

function Liste({ liste }: { liste: ListeTaches }) {
  const ecran = useEcran();
  const titreId = `liste-${liste.id}`;
  const avecGroupes = liste.groupes.length > 0;
  const ajout = !ecran.lectureSeule && <Ajout conteneur={{ kind: "liste", id: liste.id }} nom={`la liste « ${liste.title} »`} />;
  return (
    <section aria-labelledby={titreId} className="flex flex-col rounded-2xl border border-loam-900/10 bg-white px-4 py-3 shadow-sm sm:px-6">
      <h2 id={titreId} tabIndex={-1} className="m-0 text-xl font-black text-brand-800 [overflow-wrap:anywhere] focus:outline-none">
        {liste.title}
      </h2>
      {liste.description && <p className="m-0 mt-1 text-sm text-loam-600 [overflow-wrap:anywhere]">{liste.description}</p>}
      <Lignes taches={liste.taches} repli={titreId} />
      {/* Comme la v1 : avec des groupes, l'ajout de la liste remonte sous ses tâches non groupées. */}
      {avecGroupes && ajout}
      {liste.groupes.map((g) => (
        <div key={g.id} className="mt-3 flex flex-col">
          <h3 id={`groupe-${g.id}`} tabIndex={-1} className="m-0 text-base font-bold text-loam-800 [overflow-wrap:anywhere] focus:outline-none">
            {g.title}
          </h3>
          <Lignes taches={g.taches} repli={`groupe-${g.id}`} />
          {!ecran.lectureSeule && <Ajout conteneur={{ kind: "liste", id: g.id }} nom={`le groupe « ${g.title} »`} />}
        </div>
      ))}
      <Accomplies taches={liste.terminees} />
      {!avecGroupes && ajout}
    </section>
  );
}

function Lignes({ taches, repli }: { taches: TacheProjet[]; repli: string }) {
  if (taches.length === 0) return null;
  return (
    <ul className="m-0 list-none p-0">
      {taches.map((t) => (
        <Ligne key={t.id} t={t} voisines={taches} repli={repli} />
      ))}
    </ul>
  );
}

// Les accomplies d'un bloc, repliées par défaut (v1 : « N accomplies »).
function Accomplies({ taches }: { taches: TacheProjet[] }) {
  if (taches.length === 0) return null;
  return (
    <details className="group mt-1">
      <summary className={`inline-flex min-h-11 cursor-pointer items-center gap-2 text-loam-600 hover:text-loam-800 ${focusable}`}>
        <span aria-hidden="true" className="inline-flex w-11 justify-center text-feuille-600 transition-transform group-open:rotate-90">
          ›
        </span>
        {taches.length > 1 ? `${taches.length} accomplies` : "1 accomplie"}
      </summary>
      <Lignes taches={taches} repli="titre-projet" />
    </details>
  );
}

function Ligne({ t, voisines, repli }: { t: TacheProjet; voisines: TacheProjet[]; repli: string }) {
  const ecran = useEcran();
  const enCours = ecran.enCours?.id === t.id;
  const cochee = enCours ? ecran.enCours!.fait : t.completed;
  const enRetard = !t.completed && !!t.due_on && ecartEnJours(t.due_on, ecran.date) < 0;
  const boite = (
    <span
      aria-hidden="true"
      className={`flex h-5 w-5 items-center justify-center rounded-md border-2 text-xs font-black ${cochee ? "border-feuille-500 bg-feuille-500 text-white" : "border-loam-400"}`}
    >
      {cochee ? "✓" : ""}
    </span>
  );

  return (
    <li className="flex items-start gap-2 py-0.5">
      {t.completable && !ecran.lectureSeule ? (
        <button
          id={`case-${t.id}`}
          type="button"
          role="checkbox"
          aria-checked={cochee}
          aria-label={t.title}
          aria-disabled={ecran.occupe}
          onClick={() => ecran.basculer(t, voisines, repli)}
          className={`-ml-3 flex h-11 w-11 flex-none items-center justify-center rounded-lg aria-disabled:cursor-wait ${focusable}`}
        >
          {boite}
        </button>
      ) : t.completable ? (
        <span role="img" aria-label={t.completed ? "Tâche accomplie" : "Tâche à faire"} className="-ml-3 flex h-11 w-11 flex-none items-center justify-center">
          {boite}
        </span>
      ) : (
        <span role="img" aria-label="Tâche récurrente" title="Tâche récurrente" className="-ml-3 flex h-11 w-11 flex-none items-center justify-center text-lg text-brand-600">
          ↻
        </span>
      )}
      <div className="flex min-w-0 flex-1 flex-col gap-1 py-2.5 sm:flex-row sm:flex-wrap sm:items-center sm:gap-x-2">
        <a
          href={ouvrirRecording(t.id)}
          className={`min-w-0 leading-snug [overflow-wrap:anywhere] hover:underline ${t.completed ? "text-loam-500" : "text-loam-900"} no-underline ${focusable}`}
        >
          {t.title}
        </a>
        <Badges t={t} enRetard={enRetard} />
        {ecran.echec === t.id && (
          <p role="alert" className="m-0 basis-full text-sm text-danger-700">
            Ça n'a pas marché. Réessaie.
          </p>
        )}
      </div>
    </li>
  );
}

function Badges({ t, enRetard }: { t: TacheProjet; enRetard: boolean }) {
  const ecran = useEcran();
  const visibles = t.assignees.slice(0, 2);
  const reste = t.assignees.length - visibles.length;
  if (!t.due_on && t.assignees.length === 0 && !t.sous_taches && !(t.recurrente && t.completable)) return null;
  return (
    <span className="flex flex-wrap items-center gap-1.5 text-xs">
      {t.recurrente && t.completable && <span className="rounded-full bg-brand-100 px-2 py-0.5 font-bold text-brand-700">Récurrente</span>}
      {t.assignees.length > 0 && (
        <span role="img" aria-label={`Assignée à ${t.assignees.map((a) => a.name).join(", ")}`} className="inline-flex items-center gap-1">
          <span className="flex -space-x-1">
            {visibles.map((a) => (
              <Avatar key={a.id} name={a.name} size={22} />
            ))}
          </span>
          {reste > 0 && <span className="font-bold text-loam-600">+{reste}</span>}
        </span>
      )}
      {t.due_on && (
        <span className={`rounded px-1.5 py-0.5 font-bold ${enRetard ? "bg-danger-100 text-danger-700" : "bg-humus-100 text-humus-700"}`}>
          <span className="sr-only">{enRetard ? "En retard, échéance : " : "Échéance : "}</span>
          {echeance(t.due_on, ecran.date)}
        </span>
      )}
      {t.sous_taches && (
        <span className="rounded-full bg-loam-100 px-2 py-0.5 tabular-nums text-loam-700">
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
// rafale ; Échap ou « Annuler » le referme et rend le focus au déclencheur.
function Ajout({ conteneur, nom }: { conteneur: Conteneur; nom: string }) {
  const { id = "" } = useParams();
  const ecran = useEcran();
  const ajouter = useAjouterTache(id);
  const [ouvert, setOuvert] = useState(false);
  const [titre, setTitre] = useState("");
  const [erreur, setErreur] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const champ = useRef<HTMLInputElement>(null);
  const refermer = useRef(false);

  useEffect(() => {
    if (ouvert) champ.current?.focus();
    else if (refermer.current) {
      refermer.current = false;
      declencheur.current?.focus();
    }
  }, [ouvert]);

  const fermer = () => {
    refermer.current = true;
    setOuvert(false);
    setTitre("");
    setErreur(false);
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    const texte = titre.trim();
    if (ajouter.isPending || !texte) return;
    setErreur(false);
    ajouter.mutate(
      { conteneur, title: texte, hubId: ecran.hubId },
      {
        onSuccess: () => {
          setTitre("");
          ecran.annoncer(`« ${texte} » ajoutée.`);
        },
        onError: () => {
          setErreur(true);
          ecran.annoncer(`Impossible d'ajouter « ${texte} ». Réessaie.`);
        },
      },
    );
  };

  if (!ouvert) {
    return (
      <div>
        <button
          ref={declencheur}
          type="button"
          onClick={() => setOuvert(true)}
          aria-label={`Ajouter une tâche dans ${nom}`}
          className={`-ml-3 inline-flex min-h-11 items-center gap-2 rounded-lg pr-3 text-[15px] text-brand-700 underline ${focusable}`}
        >
          <span aria-hidden="true" className="flex h-11 w-11 items-center justify-center">
            <span className="h-5 w-5 rounded-md border-2 border-dashed border-loam-300" />
          </span>
          Ajouter une tâche
        </button>
      </div>
    );
  }

  return (
    <form onSubmit={envoyer} className="flex flex-col gap-2 py-1">
      <div className="flex flex-wrap items-center gap-2">
        <label className="min-w-0 flex-1 basis-56">
          <span className="sr-only">Titre de la nouvelle tâche dans {nom}</span>
          <input
            ref={champ}
            type="text"
            value={titre}
            autoComplete="off"
            maxLength={500}
            placeholder="Une tâche à ne pas oublier…"
            onChange={(e) => setTitre(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Escape") {
                e.preventDefault();
                fermer();
              }
            }}
            className={`min-h-11 w-full rounded-lg border border-loam-900/15 bg-white px-3 text-[15px] text-loam-900 placeholder:text-loam-500 ${focusable}`}
          />
        </label>
        <button type="submit" aria-disabled={ajouter.isPending} className={`${bouton} bg-brand-600 px-4 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          Ajouter
        </button>
        <button type="button" onClick={fermer} className={`${bouton} border border-loam-900/15 bg-white text-loam-700`}>
          Annuler
        </button>
      </div>
      {erreur && (
        <p role="alert" className="m-0 text-sm text-danger-700">
          La tâche n'a pas pu être ajoutée. Réessaie.
        </p>
      )}
    </form>
  );
}

