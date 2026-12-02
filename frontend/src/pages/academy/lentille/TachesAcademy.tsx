import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useSearchParams } from "react-router";
import { useAjouterTacheAcademy, useTachesAcademy, type BlocTaches, type TachesAcademy as Donnees } from "../../../api/academyLentille";
import { plageCourte } from "../../../lib/dates";
import { OutilTaches } from "../../projet/Taches";
import { bouton, carte, ChromeLentille, focus, Lien, Maillon } from "./Chrome";

// Academy › Tâches, d'après l'écran v1 `/academio/tasks` : les tâches du projet
// du pôle Academy et de toutes les sessions, projet par projet. Filtres
// « Toutes / Les miennes » et une session (bouton « Filtrer », jamais au
// changement du menu). « Ajouter une tâche » demande où la poser.
// Chaque projet se rend avec l'outil Tâches du projet v2 (cocher, ajouter dans
// une liste ou en tâche libre). Renommer, glisser, « Nouvelle liste » et les
// menus ··· restent des gestes v1.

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
      rubrique={<Maillon courant>Tâches</Maillon>}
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
            className={`${bouton} bg-encre text-white`}
          >
            Ajouter une tâche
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
              <ul className="m-0 flex list-none gap-1 rounded-full bg-loam-100 p-1 text-sm font-bold">
                {([
                  [false, "Toutes"],
                  [true, "Les miennes"],
                ] as const).map(([m, libelle]) => (
                  <li key={libelle}>
                    <Link
                      to={lien(m, sessionId)}
                      aria-current={miennes === m ? "page" : undefined}
                      className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-4 no-underline ${focus} ${
                        miennes === m ? "bg-white text-loam-900 shadow-sm" : "text-loam-600 hover:text-brand-700"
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
              <h2 className="m-0 text-xl font-black text-brand-800">Aucune tâche à faire.</h2>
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
      <label htmlFor="filtre-session" className="sr-only">
        Filtrer par session
      </label>
      <select
        id="filtre-session"
        value={valeur}
        onChange={(e) => setValeur(e.target.value)}
        className={`min-h-11 w-72 max-w-full min-w-0 rounded-lg border border-loam-400 bg-white px-3 text-[15px] text-loam-900 ${focus}`}
      >
        <option value="">Toutes les sessions</option>
        {sessions.map((s) => (
          <option key={s.id} value={s.id}>
            {s.nom}
          </option>
        ))}
      </select>
      <button type="submit" className={`${bouton} border border-loam-900/20 text-loam-900`}>
        Filtrer
      </button>
    </form>
  );
}

function BlocProjet({ bloc: b }: { bloc: BlocTaches }) {
  const titre = useRef<HTMLHeadingElement>(null);
  const titreId = `academy-taches-projet-${b.id}`;
  const dates = plageCourte(b.du, b.au);
  return (
    <section aria-labelledby={titreId} id={`academio-tasks-project-${b.id}`} className="flex scroll-mt-24 flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 border-b border-loam-900/10 pb-1.5">
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 flex min-w-0 flex-wrap items-center gap-x-2 text-lg font-black text-loam-900 focus:outline-2 focus:outline-brand-600">
          <span className="min-w-0 [overflow-wrap:anywhere]">
            {b.couleur && <span aria-hidden="true" className="mr-2 inline-block size-2.5 rounded-full align-middle" style={{ background: b.couleur }} />}
            {b.nom}
          </span>
          {dates && <span className="text-xs font-bold uppercase tracking-[0.08em] text-loam-600">{dates}</span>}
        </h2>
        <div className="flex flex-wrap items-center gap-x-3">
          {b.nouvelle_liste && (
            <a href={b.nouvelle_liste} aria-label={`Nouvelle liste dans ${b.nom}`} className={`inline-flex min-h-11 items-center text-sm font-bold text-brand-700 underline ${focus}`}>
              Nouvelle liste
            </a>
          )}
          {b.ouvrir && (
            <Lien
              url={b.ouvrir.url}
              aria-label={`${b.ouvrir.libelle} ${b.nom}`}
              className={`inline-flex min-h-11 items-center text-sm font-bold text-loam-600 underline hover:text-brand-700 ${focus}`}
            >
              {b.ouvrir.libelle}
            </Lien>
          )}
        </div>
      </div>
      {b.todoset ? (
        <OutilTaches donnees={b} projetId={String(b.id)} titre={titre} niveau={3} />
      ) : (
        <p className="m-0 text-sm text-loam-600">Aucune liste pour l'instant.</p>
      )}
    </section>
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

  const controle = `min-h-11 w-full min-w-0 rounded-lg border border-loam-400 bg-white px-3 text-[15px] font-normal text-loam-900 placeholder:text-loam-500 ${focus}`;
  const etiquette = "flex min-w-0 flex-col gap-1 text-sm font-bold text-loam-700";
  return (
    <section id="nouvelle-tache-academy" aria-labelledby="titre-nouvelle-tache" className={`${carte} p-5`}>
      <h2 id="titre-nouvelle-tache" className="m-0 text-xl font-black text-brand-800">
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
        <label className={`${etiquette} sm:col-span-2`}>
          Dans
          <select value={projet} onChange={(e) => setProjet(e.target.value)} className={controle}>
            {d.destinations.map((p) => (
              <option key={p.id} value={p.id}>
                {p.nom}
              </option>
            ))}
          </select>
        </label>
        <label className={etiquette}>
          Échéance
          <input type="date" value={echeance} onChange={(e) => setEcheance(e.target.value)} className={controle} />
        </label>
        <label className={etiquette}>
          Pour
          <select value={pour} onChange={(e) => setPour(e.target.value)} className={controle}>
            <option value="">Personne</option>
            {d.personnes.map((p) => (
              <option key={p.id} value={p.id}>
                {p.nom}
              </option>
            ))}
          </select>
        </label>
        {erreur && (
          <p id="erreur-tache-academy" role="alert" className="m-0 text-sm text-danger-700 sm:col-span-2 lg:col-span-4">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap items-end gap-2 sm:col-span-2">
          <button type="submit" aria-disabled={ajouter.isPending} className={`${bouton} bg-brand-600 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            Ajouter
          </button>
          <button type="button" onClick={onAnnuler} className={`${bouton} border border-loam-900/15 bg-white text-loam-700`}>
            Annuler
          </button>
        </div>
      </form>
    </section>
  );
}
