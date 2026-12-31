import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useNoteClassSession, useSessionFeedback, type ClassSessionBack, type SessionFeedback } from "../../api/academySessionFeedback";
import { button as buttonClass, card as cardClass, focus } from "./AcademyLayout";
import { SessionHeader } from "./SessionHeader";
import { SessionThread } from "./Attendances";

// La sous-page « Retours de séance » d'une session, d'après l'écran v1
// `participant_lists/session_feedbacks` : « Noter une séance » (séance, note,
// recommandation, commentaire), puis les retours groupés par séance datée.

const MAX = 5;

export function SessionFeedback() {
  const { id } = useParams();
  const page = useSessionFeedback(id);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <SessionThread id={id} name={page.data?.header.session.name} page="Retours" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des retours…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les retours.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader header={page.data.header} active="feedbacks" />
          <Feedback d={page.data} />
        </>
      )}
    </div>
  );
}

function Feedback({ d }: { d: SessionFeedback }) {
  const [announcement, setAnnouncement] = useState("");
  // Une annonce identique à la précédente se tairait : on vide, puis on remplit au tour suivant.
  const timer = useRef<number | undefined>(undefined);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  const announce = (text: string) => {
    window.clearTimeout(timer.current);
    setAnnouncement("");
    timer.current = window.setTimeout(() => setAnnouncement(text), 50);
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
        {announcement}
      </p>

      {d.class_sessions.length === 0 ? (
        <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret" data-testid="feedbacks-empty">
          Planifie au moins une séance pour recueillir des retours.
        </p>
      ) : (
        <>
          {d.can_write && <Note d={d} onNote={(classSession) => announce(`Retour enregistré pour ${classSession}.`)} />}
          <div className="flex flex-col gap-7">
            {d.class_sessions.map((s) => (
              <section key={s.id} aria-labelledby={`seance-retours-${s.id}`} data-testid="feedback-session-group">
                <div className="flex flex-wrap items-baseline justify-between gap-2">
                  <h3 id={`seance-retours-${s.id}`} className="m-0 break-words text-lg font-extrabold text-encre">
                    {s.label}
                  </h3>
                  <span className="text-sm text-texte-discret">{s.count_label}</span>
                </div>
                {s.feedbacks.length > 0 ? (
                  <ul className="m-0 mt-3 flex list-none flex-col gap-3 p-0">
                    {s.feedbacks.map((r) => (
                      <Back key={r.id} r={r} />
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

function Back({ r }: { r: ClassSessionBack }) {
  return (
    <li className={`${cardClass} p-4`} data-testid="feedback-row">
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

type Field = "seance" | "rating" | null;

function Note({ d, onNote }: { d: SessionFeedback; onNote: (classSession: string) => void }) {
  const saveNote = useNoteClassSession(d.id);
  const ids = useId();
  const [classSession, setClassSession] = useState(String(d.class_sessions[0]?.id ?? ""));
  const [note, setNote] = useState("");
  const [recommended, setRecommended] = useState(false);
  const [comment, setComment] = useState("");
  const [error, setError] = useState<{ text: string; field: Field; n: number } | null>(null);
  const classSessionField = useRef<HTMLSelectElement>(null);
  const noteField = useRef<HTMLSelectElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);

  // La séance choisie a disparu (relue entre-temps) : on revient à la première.
  useEffect(() => {
    if (!d.class_sessions.some((s) => String(s.id) === classSession)) setClassSession(String(d.class_sessions[0]?.id ?? ""));
  }, [d.class_sessions, classSession]);

  // Le focus suit l'erreur après le rendu : sur le champ fautif, sinon sur l'alerte.
  useEffect(() => {
    if (!error) return;
    if (error.field === "rating") noteField.current?.focus();
    else if (error.field === "seance") classSessionField.current?.focus();
    else alert.current?.focus();
  }, [error]);

  const report = (text: string, field: Field) => setError((x) => ({ text: text, field: field, n: (x?.n ?? 0) + 1 }));
  const errorId = `${ids}-erreur`;
  const faulty = (c: Field) => (error && error.field === c ? { "aria-invalid": true as const, "aria-describedby": errorId } : {});

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (saveNote.isPending) return;
    if (!note) {
      report("Choisis une note de 1 à 5.", "rating");
      return;
    }
    const label = d.class_sessions.find((s) => String(s.id) === classSession)?.label ?? "la séance";
    setError(null);
    saveNote.mutate(
      { class_session_id: Number(classSession), rating: Number(note), comment: comment.trim(), would_recommend: recommended ? true : null },
      {
        onSuccess: () => {
          setNote("");
          setRecommended(false);
          setComment("");
          onNote(label);
        },
        onError: (x) => {
          if (x instanceof ApiError && x.code === "invalid") report("Choisis une note de 1 à 5.", "rating");
          else if (x instanceof ApiError && x.status === 404) report("Cette séance n'existe plus. Choisis-en une autre.", "seance");
          else if (x instanceof ApiError && x.code === "read_only_project") report("Tu ne fais que lire cette session : le retour ne s'enregistre pas d'ici.", null);
          else report("Le retour n'a pas pu être enregistré. Réessaie.", null);
        },
      },
    );
  };

  const check = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre placeholder:text-texte-discret ${focus}`;
  const caption = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce";
  return (
    <section aria-labelledby={`${ids}-titre`} className={`${cardClass} p-5`} data-testid="feedback-form">
      <h3 id={`${ids}-titre`} className="m-0 text-lg font-black text-encre">
        Noter une séance
      </h3>
      <form noValidate onSubmit={send} className="mt-4 grid gap-4 md:grid-cols-4 md:items-end">
        <label className={`${caption} md:col-span-2`}>
          Séance
          <select ref={classSessionField} value={classSession} onChange={(e) => setClassSession(e.target.value)} className={check} {...faulty("seance")}>
            {d.class_sessions.map((s) => (
              <option key={s.id} value={s.id}>
                {s.label}
              </option>
            ))}
          </select>
        </label>
        <label className={caption}>
          Note
          <select ref={noteField} value={note} onChange={(e) => setNote(e.target.value)} className={check} {...faulty("rating")}>
            <option value="">Choisir</option>
            {d.notes.map((n) => (
              <option key={n.value} value={n.value}>
                {n.label}
              </option>
            ))}
          </select>
        </label>
        <label className="flex min-h-11 items-center gap-2 text-[15px] text-encre">
          <input type="checkbox" checked={recommended} onChange={(e) => setRecommended(e.target.checked)} className={`h-5 w-5 flex-none accent-prune ${focus}`} />
          Recommanderait la formation
        </label>
        <label className={`${caption} md:col-span-4`}>
          Commentaire
          <textarea
            value={comment}
            onChange={(e) => setComment(e.target.value)}
            rows={2}
            placeholder="Ce qu'on retient de la séance…"
            className={`${check} py-2`}
          />
        </label>
        {error && (
          <p key={error.n} ref={alert} id={errorId} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte outline-none md:col-span-4">
            {error.text}
          </p>
        )}
        <div className="md:col-span-4">
          <button type="submit" aria-disabled={saveNote.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            {saveNote.isPending ? "Enregistrement…" : "Enregistrer le retour"}
          </button>
        </div>
      </form>
    </section>
  );
}
