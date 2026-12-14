import { useEffect, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useActiverTaches, useAjouterTacheSession, useTachesSession, type TachesSession } from "../../api/academySessionTaches";
import { OutilTaches } from "../projet/Taches";
import { bouton, carte, focus } from "./CadreAcademy";
import { EnteteSession, Lien } from "./EnteteSession";
import { FilSession } from "./Presences";

// L'onglet « Tâches » d'une session, d'après l'écran v1 `participant_lists/tasks` :
// les vraies to-dos de l'outil Tâches de la session, qu'on coche ici et qui
// apparaissent aussi dans « Mes tâches » de qui les porte. Les listes se lisent
// comme l'onglet Tâches d'un projet (même composant, mêmes gestes). Propres à
// l'onglet : « Ajouter une tâche » (titre, échéance, pour qui) et, sur une
// session sans outil, « Activer les tâches ».

const titreClasse = "m-0 text-2xl font-extrabold text-encre outline-none";
const secondaire = `${bouton} border border-encre/20 bg-white text-encre`;

export function SessionTaches() {
  const { id } = useParams();
  const page = useTachesSession(id);
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-[1280px] flex-col gap-6">
      <FilSession id={id} nom={page.data?.entete.session.nom} page="Tâches" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des tâches…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les tâches.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <EnteteSession entete={page.data.entete} actif="tasks" />
          <Onglet d={page.data} sessionId={Number(id)} />
        </>
      )}
    </div>
  );
}

function Onglet({ d, sessionId }: { d: TachesSession; sessionId: number }) {
  const titre = useRef<HTMLHeadingElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const [ouvert, setOuvert] = useState(false);
  const [annonce, setAnnonce] = useState("");
  // Une annonce identique à la précédente se tairait : on vide la région, puis
  // on la remplit au tour suivant pour qu'elle soit relue.
  const minuterie = useRef<number | undefined>(undefined);
  useEffect(() => () => window.clearTimeout(minuterie.current), []);
  const annoncer = (texte: string) => {
    window.clearTimeout(minuterie.current);
    setAnnonce("");
    minuterie.current = window.setTimeout(() => setAnnonce(texte), 50);
  };
  const [erreur, setErreur] = useState<{ texte: string; n: number } | null>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const activer = useActiverTaches(sessionId, d.projet.id);
  // Après l'activation, le bouton disparaît : le focus va au titre une fois l'outil relu.
  const [viserTitre, setViserTitre] = useState(0);
  useEffect(() => {
    if (viserTitre) titre.current?.focus();
  }, [viserTitre]);
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);

  const fermer = (rendreFocus: boolean) => {
    setOuvert(false);
    if (rendreFocus) requestAnimationFrame(() => declencheur.current?.focus());
  };

  const peutAjouter = d.can_write && d.todoset !== null;

  return (
    <section aria-labelledby="session-taches-titre" className="flex flex-col gap-5">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div className="min-w-0">
          <h2 id="session-taches-titre" ref={titre} tabIndex={-1} className={titreClasse}>
            Tâches
          </h2>
          <p className="m-0 mt-1 max-w-2xl text-texte-discret">
            Les tâches de la session : on les coche ici, elles apparaissent aussi dans « Mes tâches » de la personne qui les porte.
          </p>
        </div>
        {peutAjouter && (
          <button
            ref={declencheur}
            type="button"
            aria-expanded={ouvert}
            aria-controls={ouvert ? "session-nouvelle-tache" : undefined}
            onClick={() => (ouvert ? fermer(false) : setOuvert(true))}
            className={`${bouton} bg-encre text-white`}
            data-testid="add-session-task"
          >
            Ajouter une tâche
          </button>
        )}
      </div>
      <p role="status" className="sr-only" data-testid="taches-annonce">
        {annonce}
      </p>
      {erreur && (
        <p key={erreur.n} ref={alerte} role="alert" tabIndex={-1} className="m-0 font-bold text-ton-erreur focus:outline-none">
          {erreur.texte}
        </p>
      )}

      {ouvert && peutAjouter && (
        <NouvelleTache
          d={d}
          sessionId={sessionId}
          onAnnuler={() => fermer(true)}
          onAjoutee={(t, avertissement) => {
            // L'absence de la personne choisie informe sans interdire (#823), comme en v1.
            annoncer(`Tâche ajoutée : ${t}.${avertissement ? ` ${avertissement}` : ""}`);
            fermer(true);
          }}
        />
      )}

      {d.todoset ? (
        <OutilTaches donnees={d} projetId={String(d.projet.id)} titre={titre} niveau={3} />
      ) : (
        <div className="flex flex-col items-start gap-3" data-testid="session-tasks-no-tool">
          <p className="m-0 w-full rounded-xl border border-dashed border-encre/20 px-4 py-6 text-center text-texte-discret">La session n'a pas encore de liste de tâches.</p>
          {d.can_enable && (
            <button
              type="button"
              aria-disabled={activer.isPending || undefined}
              onClick={() => {
                if (activer.isPending) return;
                window.clearTimeout(minuterie.current);
                setAnnonce("");
                activer.mutate(undefined, {
                  onSuccess: () => {
                    setErreur(null);
                    annoncer("Les tâches sont activées pour cette session.");
                    setViserTitre((n) => n + 1);
                  },
                  onError: (e) =>
                    setErreur((x) => ({
                      texte:
                        e instanceof ApiError && e.code === "read_only_project"
                          ? "Tu ne fais que lire cette session : les tâches ne s'activent pas d'ici."
                          : "Les tâches n'ont pas pu être activées. Réessaie dans un instant.",
                      n: (x?.n ?? 0) + 1,
                    })),
                });
              }}
              className={secondaire}
              data-testid="enable-session-tasks"
            >
              {activer.isPending ? "Activation…" : "Activer les tâches"}
            </button>
          )}
        </div>
      )}

      {d.outil_url && (
        <p className="m-0 text-sm">
          <Lien url={d.outil_url} className={`inline-flex min-h-11 items-center font-bold text-texte-discret underline hover:text-encre ${focus}`}>
            Ouvrir l'outil Tâches
          </Lien>
        </p>
      )}
    </section>
  );
}

function NouvelleTache({ d, sessionId, onAnnuler, onAjoutee }: { d: TachesSession; sessionId: number; onAnnuler: () => void; onAjoutee: (titre: string, avertissement?: string) => void }) {
  const ajouter = useAjouterTacheSession(sessionId, d.projet.id);
  const [titre, setTitre] = useState("");
  const [echeance, setEcheance] = useState("");
  const [pour, setPour] = useState("");
  const [erreur, setErreur] = useState<{ texte: string; n: number } | null>(null);
  const signaler = (texte: string) => setErreur((x) => ({ texte, n: (x?.n ?? 0) + 1 }));
  const champ = useRef<HTMLInputElement>(null);

  useEffect(() => champ.current?.focus(), []);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    const texte = titre.trim();
    if (!texte) {
      signaler("Écris ce qu'il faut faire.");
      champ.current?.focus();
      return;
    }
    setErreur(null);
    ajouter.mutate(
      { title: texte, ...(echeance ? { due_on: echeance } : {}), ...(pour ? { assignee_ids: [Number(pour)] } : {}) },
      {
        onSuccess: (r) => onAjoutee(texte, r.avertissement),
        onError: (x) => {
          signaler(
            x instanceof ApiError && x.code === "read_only_project"
              ? "Tu ne fais que lire cette session : la tâche ne s'ajoute pas d'ici."
              : x instanceof ApiError && x.code === "invalid_due_on"
                ? "Cette échéance n'est pas une date lisible."
                : "La tâche n'a pas pu être ajoutée. Réessaie.",
          );
          champ.current?.focus();
        },
      },
    );
  };

  const controle = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre placeholder:text-texte-discret ${focus}`;
  const etiquette = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce";
  return (
    <section id="session-nouvelle-tache" aria-labelledby="session-nouvelle-tache-titre" className={`${carte} p-5`}>
      <h3 id="session-nouvelle-tache-titre" className="m-0 text-lg font-black text-encre">
        Ajouter une tâche
      </h3>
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
        data-testid="session-task-form"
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
            aria-invalid={erreur !== null || undefined}
            aria-describedby={erreur ? "session-erreur-tache" : undefined}
            className={controle}
          />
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
          <p key={erreur.n} id="session-erreur-tache" role="alert" className="m-0 text-sm text-ton-erreur sm:col-span-2 lg:col-span-4">
            {erreur.texte}
          </p>
        )}
        <div className="flex flex-wrap items-end gap-2 sm:col-span-2 lg:col-span-4">
          <button type="submit" aria-disabled={ajouter.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            {ajouter.isPending ? "Ajout…" : "Ajouter"}
          </button>
          <button type="button" onClick={onAnnuler} className={`${bouton} border border-encre/14 bg-white text-encre-douce`}>
            Annuler
          </button>
        </div>
      </form>
    </section>
  );
}
