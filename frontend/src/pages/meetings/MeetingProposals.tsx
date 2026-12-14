import { useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useAcceptProposal, usePostponeProposal, usePropose, useRemoveProposal, type MeetingPage, type MeetingProposals as Proposals } from "../../api/meetings";
import { useAlertText } from "../../lib/announce";
import { bouton, focus } from "../academy/CadreAcademy";
import { refusal, useRefocus, type Feedback } from "./Common";

// The agenda proposals, after the v1 `agenda_proposals/_section`: a participant
// proposes a point (a title and two lines of plain text, as the model keeps
// them); the organizers add it to the agenda, postpone it to the next meeting
// of the same type (the confirmation names where it lands, or says why it
// cannot), or delete it; the author withdraws their own. New proposals close
// with the meeting; the organizers keep their gestures on those left.

const primaire = `${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaire = `${bouton} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`;
const neutre = `${bouton} border border-encre/14 bg-white text-encre-douce`;
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 aria-[invalid=true]:border-alerte ${focus}`;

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
    case "not_found":
      return "Cette proposition n'existe plus : la page vient d'être relue.";
    case "invalid":
      return "Ce titre n'a pas pu être enregistré : raccourcis-le ou reformule-le.";
    default:
      return refusal(error);
  }
}

type Confirmation = { id: number; kind: "postpone" | "remove" } | null;

export function MeetingProposals({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const p = m.proposals;
  const refocus = useRefocus();
  const accept = useAcceptProposal(m.id);
  const postpone = usePostponeProposal(m.id);
  const remove = useRemoveProposal(m.id);
  const [confirmation, setConfirmation] = useState<Confirmation>(null);
  const [form, setForm] = useState(false);
  if (!p || (p.items.length === 0 && !p.can_propose)) return null;
  const occupe = accept.isPending || postpone.isPending || remove.isPending;

  const apres = (texte: string) => {
    setConfirmation(null);
    feedback.announce(texte);
    refocus("proposals-title");
  };

  const ajouter = (id: number, titre: string) => {
    if (occupe) return;
    accept.mutate(id, { onSuccess: () => apres(`« ${titre} » rejoint l'ordre du jour.`), onError: (e) => feedback.refuse(proposalRefusal(e)) });
  };
  const reporter = (id: number) => {
    if (occupe) return;
    postpone.mutate(id, {
      onSuccess: (r) => apres(`Reporté à « ${r.postponed_to.title ?? "la prochaine réunion"} ».`),
      onError: (e) => feedback.refuse(proposalRefusal(e)),
    });
  };
  const retirer = (id: number, mienne: boolean) => {
    if (occupe) return;
    remove.mutate(id, {
      // The same words as the question it answers: an organizer « supprime »,
      // even their own proposal; only an author who is not one « retire ».
      onSuccess: () => apres(mienne && !p.can_decide ? "Ta proposition est retirée." : "La proposition est supprimée."),
      onError: (e) => feedback.refuse(proposalRefusal(e)),
    });
  };
  const annuler = (id: number, geste: string) => {
    setConfirmation(null);
    refocus(`${geste}-${id}`);
  };

  return (
    <section aria-labelledby="meeting-proposals" className="flex flex-col gap-3" data-testid="meeting-proposals">
      <div className="flex flex-wrap items-baseline gap-x-3">
        <h2 id="meeting-proposals" data-focus="proposals-title" tabIndex={-1} className="m-0 text-xl font-extrabold text-encre outline-none">
          Propositions
        </h2>
        {p.items.length > 0 && <span className="text-sm text-texte-discret">{p.items.length} en attente</span>}
      </div>

      {p.items.length === 0 ? (
        <p className="m-0 text-texte-discret">Aucune proposition pour l'instant.</p>
      ) : (
        <ol className="m-0 flex list-none flex-col gap-3 p-0">
          {p.items.map((it) => {
            const retrait = it.mine && !p.can_decide;
            const confirme = confirmation?.id === it.id ? confirmation.kind : null;
            return (
              <li key={it.id} className="flex flex-col gap-2 rounded-xl border border-dashed border-encre/20 bg-white p-4">
                <p className="m-0 break-words font-bold text-encre">{it.title}</p>
                {it.description && <p className="m-0 whitespace-pre-line break-words text-sm text-encre-douce">{it.description}</p>}
                <p className="m-0 text-xs text-texte-discret [overflow-wrap:anywhere]">
                  Proposé par {it.author ?? "quelqu'un"}
                  {it.postponed_from && <span className="italic"> · {it.postponed_from}</span>}
                </p>
                {confirme ? (
                  <Confirm
                    id={it.id}
                    kind={confirme}
                    p={p}
                    mienne={it.mine}
                    titre={it.title}
                    occupe={occupe}
                    onYes={() => (confirme === "postpone" ? reporter(it.id) : retirer(it.id, it.mine))}
                    onNo={() => annuler(it.id, confirme)}
                  />
                ) : (
                  (p.can_decide || retrait) && (
                    <div className="flex flex-wrap gap-2">
                      {p.can_accept && (
                        <button type="button" aria-disabled={occupe || undefined} onClick={() => ajouter(it.id, it.title)} className={secondaire}>
                          Ajouter à l'ordre du jour <span className="sr-only">: {it.title}</span>
                        </button>
                      )}
                      {p.can_decide && (
                        <button
                          type="button"
                          data-focus={`postpone-${it.id}`}
                          onClick={() => {
                            setConfirmation({ id: it.id, kind: "postpone" });
                            refocus(`confirm-${it.id}`);
                          }}
                          className={neutre}
                        >
                          Reporter <span className="sr-only">: {it.title}</span>
                        </button>
                      )}
                      <button
                        type="button"
                        data-focus={`remove-${it.id}`}
                        onClick={() => {
                          setConfirmation({ id: it.id, kind: "remove" });
                          refocus(`confirm-${it.id}`);
                        }}
                        className={neutre}
                      >
                        {retrait ? "Retirer" : "Supprimer"} <span className="sr-only">: {it.title}</span>
                      </button>
                    </div>
                  )
                )}
              </li>
            );
          })}
        </ol>
      )}

      {p.closed_notice && <p className="m-0 text-sm text-texte-discret">{p.closed_notice}</p>}

      {p.can_propose &&
        (form ? (
          <ProposeForm
            m={m}
            p={p}
            feedback={feedback}
            onClose={() => {
              setForm(false);
              refocus("proposal-open");
            }}
          />
        ) : (
          <div className="flex flex-col gap-1">
            <div>
              <button
                type="button"
                data-focus="proposal-open"
                onClick={() => {
                  setForm(true);
                  refocus("proposal-title");
                }}
                className={secondaire}
              >
                Proposer un point
              </button>
            </div>
            {m.status !== "running" && (
              <p className="m-0 text-sm text-texte-discret">
                Un sujet dont tu veux qu'on parle ? Propose-le ici : les organisateurs l'ajoutent à l'ordre du jour, ou le reportent à la prochaine réunion.
              </p>
            )}
          </div>
        ))}
    </section>
  );
}

// The confirmation of a postponement (it names where the point lands, or why
// it cannot) or of a removal. Escape is « Annuler ».
function Confirm(props: { id: number; kind: "postpone" | "remove"; p: Proposals; mienne: boolean; titre: string; occupe: boolean; onYes: () => void; onNo: () => void }) {
  const { id, kind, p, mienne, occupe, onYes, onNo } = props;
  const q = `proposal-q-${id}`;
  const d = `proposal-d-${id}`;
  const impossible = kind === "postpone" && !p.postpone_to;
  const question = kind === "postpone" ? "Reporter à la prochaine réunion ?" : mienne && !p.can_decide ? "Retirer ta proposition ?" : "Supprimer cette proposition ?";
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
          <button type="button" data-focus={`confirm-${id}`} aria-disabled={occupe || undefined} onClick={onYes} className={primaire}>
            {kind === "postpone" ? "Reporter" : mienne && !p.can_decide ? "Retirer" : "Supprimer"}
          </button>
        )}
        <button type="button" data-focus={impossible ? `confirm-${id}` : undefined} onClick={onNo} className={neutre}>
          {impossible ? "Fermer" : "Annuler"}
        </button>
      </div>
    </div>
  );
}

function ProposeForm({ m, p, feedback, onClose }: { m: MeetingPage; p: Proposals; feedback: Feedback; onClose: () => void }) {
  const propose = usePropose(m.id);
  const refocus = useRefocus();
  const [titre, setTitre] = useState("");
  const [description, setDescription] = useState("");
  const [erreur, setErreur, cle] = useAlertText();
  // Only the title itself marks the field invalid; a refusal from the server
  // or a lost connection is said in the same place without blaming the field.
  const [invalide, setInvalide] = useState(false);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (propose.isPending) return;
    if (!titre.trim()) {
      setErreur("Donne un titre au point que tu proposes.");
      setInvalide(true);
      refocus("proposal-title");
      return;
    }
    propose.mutate(
      { title: titre.trim(), description: description.trim() },
      {
        onSuccess: () => {
          setTitre("");
          setDescription("");
          setErreur(null);
          setInvalide(false);
          feedback.announce(`Ta proposition « ${titre.trim()} » est déposée.`);
          refocus("proposal-title");
        },
        onError: (x) => {
          const champ = x instanceof ApiError && x.code === "invalid";
          setErreur(proposalRefusal(x));
          setInvalide(champ);
          refocus(champ ? "proposal-title" : "proposal-error");
        },
      },
    );
  };
  return (
    <form
      onSubmit={envoyer}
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
        value={titre}
        maxLength={p.title_max}
        onChange={(e) => {
          setTitre(e.target.value);
          if (erreur) setErreur(null);
          setInvalide(false);
        }}
        aria-invalid={invalide || undefined}
        aria-describedby={erreur ? "proposal-error" : undefined}
        className={champ}
      />
      {erreur && (
        <p id="proposal-error" key={cle} role="alert" data-focus="proposal-error" tabIndex={-1} className="m-0 text-sm font-bold text-alerte outline-none">
          {erreur}
        </p>
      )}
      <label htmlFor="proposal-description" className="text-sm font-bold text-encre">
        De quoi s'agit-il ? <span className="font-normal text-texte-discret">(optionnel, deux lignes)</span>
      </label>
      <textarea id="proposal-description" rows={2} value={description} maxLength={p.description_max} onChange={(e) => setDescription(e.target.value)} className={`${champ} py-2`} />
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={propose.isPending || undefined} className={primaire}>
          {propose.isPending ? "Envoi…" : "Proposer"}
        </button>
        <button type="button" onClick={onClose} className={neutre}>
          Annuler
        </button>
      </div>
    </form>
  );
}
