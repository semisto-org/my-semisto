import { useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import {
  useAcceptProposal,
  usePostponeProposal,
  usePropose,
  useRefusalNote,
  useRefuseProposal,
  useRemoveProposal,
  useSupportProposal,
  type MeetingPage,
  type MeetingProposals as Proposals,
} from "../../api/meetings";
import { useAlertText } from "../../lib/announce";
import { Avatar } from "../../ui/Avatar";
import { Button } from "../../ui/Button";
import { button as buttonClass, focus } from "../academy/AcademyLayout";
import { EmptyState, refusal, useRefocus, type Feedback } from "./Common";

// The agenda proposals, after the v1 `agenda_proposals/_section`: a participant
// proposes a point (a title and two lines of plain text, as the model keeps
// them); the organizers add it to the agenda, postpone it to the next meeting
// of the same type (the confirmation names where it lands, or says why it
// cannot), or delete it; the author withdraws their own. New proposals close
// with the meeting; the organizers keep their gestures on those left.
// Layout mirrors v1 `_proposal`: dotted circle, author avatar, and the same
// prune text/icon gestures for Ajouter / Reporter / Supprimer.
//
// Michael, 2026-12-15: an organizer may REFUSE a point with a note saying why
// (the proposal stays listed, marked « Refusé », the author is notified), then
// edit or delete that note; the other participants SUPPORT a point (thumbs up).

const primaryClass = `${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const neutralClass = `${buttonClass} border border-encre/14 bg-white text-encre-douce`;
const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 aria-[invalid=true]:border-alerte ${focus}`;
const actionClass = `inline-flex min-h-11 items-center gap-1.5 rounded-full px-3 text-xs font-semibold text-prune hover:bg-survol-liste aria-disabled:cursor-wait aria-disabled:opacity-70 ${focus}`;

function proposalRefusal(error: unknown): string {
  const code = error instanceof ApiError ? error.code : null;
  switch (code) {
    case "participants_only":
      return "Seuls les participants et les organisateurs de la réunion proposent des points.";
    case "organizers_only":
      return "Seuls les organisateurs de la réunion valident, suppriment ou reportent une proposition.";
    case "author_or_organizers_only":
      return "Seuls l'auteur et les organisateurs retirent une proposition.";
    case "proposals_closed":
      return "La réunion est terminée : plus de nouvelle proposition.";
    case "event_cancelled":
      return "La réunion est annulée : la proposition ne peut plus rejoindre son ordre du jour.";
    case "no_next_meeting":
      return "Aucune prochaine réunion du même type n'est planifiée : planifie-la d'abord pour y reporter ce point.";
    case "supporters_only":
      return "Seuls les participants soutiennent un point, et jamais le leur.";
    case "not_refused":
      return "Ce point n'est pas refusé : il n'a pas de note de refus.";
    case "not_found":
      return "Cette proposition n'existe plus : la page vient d'être relue.";
    case "invalid":
      return "Ce titre n'a pas pu être enregistré : raccourcis-le ou reformule-le.";
    default:
      return refusal(error);
  }
}

type Confirmation = { id: number; kind: "postpone" | "remove" } | null;
// The note form under a proposal: refusing it, or editing the note of a refusal.
type NoteForm = { id: number; kind: "refuse" | "edit" } | null;

function DottedLineCircle() {
  return (
    <svg className="mt-0.5 h-[17px] w-[17px] shrink-0 text-encre/30" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.6" strokeDasharray="3 2.6" aria-hidden="true">
      <circle cx="12" cy="12" r="9" />
    </svg>
  );
}

function CheckIcon() {
  return (
    <svg className="h-3.5 w-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M5 12.5l4.2 4.2L19 7" />
    </svg>
  );
}

function PostponeIcon() {
  return (
    <svg className="h-3.5 w-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <rect x="3.5" y="5" width="17" height="15" rx="2" />
      <path d="M3.5 10h17M8 3v4M16 3v4M10 15h5M13 13l2 2-2 2" />
    </svg>
  );
}

function BinIcon() {
  return (
    <svg className="h-3.5 w-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M3 6h18M8 6V4h8v2M19 6l-1 14H6L5 6M10 11v6M14 11v6" />
    </svg>
  );
}

function RefuseIcon() {
  return (
    <svg className="h-3.5 w-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true">
      <circle cx="12" cy="12" r="8.5" />
      <path d="M6 18L18 6" />
    </svg>
  );
}

function ThumbIcon() {
  return (
    <svg className="h-4 w-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M7 11v9H4v-9h3zM7 11l4-7.5c1.4 0 2.3 1.1 2 2.5L12.3 10H18a2 2 0 0 1 2 2.3l-1.1 6A2 2 0 0 1 17 20H7" />
    </svg>
  );
}

const buttonSupportClass = `inline-flex min-h-9 items-center gap-1.5 rounded-full border px-2.5 text-xs font-semibold aria-disabled:cursor-wait aria-disabled:opacity-70 ${focus}`;

function names(list: string[]): string {
  if (list.length <= 1) return list.join("");
  return `${list.slice(0, -1).join(", ")} et ${list.at(-1)}`;
}

// The thumbs up: a toggle for who may support, the count and names for all.
function Support({ it, busy, onToggle }: { it: Proposals["items"][number]; busy: boolean; onToggle: () => void }) {
  const n = it.supporters.length;
  const who = n > 0 ? `Soutenu par ${names(it.supporters)}` : "Personne ne soutient encore ce point";
  if (!it.can_support) {
    if (n === 0) return null;
    return (
      <span className="inline-flex items-center gap-1.5 text-xs font-semibold text-encre-douce" title={who} data-testid="proposal-supports">
        <ThumbIcon />
        <span>{n}</span>
        <span className="sr-only">{who}</span>
      </span>
    );
  }
  return (
    <button
      type="button"
      aria-pressed={it.supported}
      aria-disabled={busy || undefined}
      onClick={onToggle}
      title={who}
      data-focus={`support-${it.id}`}
      data-testid="proposal-support"
      aria-label={`${it.supported ? "Retirer mon soutien" : "Soutenir ce point"} : ${it.title}. ${who}.`}
      className={`${buttonSupportClass} ${it.supported ? "border-prune bg-prune text-white" : "border-encre/14 bg-white text-encre-douce hover:bg-survol-liste"}`}
    >
      <ThumbIcon />
      <span aria-hidden="true">{n > 0 ? n : "Soutenir"}</span>
    </button>
  );
}

function RemoveIcon() {
  return (
    <svg className="h-3.5 w-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true">
      <path d="M6 6l12 12M18 6L6 18" />
    </svg>
  );
}

export function MeetingProposals({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const p = m.proposals;
  const refocus = useRefocus();
  const accept = useAcceptProposal(m.id);
  const postpone = usePostponeProposal(m.id);
  const remove = useRemoveProposal(m.id);
  const refuse = useRefuseProposal(m.id);
  const actionNote = useRefusalNote(m.id);
  const support = useSupportProposal(m.id);
  const [confirmation, setConfirmation] = useState<Confirmation>(null);
  const [noteForm, setNoteForm] = useState<NoteForm>(null);
  const [form, setForm] = useState(false);
  if (!p || (p.items.length === 0 && !p.can_propose)) return null;
  const busy = accept.isPending || postpone.isPending || remove.isPending || refuse.isPending || actionNote.isPending;

  const after = (text: string) => {
    setConfirmation(null);
    feedback.announce(text);
    refocus("proposals-title");
  };

  const add = (id: number, title: string) => {
    if (busy) return;
    accept.mutate(id, { onSuccess: () => after(`« ${title} » rejoint l'ordre du jour.`), onError: (e) => feedback.refuse(proposalRefusal(e)) });
  };
  const postponeIt = (id: number) => {
    if (busy) return;
    postpone.mutate(id, {
      onSuccess: (r) => after(`Reporté à « ${r.postponed_to.title ?? "la prochaine réunion"} ».`),
      onError: (e) => feedback.refuse(proposalRefusal(e)),
    });
  };
  const takeOut = (id: number, mine: boolean) => {
    if (busy) return;
    remove.mutate(id, {
      // The same words as the question it answers: an organizer « supprime »,
      // even their own proposal; only an author who is not one « retire ».
      onSuccess: () => after(mine && !p.can_decide ? "Ta proposition est retirée." : "La proposition est supprimée."),
      onError: (e) => feedback.refuse(proposalRefusal(e)),
    });
  };
  const supportIt = (id: number, on: boolean) => {
    if (support.isPending) return;
    support.mutate(
      { pid: id, on },
      { onSuccess: () => feedback.announce(on ? "Ton soutien est ajouté." : "Ton soutien est retiré."), onError: (e) => feedback.refuse(proposalRefusal(e)) },
    );
  };
  const saveNote = (id: number, kind: "refuse" | "edit", note: string, onError: (e: unknown) => void) => {
    if (busy) return;
    const action = kind === "refuse" ? refuse : actionNote;
    action.mutate(
      { pid: id, note },
      {
        onSuccess: () => {
          setNoteForm(null);
          feedback.announce(kind === "refuse" ? "Le point est refusé : son auteur est prévenu." : "La note de refus est enregistrée.");
          refocus("proposals-title");
        },
        onError,
      },
    );
  };
  const deleteNote = (id: number) => {
    if (busy) return;
    actionNote.mutate(
      { pid: id, note: "" },
      { onSuccess: () => after("La note de refus est supprimée."), onError: (e) => feedback.refuse(proposalRefusal(e)) },
    );
  };
  const cancel = (id: number, focusAction: string) => {
    setConfirmation(null);
    refocus(`${focusAction}-${id}`);
  };

  return (
    <section aria-labelledby="meeting-proposals" className="flex flex-col" data-testid="meeting-proposals">
      <h3 id="meeting-proposals" data-focus="proposals-title" tabIndex={-1} className="m-0 text-h3-carte font-black leading-tight text-encre outline-none">
        Propositions
      </h3>

      {p.items.length === 0 ? (
        <EmptyState>Aucune proposition pour l'instant.</EmptyState>
      ) : (
        <ol className="m-0 mt-2 flex list-none flex-col p-0" data-testid="meeting-proposals-list">
          {p.items.map((it) => {
            const removal = it.mine && !p.can_decide;
            const confirmed = confirmation?.id === it.id ? confirmation.kind : null;
            const author = it.author ?? "quelqu'un";
            return (
              <li key={it.id} className="border-b border-dashed border-encre/12 last:border-b-0" data-testid="proposal">
                <div className="flex items-start gap-3.5 px-1 pb-1 pt-2.5">
                  <DottedLineCircle />
                  <div className="min-w-0 flex-1">
                    <p className="m-0 break-words text-sm font-bold leading-snug text-encre">{it.title}</p>
                    {it.description && <p className="m-0 mt-1 whitespace-pre-line break-words text-xs text-encre-douce">{it.description}</p>}
                    <p className="m-0 mt-1.5 flex flex-wrap items-center gap-x-1.5 gap-y-1 text-xs text-texte-discret">
                      <Avatar name={author} size={18} />
                      <span>Proposé par {author}</span>
                      {it.postponed_from && (
                        <>
                          <span aria-hidden="true">·</span>
                          <span className="italic">{it.postponed_from}</span>
                        </>
                      )}
                    </p>
                    {it.refused && (
                      <div className="mt-2 rounded-lg border-l-[3px] border-alerte/60 bg-alerte/5 px-3 py-2" data-testid="proposal-refusal">
                        <p className="m-0 flex flex-wrap items-center gap-x-1.5 text-xs text-encre-douce">
                          <span className="rounded-full bg-alerte/10 px-2 py-0.5 font-bold text-alerte">Refusé</span>
                          {it.refused_by && <span>par {it.refused_by}</span>}
                        </p>
                        {it.refusal_note ? (
                          <p className="m-0 mt-1 whitespace-pre-line break-words text-sm text-encre">{it.refusal_note}</p>
                        ) : (
                          <p className="m-0 mt-1 text-sm italic text-texte-discret">Sans note.</p>
                        )}
                      </div>
                    )}
                  </div>
                  <div className="shrink-0 pt-0.5">
                    <Support it={it} busy={support.isPending} onToggle={() => supportIt(it.id, !it.supported)} />
                  </div>
                </div>

                {noteForm?.id === it.id ? (
                  <div className="pb-2.5 pl-10 pr-1">
                    <RefusalForm
                      id={it.id}
                      kind={noteForm.kind}
                      initial={noteForm.kind === "edit" ? (it.refusal_note ?? "") : ""}
                      max={p.refusal_note_max}
                      busy={busy}
                      onSave={(note, onError) => saveNote(it.id, noteForm.kind, note, onError)}
                      onClose={() => {
                        const k = noteForm.kind;
                        setNoteForm(null);
                        refocus(`${k}-${it.id}`);
                      }}
                    />
                  </div>
                ) : confirmed ? (
                  <div className="pb-2.5 pl-10 pr-1">
                    <Confirm
                      id={it.id}
                      kind={confirmed}
                      p={p}
                      mine={it.mine}
                      titre={it.title}
                      busy={busy}
                      onYes={() => (confirmed === "postpone" ? postponeIt(it.id) : takeOut(it.id, it.mine))}
                      onNo={() => cancel(it.id, confirmed)}
                    />
                  </div>
                ) : (
                  (p.can_decide || removal) && (
                    <div className="flex flex-wrap items-center gap-x-1 gap-y-1 pb-2.5 pl-10 pr-1" data-testid="proposal-gestes">
                      {p.can_accept && (
                        <button type="button" aria-disabled={busy || undefined} onClick={() => add(it.id, it.title)} className={actionClass} aria-label={`Ajouter à l'ordre du jour : ${it.title}`}>
                          <CheckIcon />
                          <span aria-hidden="true">Ajouter à l'ordre du jour</span>
                        </button>
                      )}
                      {p.can_decide && (
                        <button
                          type="button"
                          data-focus={`postpone-${it.id}`}
                          onClick={() => {
                            setNoteForm(null);
                            setConfirmation({ id: it.id, kind: "postpone" });
                            refocus(`confirm-${it.id}`);
                          }}
                          className={actionClass}
                          aria-label={`Reporter : ${it.title}`}
                        >
                          <PostponeIcon />
                          <span aria-hidden="true">Reporter</span>
                        </button>
                      )}
                      {p.can_decide && !it.refused && (
                        <button
                          type="button"
                          data-focus={`refuse-${it.id}`}
                          onClick={() => {
                            setConfirmation(null);
                            setNoteForm({ id: it.id, kind: "refuse" });
                            refocus(`refusal-note-${it.id}`);
                          }}
                          className={actionClass}
                          aria-label={`Refuser : ${it.title}`}
                        >
                          <RefuseIcon />
                          <span aria-hidden="true">Refuser</span>
                        </button>
                      )}
                      {p.can_decide && it.refused && (
                        <button
                          type="button"
                          data-focus={`edit-${it.id}`}
                          onClick={() => {
                            setConfirmation(null);
                            setNoteForm({ id: it.id, kind: "edit" });
                            refocus(`refusal-note-${it.id}`);
                          }}
                          className={actionClass}
                          aria-label={`${it.refusal_note ? "Modifier la note de refus" : "Ajouter une note de refus"} : ${it.title}`}
                        >
                          <span aria-hidden="true">{it.refusal_note ? "Modifier la note" : "Ajouter une note"}</span>
                        </button>
                      )}
                      {p.can_decide && it.refused && it.refusal_note && (
                        <button
                          type="button"
                          aria-disabled={busy || undefined}
                          onClick={() => deleteNote(it.id)}
                          className={actionClass}
                          aria-label={`Supprimer la note de refus : ${it.title}`}
                        >
                          <span aria-hidden="true">Supprimer la note</span>
                        </button>
                      )}
                      <button
                        type="button"
                        data-focus={`remove-${it.id}`}
                        onClick={() => {
                          setNoteForm(null);
                          setConfirmation({ id: it.id, kind: "remove" });
                          refocus(`confirm-${it.id}`);
                        }}
                        className={actionClass}
                        aria-label={`${removal ? "Retirer" : "Supprimer"} : ${it.title}`}
                      >
                        {removal ? <RemoveIcon /> : <BinIcon />}
                        <span aria-hidden="true">{removal ? "Retirer" : "Supprimer"}</span>
                      </button>
                    </div>
                  )
                )}
              </li>
            );
          })}
        </ol>
      )}

      {p.closed_notice && <p className="m-0 mt-2 text-sm text-texte-discret">{p.closed_notice}</p>}

      {p.can_propose &&
        (form ? (
          <div className="mt-3">
            <ProposeForm
              m={m}
              p={p}
              feedback={feedback}
              onClose={() => {
                setForm(false);
                refocus("proposal-open");
              }}
            />
          </div>
        ) : (
          <div className="mt-2 flex flex-col gap-1">
            <Button
              variant="primary"
              data-focus="proposal-open"
              className="self-start"
              onClick={() => {
                setForm(true);
                refocus("proposal-title");
              }}
            >
              Proposer un point
            </Button>
            {m.status !== "running" && <p className="m-0 text-sm text-texte-discret">Les organisateurs l'ajoutent à l'ordre du jour ou le reportent.</p>}
          </div>
        ))}
    </section>
  );
}

// The confirmation of a postponement (it names where the point lands, or why
// it cannot) or of a removal. Escape is « Annuler ».
function Confirm(props: { id: number; kind: "postpone" | "remove"; p: Proposals; mine: boolean; titre: string; busy: boolean; onYes: () => void; onNo: () => void }) {
  const { id, kind, p, mine, busy, onYes, onNo } = props;
  const q = `proposal-q-${id}`;
  const d = `proposal-d-${id}`;
  const impossible = kind === "postpone" && !p.postpone_to;
  const question = kind === "postpone" ? "Reporter à la prochaine réunion ?" : mine && !p.can_decide ? "Retirer ta proposition ?" : "Supprimer cette proposition ?";
  const detail = kind === "postpone" ? (p.postpone_to ?? p.postpone_unavailable) : "Elle disparaît des propositions. Rien n'est ajouté à l'ordre du jour.";
  return (
    <div
      role="group"
      aria-labelledby={q}
      aria-describedby={d}
      className="flex flex-col gap-2 rounded-xl bg-fond-vide px-4 py-3"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onNo();
        }
      }}
    >
      <p id={q} className="m-0 font-bold text-encre">
        {question}
      </p>
      <p id={d} className="m-0 text-sm text-encre-douce">
        {detail}
      </p>
      <div className="flex flex-wrap gap-2">
        {!impossible && (
          <button type="button" data-focus={`confirm-${id}`} aria-disabled={busy || undefined} onClick={onYes} className={primaryClass}>
            {kind === "postpone" ? "Reporter" : mine && !p.can_decide ? "Retirer" : "Supprimer"}
          </button>
        )}
        <button type="button" data-focus={impossible ? `confirm-${id}` : undefined} onClick={onNo} className={neutralClass}>
          {impossible ? "Fermer" : "Annuler"}
        </button>
      </div>
    </div>
  );
}

// Refusing a point (the note is optional, the author is notified either way),
// or editing the note of a refused point. Escape is « Annuler ».
function RefusalForm(props: {
  id: number;
  kind: "refuse" | "edit";
  initial: string;
  max: number;
  busy: boolean;
  onSave: (note: string, onError: (e: unknown) => void) => void;
  onClose: () => void;
}) {
  const { id, kind, initial, max, busy, onSave, onClose } = props;
  const [note, setNote] = useState(initial);
  const [error, setError, key] = useAlertText();
  const fieldId = `refusal-note-${id}`;
  return (
    <form
      noValidate
      className="flex flex-col gap-2 rounded-xl bg-fond-vide px-4 py-3"
      data-testid="refusal-form"
      onSubmit={(e) => {
        e.preventDefault();
        onSave(note.trim(), (x) => setError(proposalRefusal(x)));
      }}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onClose();
        }
      }}
    >
      <label htmlFor={fieldId} className="text-sm font-bold text-encre">
        {kind === "refuse" ? "Pourquoi ce point n'est-il pas retenu ?" : "La note de refus"}{" "}
        {kind === "refuse" && <span className="font-normal text-texte-discret">(facultatif)</span>}
      </label>
      <textarea
        id={fieldId}
        data-focus={fieldId}
        rows={3}
        value={note}
        maxLength={max}
        onChange={(e) => {
          setNote(e.target.value);
          if (error) setError(null);
        }}
        aria-describedby={`${fieldId}-aide${error ? ` ${fieldId}-erreur` : ""}`}
        className={`${fieldClass} py-2`}
      />
      <p id={`${fieldId}-aide`} className="m-0 text-xs text-texte-discret">
        {kind === "refuse" ? "La personne qui l'a proposé est prévenue et lit cette note sur la page de la réunion." : "Laisse vide pour supprimer la note. Le point reste refusé."}
      </p>
      {error && (
        <p id={`${fieldId}-erreur`} key={key} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={busy || undefined} className={primaryClass}>
          {kind === "refuse" ? "Refuser le point" : "Enregistrer"}
        </button>
        <button type="button" onClick={onClose} className={neutralClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function ProposeForm({ m, p, feedback, onClose }: { m: MeetingPage; p: Proposals; feedback: Feedback; onClose: () => void }) {
  const propose = usePropose(m.id);
  const refocus = useRefocus();
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [error, setError, key] = useAlertText();
  // Only the title itself marks the field invalid; a refusal from the server
  // or a lost connection is said in the same place without blaming the field.
  const [invalid, setInvalid] = useState(false);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (propose.isPending) return;
    if (!title.trim()) {
      setError("Donne un titre au point que tu proposes.");
      setInvalid(true);
      refocus("proposal-title");
      return;
    }
    propose.mutate(
      { title: title.trim(), description: description.trim() },
      {
        onSuccess: () => {
          setTitle("");
          setDescription("");
          setError(null);
          setInvalid(false);
          feedback.announce(`Ta proposition « ${title.trim()} » est déposée.`);
          refocus("proposal-title");
        },
        onError: (x) => {
          const invalidField = x instanceof ApiError && x.code === "invalid";
          setError(proposalRefusal(x));
          setInvalid(invalidField);
          refocus(invalidField ? "proposal-title" : "proposal-error");
        },
      },
    );
  };
  return (
    <form
      onSubmit={send}
      noValidate
      className="flex flex-col gap-2 rounded-xl bg-fond-vide px-4 py-3"
      data-testid="proposal-form"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onClose();
        }
      }}
    >
      <label htmlFor="proposal-title" className="text-sm font-bold text-encre">
        Le point que tu proposes
      </label>
      <input
        id="proposal-title"
        data-focus="proposal-title"
        value={title}
        maxLength={p.title_max}
        onChange={(e) => {
          setTitle(e.target.value);
          if (error) setError(null);
          setInvalid(false);
        }}
        aria-invalid={invalid || undefined}
        aria-describedby={error ? "proposal-error" : undefined}
        className={fieldClass}
      />
      {error && (
        <p id="proposal-error" key={key} role="alert" data-focus="proposal-error" tabIndex={-1} className="m-0 text-sm font-bold text-alerte outline-none">
          {error}
        </p>
      )}
      <label htmlFor="proposal-description" className="text-sm font-bold text-encre">
        De quoi s'agit-il ? <span className="font-normal text-texte-discret">(optionnel, deux lignes)</span>
      </label>
      <textarea id="proposal-description" rows={2} value={description} maxLength={p.description_max} onChange={(e) => setDescription(e.target.value)} className={`${fieldClass} py-2`} />
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={propose.isPending || undefined} className={primaryClass}>
          {propose.isPending ? "Envoi…" : "Proposer"}
        </button>
        <button type="button" onClick={onClose} className={neutralClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}
