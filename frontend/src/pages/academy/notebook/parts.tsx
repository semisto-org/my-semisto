import { useState, type ReactNode } from "react";
import { useNavigate } from "react-router";
import { useIdeaGesture, type Idea, type Question } from "../../../api/academyIdeas";
import { ApiError } from "../../../api/client";
import { Breadcrumb } from "../../../ui/Navigation";
import { button, card, focus } from "../AcademyLayout";
import { Dialog } from "./Dialog";

// What the screens of the notebook share: the seven questions, the bar that says how
// far an idea is, the frame of a screen under « Idées », and the gesture that puts an
// idea in progress (three at a time at most).

export const QUESTIONS: { key: Question; title: string; missing: string }[] = [
  { key: "venue", title: "Dans quel lieu\u00a0?", missing: "le lieu" },
  { key: "period", title: "À quelle période\u00a0?", missing: "la période" },
  { key: "audience", title: "Pour qui, et pourquoi\u00a0?", missing: "le public" },
  { key: "takeaways", title: "Qu'est-ce qu'on en retient\u00a0?", missing: "ce qu'on en retient" },
  { key: "program", title: "Comment se passe la journée\u00a0?", missing: "le programme" },
  { key: "facilitators", title: "Qui anime\u00a0?", missing: "l'animation" },
  { key: "price", title: "À quel prix\u00a0?", missing: "le prix" },
];

export const questionTitle = (key: Question, days = 1) =>
  key === "program" && days > 1 ? "Comment se passent les journées\u00a0?" : (QUESTIONS.find((q) => q.key === key)?.title ?? "");

export const plain = `${button} md:min-h-11! border border-encre/18 bg-white text-encre hover:bg-survol-liste aria-disabled:cursor-wait aria-disabled:opacity-60`;
export const dark = `${button} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-60`;
export const quiet = `${button} text-encre-douce hover:bg-survol-liste`;
export const textLink = `inline-flex min-h-11 items-center text-[15px] font-bold text-prune underline underline-offset-[3px] hover:text-encre ${focus}`;
export const inputClass = `min-h-[46px] w-full min-w-0 rounded-xl border border-filet-champ bg-white px-4 text-[16px] text-encre placeholder:text-texte-discret aria-[invalid=true]:border-alerte ${focus}`;
export const labelClass = "flex min-w-0 flex-col gap-1.5 text-[15px] font-bold text-encre";
export const sectionTitle = "m-0 text-[23px] font-black leading-tight text-encre";

export const plural = (n: number, one: string, several: string) => `${n} ${n > 1 ? several : one}`;
export const answers = (n: number) => plural(n, "réponse sur 7", "réponses sur 7");

export const pathOf = (url: string) => url.replace(/^\/app/, "") || "/";

export function SevenBar({ count }: { count: number }) {
  return (
    <span aria-hidden="true" className="flex gap-1">
      {QUESTIONS.map((q, i) => (
        <span key={q.key} className={`h-[7px] flex-1 rounded-full ${i < count ? "bg-vert-action" : "bg-[#e9e1d3]"}`} />
      ))}
    </span>
  );
}

export function messageOf(e: unknown): string {
  if (e instanceof ApiError) {
    const messages = (e.details as { error?: { messages?: string[] } }).error?.messages;
    if (messages?.length) return messages.join(" ");
    if (e.status === 404) return "Cette idée n'est plus dans le carnet. Recharge la page.";
    if (e.status === 403) return "Tu n'as pas l'accès à l'Academy dans ce hub.";
  }
  return "Ça n'a pas abouti. Réessaie.";
}

export function Refusal({ error }: { error: unknown }) {
  return error ? (
    <p role="alert" className="m-0 text-sm font-bold text-alerte">
      {messageOf(error)}
    </p>
  ) : null;
}

type State = { data: unknown; isError: boolean; error: unknown; refetch: () => Promise<unknown> };

// A screen under « Idées »: the way back, then the content, or why there is none.
export function NotebookScreen({ trail, lens, query, children }: { trail: { label: string; to?: string }[]; lens: boolean | null; query: State; children: ReactNode }) {
  const status = query.error instanceof ApiError ? query.error.status : null;
  const refusal =
    lens === false || status === 403
      ? ["Accès réservé", "L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub."]
      : status === 404
        ? ["Introuvable", "Cette idée n'est pas dans le carnet de ce hub."]
        : null;
  return (
    <div className="flex min-w-0 max-w-page flex-col gap-5 pb-10">
      <Breadcrumb items={[{ label: "Academy", to: "/academy" }, ...trail]} />
      {refusal ? (
        <div role="alert" className={`${card} p-6`}>
          <h1 className="m-0 text-xl font-black text-encre">{refusal[0]}</h1>
          <p className="mb-0 mt-2 text-encre-douce">{refusal[1]}</p>
        </div>
      ) : query.data ? (
        children
      ) : query.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger cette page.</p>
          <button type="button" onClick={() => void query.refetch()} className={dark}>
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

export const screenTitle = "m-0 break-words text-[clamp(1.7rem,6vw,2.625rem)] font-black leading-[1.12] text-encre focus:outline-none";

// « Creuser »: the idea goes in progress and its card opens. With no room left, the
// person says which idea goes back to the reserve.
export function StartButton({
  idea,
  current,
  max,
  className = plain,
  children = "Creuser",
}: {
  idea: { id: number; title: string };
  current: Pick<Idea, "id" | "title" | "answered">[];
  max: number;
  className?: string;
  children?: ReactNode;
}) {
  const navigate = useNavigate();
  const gesture = useIdeaGesture();
  const [asking, setAsking] = useState(false);
  const start = (insteadOf?: number) => {
    if (gesture.isPending) return;
    gesture.mutate(
      { gesture: "start", id: idea.id, ...(insteadOf ? { instead_of: insteadOf } : {}) },
      {
        onSuccess: () => {
          setAsking(false);
          void navigate(`/academy/ideas/${idea.id}`);
        },
      },
    );
  };
  return (
    <>
      <button type="button" aria-disabled={gesture.isPending} aria-haspopup={current.length >= max ? "dialog" : undefined} onClick={() => (current.length >= max ? setAsking(true) : start())} className={className}>
        {children}
        {children === "Creuser" && <span className="sr-only"> « {idea.title} »</span>}
      </button>
      {!asking && <Refusal error={gesture.error} />}
      {asking && (
        <Dialog title={`${max} idées sont déjà en chantier`} onClose={() => setAsking(false)}>
          <p className="m-0 text-[15px] text-encre-douce">Pour creuser « {idea.title} », laquelle retourne en réserve ? Ses réponses restent.</p>
          <ul className="m-0 flex list-none flex-col gap-2 p-0">
            {current.map((i) => (
              <li key={i.id}>
                <button
                  type="button"
                  aria-disabled={gesture.isPending}
                  onClick={() => start(i.id)}
                  className={`flex min-h-12 w-full flex-col items-start rounded-[14px] border border-filet-champ bg-white px-3.5 py-2.5 text-left hover:bg-survol-liste aria-disabled:opacity-60 ${focus}`}
                >
                  <span className="text-[16px] font-bold text-encre [overflow-wrap:anywhere]">{i.title}</span>
                  <span className="text-sm text-texte-discret">{answers(i.answered)}</span>
                </button>
              </li>
            ))}
          </ul>
          <Refusal error={gesture.error} />
          <button type="button" onClick={() => setAsking(false)} className={`${quiet} self-end`}>
            Annuler
          </button>
        </Dialog>
      )}
    </>
  );
}

export function ConfirmDialog({ title, text, confirm, error, busy, onConfirm, onClose, danger = false }: { title: string; text: ReactNode; confirm: string; error: unknown; busy: boolean; onConfirm: () => void; onClose: () => void; danger?: boolean }) {
  return (
    <Dialog title={title} onClose={onClose}>
      <p className="m-0 text-[15px] text-encre-douce [overflow-wrap:anywhere]">{text}</p>
      <Refusal error={error} />
      <div className="flex flex-wrap items-center justify-end gap-2">
        <button type="button" onClick={onClose} className={quiet}>
          Annuler
        </button>
        <button type="button" aria-disabled={busy} onClick={() => !busy && onConfirm()} className={danger ? `${button} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60` : dark}>
          {confirm}
        </button>
      </div>
    </Dialog>
  );
}
