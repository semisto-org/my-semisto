import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useNoterSeance, useRetoursSession, type RetourSeance, type RetoursSession } from "../../api/academySessionRetours";
import { bouton, carte, focus } from "./CadreAcademy";
import { EnteteSession } from "./EnteteSession";
import { FilSession } from "./Presences";

// La sous-page « Retours de séance » d'une session, d'après l'écran v1
// `participant_lists/session_feedbacks` : « Noter une séance » (séance, note,
// recommandation, commentaire), puis les retours groupés par séance datée.

const MAX = 5;

export function SessionRetours() {
  const { id } = useParams();
  const page = useRetoursSession(id);
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-[1280px] flex-col gap-6">
      <FilSession id={id} nom={page.data?.entete.session.nom} page="Retours" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des retours…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les retours.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <EnteteSession entete={page.data.entete} actif="feedbacks" />
          <Retours d={page.data} />
        </>
      )}
    </div>
  );
}

function Retours({ d }: { d: RetoursSession }) {
  const [annonce, setAnnonce] = useState("");
  // Une annonce identique à la précédente se tairait : on vide, puis on remplit au tour suivant.
  const minuterie = useRef<number | undefined>(undefined);
  useEffect(() => () => window.clearTimeout(minuterie.current), []);
  const annoncer = (texte: string) => {
    window.clearTimeout(minuterie.current);
    setAnnonce("");
    minuterie.current = window.setTimeout(() => setAnnonce(texte), 50);
  };

  return (
    <section aria-labelledby="session-retours-titre" className="flex flex-col gap-6">
      <div className="min-w-0">
        <h2 id="session-retours-titre" className="m-0 text-2xl font-extrabold text-encre">
          Retours de séance
        </h2>
        <p className="m-0 mt-1 max-w-2xl text-texte-discret">Ce qu'on retient de chaque séance : la note, le commentaire, la recommandation.</p>
      </div>
      <p role="status" className="sr-only" data-testid="retours-annonce">
        {annonce}
      </p>

      {d.seances.length === 0 ? (
        <p className="m-0 rounded-xl border border-dashed border-encre/20 px-4 py-6 text-center text-texte-discret" data-testid="feedbacks-empty">
          Planifie au moins une séance pour recueillir des retours.
        </p>
      ) : (
        <>
          {d.can_write && <Noter d={d} onNote={(seance) => annoncer(`Retour enregistré pour ${seance}.`)} />}
          <div className="flex flex-col gap-7">
            {d.seances.map((s) => (
              <section key={s.id} aria-labelledby={`seance-retours-${s.id}`} data-testid="feedback-session-group">
                <div className="flex flex-wrap items-baseline justify-between gap-2">
                  <h3 id={`seance-retours-${s.id}`} className="m-0 break-words text-lg font-extrabold text-encre">
                    {s.label}
                  </h3>
                  <span className="text-sm text-texte-discret">{s.count_label}</span>
                </div>
                {s.retours.length > 0 ? (
                  <ul className="m-0 mt-3 flex list-none flex-col gap-3 p-0">
                    {s.retours.map((r) => (
                      <Retour key={r.id} r={r} />
                    ))}
                  </ul>
                ) : (
                  <p className="m-0 mt-2 text-sm text-texte-discret">Pas encore de retour pour cette séance.</p>
                )}
              </section>
            ))}
          </div>
        </>
      )}
    </section>
  );
}

function Retour({ r }: { r: RetourSeance }) {
  return (
    <li className={`${carte} p-4`} data-testid="feedback-row">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <span role="img" aria-label={`Note : ${r.rating_label}`} className="text-lg leading-none text-ton-attention">
          {"★".repeat(r.rating)}
          <span className="text-texte-discret">{"★".repeat(Math.max(0, MAX - r.rating))}</span>
        </span>
        {r.recommend_label && (
          <span className={`shrink-0 rounded-full px-2 py-0.5 text-xs font-bold ${r.recommend ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}>
            {r.recommend_label}
          </span>
        )}
      </div>
      {r.comment && <p className="m-0 mt-2 whitespace-pre-line break-words text-encre">{r.comment}</p>}
      <p className="m-0 mt-2 text-xs text-texte-discret">{r.date_label}</p>
    </li>
  );
}

type Champ = "seance" | "rating" | null;

function Noter({ d, onNote }: { d: RetoursSession; onNote: (seance: string) => void }) {
  const noter = useNoterSeance(d.id);
  const ids = useId();
  const [seance, setSeance] = useState(String(d.seances[0]?.id ?? ""));
  const [note, setNote] = useState("");
  const [recommande, setRecommande] = useState(false);
  const [commentaire, setCommentaire] = useState("");
  const [erreur, setErreur] = useState<{ texte: string; champ: Champ; n: number } | null>(null);
  const champSeance = useRef<HTMLSelectElement>(null);
  const champNote = useRef<HTMLSelectElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);

  // La séance choisie a disparu (relue entre-temps) : on revient à la première.
  useEffect(() => {
    if (!d.seances.some((s) => String(s.id) === seance)) setSeance(String(d.seances[0]?.id ?? ""));
  }, [d.seances, seance]);

  // Le focus suit l'erreur après le rendu : sur le champ fautif, sinon sur l'alerte.
  useEffect(() => {
    if (!erreur) return;
    if (erreur.champ === "rating") champNote.current?.focus();
    else if (erreur.champ === "seance") champSeance.current?.focus();
    else alerte.current?.focus();
  }, [erreur]);

  const signaler = (texte: string, champ: Champ) => setErreur((x) => ({ texte, champ, n: (x?.n ?? 0) + 1 }));
  const idErreur = `${ids}-erreur`;
  const fautif = (c: Champ) => (erreur && erreur.champ === c ? { "aria-invalid": true as const, "aria-describedby": idErreur } : {});

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (noter.isPending) return;
    if (!note) {
      signaler("Choisis une note de 1 à 5.", "rating");
      return;
    }
    const libelle = d.seances.find((s) => String(s.id) === seance)?.label ?? "la séance";
    setErreur(null);
    noter.mutate(
      { seance_id: Number(seance), rating: Number(note), comment: commentaire.trim(), would_recommend: recommande ? true : null },
      {
        onSuccess: () => {
          setNote("");
          setRecommande(false);
          setCommentaire("");
          onNote(libelle);
        },
        onError: (x) => {
          if (x instanceof ApiError && x.code === "invalid") signaler("Choisis une note de 1 à 5.", "rating");
          else if (x instanceof ApiError && x.status === 404) signaler("Cette séance n'existe plus. Choisis-en une autre.", "seance");
          else if (x instanceof ApiError && x.code === "read_only_project") signaler("Tu ne fais que lire cette session : le retour ne s'enregistre pas d'ici.", null);
          else signaler("Le retour n'a pas pu être enregistré. Réessaie.", null);
        },
      },
    );
  };

  const controle = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre placeholder:text-texte-discret ${focus}`;
  const etiquette = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce";
  return (
    <section aria-labelledby={`${ids}-titre`} className={`${carte} p-5`} data-testid="feedback-form">
      <h3 id={`${ids}-titre`} className="m-0 text-lg font-black text-encre">
        Noter une séance
      </h3>
      <form noValidate onSubmit={envoyer} className="mt-4 grid gap-4 md:grid-cols-4 md:items-end">
        <label className={`${etiquette} md:col-span-2`}>
          Séance
          <select ref={champSeance} value={seance} onChange={(e) => setSeance(e.target.value)} className={controle} {...fautif("seance")}>
            {d.seances.map((s) => (
              <option key={s.id} value={s.id}>
                {s.label}
              </option>
            ))}
          </select>
        </label>
        <label className={etiquette}>
          Note
          <select ref={champNote} value={note} onChange={(e) => setNote(e.target.value)} className={controle} {...fautif("rating")}>
            <option value="">Choisir</option>
            {d.notes.map((n) => (
              <option key={n.value} value={n.value}>
                {n.label}
              </option>
            ))}
          </select>
        </label>
        <label className="flex min-h-11 items-center gap-2 text-[15px] text-encre">
          <input type="checkbox" checked={recommande} onChange={(e) => setRecommande(e.target.checked)} className={`h-5 w-5 flex-none accent-prune ${focus}`} />
          Recommanderait la formation
        </label>
        <label className={`${etiquette} md:col-span-4`}>
          Commentaire
          <textarea
            value={commentaire}
            onChange={(e) => setCommentaire(e.target.value)}
            rows={2}
            placeholder="Ce qu'on retient de la séance…"
            className={`${controle} py-2`}
          />
        </label>
        {erreur && (
          <p key={erreur.n} ref={alerte} id={idErreur} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte outline-none md:col-span-4">
            {erreur.texte}
          </p>
        )}
        <div className="md:col-span-4">
          <button type="submit" aria-disabled={noter.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            {noter.isPending ? "Enregistrement…" : "Enregistrer le retour"}
          </button>
        </div>
      </form>
    </section>
  );
}
