import { useEffect, useId, useRef, useState, type FormEvent, type RefObject } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../../api/client";
import { useAjouterTacheAcademy, useNouvelleListeAcademy, useTachesAcademy, type BlocTaches, type TachesAcademy as Donnees } from "../../../api/academyLentille";
import { plageCourte } from "../../../lib/dates";
import { corpsVide } from "../../messagerie/riche";
import { type EditeurHandle } from "../../messagerie/EditeurRiche";
import { Corps } from "../../projet/ecriture";
import { OutilTaches } from "../../projet/Taches";
import { ListeCherchable } from "../../../ui/ListeCherchable";
import { bouton, carte, ChromeLentille, focus, Lien } from "./Chrome";

// Academy › Tâches, d'après l'écran v1 `/academio/tasks` : les tâches du projet
// du pôle Academy et de toutes les sessions, projet par projet. Filtres
// « Toutes / Les miennes » et une session (bouton « Filtrer », jamais au
// changement du menu). « Ajouter une tâche » demande où la poser.
// Chaque projet se rend avec l'outil Tâches du projet v2, tel que l'onglet Tâches
// d'un projet le monte : cocher, ajouter dans une liste, un groupe ou en tâche libre,
// ajouter un groupe, monter ou descendre une liste ou un groupe (à la place du glisser),
// renommer un groupe. Le titre d'une liste ouvre sa page (renommer, décrire, déplacer,
// copier, archiver, mettre à la corbeille) et une tâche la sienne (modifier, déplacer
// dans une autre liste, copier, mettre à la corbeille) : ce sont les gestes du menu
// ··· de la v1. « Nouvelle liste » d'un projet qui n'a pas encore l'outil Tâches le
// crée avec sa première liste (comme la v1).

export function TachesAcademy() {
  const [params, setParams] = useSearchParams();
  const miennes = params.get("filtre") === "miennes";
  const lu = Number(params.get("session_id"));
  const sessionId = Number.isInteger(lu) && lu > 0 ? lu : null;
  const [ouvert, setOuvert] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const [annonce, setAnnonce] = useState("");

  const lien = (m: boolean, s: number | null) => {
    const p = new URLSearchParams();
    if (s) p.set("session_id", String(s));
    if (m) p.set("filtre", "miennes");
    const q = p.toString();
    return `/academy/taches${q ? `?${q}` : ""}`;
  };

  const fermer = (rendreFocus: boolean) => {
    setOuvert(false);
    if (rendreFocus) requestAnimationFrame(() => declencheur.current?.focus());
  };

  return (
    <ChromeLentille<Donnees>
      onglet="tasks"
      fil={[{ libelle: "Tâches" }]}
      requete={(actif) => useTachesAcademy(miennes, sessionId, actif)}
      charger="Chargement des tâches…"
      echec="Impossible de charger les tâches."
      actions={(d) =>
        d.destinations.length > 0 ? (
          <button
            ref={declencheur}
            type="button"
            aria-expanded={ouvert}
            aria-controls="nouvelle-tache-academy"
            onClick={() => (ouvert ? fermer(false) : setOuvert(true))}
            className={`${bouton.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}
          >
            <span aria-hidden="true">+</span>Nouvelle tâche
          </button>
        ) : null
      }
    >
      {(d) => (
        <>
          <p role="status" className="sr-only">
            {annonce}
          </p>
          <div className="flex flex-wrap items-center gap-3">
            <nav aria-label="Quelles tâches">
              <ul className="m-0 flex list-none gap-1 rounded-full bg-tuile-lavande p-1 text-sm font-bold">
                {([
                  [false, "Toutes"],
                  [true, "Les miennes"],
                ] as const).map(([m, libelle]) => (
                  <li key={libelle}>
                    <Link
                      to={lien(m, sessionId)}
                      aria-current={miennes === m ? "page" : undefined}
                      className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-4 no-underline ${focus} ${
                        miennes === m ? "bg-white text-encre shadow-sm" : "text-texte-discret hover:text-encre"
                      }`}
                    >
                      {libelle}
                    </Link>
                  </li>
                ))}
              </ul>
            </nav>
            <FiltreSession
              sessions={d.sessions}
              choisie={d.filtre.session_id}
              onFiltrer={(s) => setParams(new URLSearchParams(lien(miennes, s).split("?")[1] ?? ""))}
            />
          </div>

          {ouvert && (
            <NouvelleTache
              donnees={d}
              parDefaut={d.filtre.session_id}
              onAnnuler={() => fermer(true)}
              onAjoutee={(titre, projet) => {
                setAnnonce(`« ${titre} » ajoutée dans ${projet}.`);
                fermer(true);
              }}
            />
          )}

          {d.projets.length === 0 ? (
            <div className={`${carte} p-6`}>
              <h2 className="m-0 text-xl font-black text-encre">Aucune tâche à faire.</h2>
            </div>
          ) : (
            <div className="flex flex-col gap-10">
              {d.projets.map((b) => (
                <BlocProjet key={b.id} bloc={b} />
              ))}
            </div>
          )}
        </>
      )}
    </ChromeLentille>
  );
}

const LIBELLES_GROUPE = { a_venir: "À venir", passees: "Passées" } as const;

function FiltreSession({ sessions, choisie, onFiltrer }: { sessions: Donnees["sessions"]; choisie: number | null; onFiltrer: (id: number | null) => void }) {
  const [valeur, setValeur] = useState(choisie ? String(choisie) : "");
  useEffect(() => setValeur(choisie ? String(choisie) : ""), [choisie]);
  return (
    <form
      className="flex min-w-0 flex-wrap items-center gap-2"
      onSubmit={(e) => {
        e.preventDefault();
        onFiltrer(valeur ? Number(valeur) : null);
      }}
    >
      <ListeCherchable
        etiquette="Filtrer par session"
        options={[
          { valeur: "", libelle: "Toutes les sessions" },
          ...sessions.map((s) => ({ valeur: String(s.id), libelle: s.nom, groupe: LIBELLES_GROUPE[s.groupe] })),
        ]}
        valeur={valeur}
        onChoisir={setValeur}
        testId="filtre-session"
        className="w-72 max-w-full"
      />
      <button type="submit" className={`${bouton} border border-encre/20 text-encre`}>
        Filtrer
      </button>
    </form>
  );
}

function BlocProjet({ bloc: b }: { bloc: BlocTaches }) {
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, setAnnonce] = useState("");
  const titreId = `academy-taches-projet-${b.id}`;
  const dates = plageCourte(b.du, b.au);
  return (
    <section aria-labelledby={titreId} id={`academio-tasks-project-${b.id}`} className="flex scroll-mt-24 flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 border-b border-encre/10 pb-1.5">
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 flex min-w-0 flex-wrap items-center gap-x-2 text-lg font-black text-encre focus:outline-2 focus:outline-prune">
          <span className="min-w-0 [overflow-wrap:anywhere]">
            {b.couleur && <span aria-hidden="true" className="mr-2 inline-block size-2.5 rounded-full align-middle" style={{ background: b.couleur }} />}
            {b.nom}
          </span>
          {dates && <span className="text-xs font-bold uppercase tracking-[0.08em] text-texte-discret">{dates}</span>}
        </h2>
        <div className="flex flex-wrap items-center gap-x-3">
          {b.ouvrir && (
            <Lien
              url={b.ouvrir.url}
              aria-label={`${b.ouvrir.libelle} ${b.nom}`}
              className={`inline-flex min-h-11 items-center text-sm font-bold text-texte-discret underline hover:text-encre ${focus}`}
            >
              {b.ouvrir.libelle}
            </Lien>
          )}
        </div>
      </div>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {b.todoset ? (
        <OutilTaches donnees={b} projetId={String(b.id)} titre={titre} niveau={3} pageTache deplacerLOutil={false} depuisAcademy />
      ) : (
        <>
          <p className="m-0 text-sm text-texte-discret">Aucune liste pour l'instant.</p>
          {!b.projet.read_only && <NouvelleListe bloc={b} titre={titre} annoncer={setAnnonce} />}
        </>
      )}
    </section>
  );
}

// « Nouvelle liste » dans un projet sans outil Tâches (v1 `academio/tasks#create_list`) :
// un nom, une description facultative, le suivi sur la colline. L'outil Tâches
// est installé avec la liste ; le focus rejoint le titre du projet, qui reste.
function NouvelleListe({ bloc, titre, annoncer }: { bloc: BlocTaches; titre: RefObject<HTMLHeadingElement | null>; annoncer: (texte: string) => void }) {
  const creer = useNouvelleListeAcademy();
  const ids = useId();
  const [ouvert, setOuvert] = useState(false);
  const [nom, setNom] = useState("");
  const [colline, setColline] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const declencheur = useRef<HTMLButtonElement>(null);
  const champ = useRef<HTMLInputElement>(null);
  const editeur = useRef<EditeurHandle>(null);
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
    setNom("");
    setColline(false);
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
    const intitule = nom.trim();
    if (!intitule) return echouer("Donne un nom à la liste.");
    setErreur(null);
    const html = editeur.current?.html() ?? "";
    creer.mutate(
      { project_id: bloc.id, title: intitule, ...(corpsVide(html) ? {} : { description: html }), ...(colline ? { track_on_hill: true } : {}) },
      {
        onSuccess: () => {
          // Le bloc se recharge avec son outil Tâches (ce formulaire disparaît) : l'annonce vit dans le bloc,
          // et le focus se pose sur le titre du projet, qui reste.
          setOuvert(false);
          setNom("");
          setColline(false);
          annoncer(`Liste « ${intitule} » créée dans ${bloc.nom}.`);
          titre.current?.focus();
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

  if (!ouvert) {
    return (
      <div>
        <button ref={declencheur} type="button" onClick={() => setOuvert(true)} className={`${bouton} bg-encre text-white`}>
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
      aria-label={`Nouvelle liste dans ${bloc.nom}`}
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
          className={`min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base font-bold text-encre sm:text-[15px] ${focus}`}
        />
        {erreur && (
          <p key={nErreur} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {erreur}
          </p>
        )}
      </div>
      <Corps ids={ids} editeur={editeur} initial="" libelle="Description (facultative)" />
      <label className="inline-flex min-h-11 items-center gap-2 text-sm font-bold text-encre">
        <input type="checkbox" checked={colline} onChange={(e) => setColline(e.target.checked)} className="size-5" />
        Suivre cette liste sur la colline
      </label>
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={creer.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {creer.isPending ? "Création…" : "Créer la liste"}
        </button>
        <button type="button" onClick={fermer} className={`${bouton} border border-encre/14 bg-white text-encre-douce`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function NouvelleTache({
  donnees: d,
  parDefaut,
  onAnnuler,
  onAjoutee,
}: {
  donnees: Donnees;
  parDefaut: number | null;
  onAnnuler: () => void;
  onAjoutee: (titre: string, projet: string) => void;
}) {
  const ajouter = useAjouterTacheAcademy();
  const premier = d.destinations.find((p) => p.id === parDefaut) ?? d.destinations[0]!;
  const [titre, setTitre] = useState("");
  const [projet, setProjet] = useState(String(premier.id));
  const [echeance, setEcheance] = useState("");
  const [pour, setPour] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const champ = useRef<HTMLInputElement>(null);

  useEffect(() => champ.current?.focus(), []);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    const texte = titre.trim();
    if (!texte) {
      setErreur("Écris ce qu'il faut faire.");
      champ.current?.focus();
      return;
    }
    setErreur(null);
    const nom = d.destinations.find((p) => String(p.id) === projet)?.nom ?? "";
    ajouter.mutate(
      { project_id: Number(projet), title: texte, ...(echeance ? { due_on: echeance } : {}), ...(pour ? { assignee_ids: [Number(pour)] } : {}) },
      {
        onSuccess: () => onAjoutee(texte, nom),
        onError: () => {
          setErreur("La tâche n'a pas pu être ajoutée. Réessaie.");
          champ.current?.focus();
        },
      },
    );
  };

  const controle = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre placeholder:text-texte-discret ${focus}`;
  const etiquette = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce";
  return (
    <section id="nouvelle-tache-academy" aria-labelledby="titre-nouvelle-tache" className={`${carte} p-5`}>
      <h2 id="titre-nouvelle-tache" className="m-0 text-xl font-black text-encre">
        Ajouter une tâche
      </h2>
      <form
        noValidate
        onSubmit={envoyer}
        onKeyDown={(e) => {
          if (e.key === "Escape") {
            e.preventDefault();
            onAnnuler();
          }
        }}
        className="mt-4 grid gap-4 sm:grid-cols-2 lg:grid-cols-4"
      >
        <label className={`${etiquette} sm:col-span-2`}>
          Tâche
          <input
            ref={champ}
            value={titre}
            onChange={(e) => setTitre(e.target.value)}
            maxLength={500}
            autoComplete="off"
            placeholder="Que faut-il faire ?"
            aria-invalid={erreur !== null}
            aria-describedby={erreur ? "erreur-tache-academy" : undefined}
            className={controle}
          />
        </label>
        <div className="sm:col-span-2">
          <ListeCherchable
            etiquette="Dans"
            etiquetteVisible={etiquette}
            options={d.destinations.map((p) => ({ valeur: String(p.id), libelle: p.nom }))}
            valeur={projet}
            onChoisir={setProjet}
            testId="nouvelle-tache-projet"
          />
        </div>
        <label className={etiquette}>
          Échéance
          <input type="date" value={echeance} onChange={(e) => setEcheance(e.target.value)} className={controle} />
        </label>
        <ListeCherchable
          etiquette="Pour"
          etiquetteVisible={etiquette}
          options={[{ valeur: "", libelle: "Personne" }, ...d.personnes.map((p) => ({ valeur: String(p.id), libelle: p.nom }))]}
          valeur={pour}
          onChoisir={setPour}
          testId="nouvelle-tache-pour"
        />
        {erreur && (
          <p id="erreur-tache-academy" role="alert" className="m-0 text-sm text-alerte sm:col-span-2 lg:col-span-4">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap items-end gap-2 sm:col-span-2">
          <button type="submit" aria-disabled={ajouter.isPending} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            Ajouter
          </button>
          <button type="button" onClick={onAnnuler} className={`${bouton} border border-encre/14 bg-white text-encre-douce`}>
            Annuler
          </button>
        </div>
      </form>
    </section>
  );
}
