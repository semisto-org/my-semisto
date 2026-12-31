import { useQueryClient } from "@tanstack/react-query";
import { useEffect, useMemo, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { useAskNova, useCreateMinutesLink, useRegenerateSummary, useShareMinutes, useToggleMinutesLink, useWriteMinutes, type MeetingPage } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { useAlertText } from "../../lib/announce";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { textOf } from "../messaging/rich";
import { button as buttonClass, card as cardClass, focus as focusVisible } from "../academy/AcademyLayout";
import { CopyLink, EmptyState, sectionTitle as sectionTitleClass, refusal, useRefocus, type Feedback } from "./Common";

// The minutes of an ended meeting, after the v1 `minutes/_section`: the card
// (by Nova, retouched, or written by someone), then two gestures of the same
// rank: write them (or edit them, the editor prefilled) and ask Nova (or ask
// again). Minutes written by hand are not replaced without a confirmation
// (`force`). Organizers share Nova's minutes again with the participants.

const primaryClass = `${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaryClass = `${buttonClass} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`;
const neutralClass = `${buttonClass} border border-encre/14 bg-white text-encre-douce`;

// Nova writes in a job: the page is reread until its text arrives.
const WAITING_MS = 4000;
const MAX_WAITING = 45;

function minutesRefusal(error: unknown, action: "ask" | "share" | "write" = "ask"): string {
  const code = error instanceof ApiError ? error.code : null;
  if (code === "organizers_only" && action === "share") return "Seuls les organisateurs partagent le compte rendu.";
  if (code === "organizers_only") return "Seuls les organisateurs, les participants et les admins du hub demandent le compte rendu à Nova.";
  if (code === "rate_limited") return "Trop de demandes à la suite : attends quelques minutes avant de redemander à Nova.";
  if (code === "meeting_wrong_state") return "La réunion n'est pas terminée : le compte rendu attend sa fin.";
  if (code === "minutes_by_hand") return "Un compte rendu écrit à la main est là : confirme avant que Nova le remplace.";
  return refusal(error);
}

// Le compte rendu d'un événement ou d'une réunion pas encore terminée (à venir
// ou en cours), en lecture (v1 `_details`) : son texte, sa signature, et le lien
// public pour qui écrit au projet.
export function EventMinutes({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const c = m.minutes;
  // Une réunion terminée a sa propre section (MeetingMinutes) : pas de double rendu.
  if (!c || (m.meeting_mode && m.status === "ended")) return null;
  const signature = c.nova_stamp ?? c.edit_stamp;
  return (
    <section aria-labelledby="event-minutes" className="flex flex-col gap-3" data-testid="event-minutes">
      <h2 id="event-minutes" className={sectionTitleClass}>
        Compte rendu
      </h2>
      <div className={`${cardClass} p-5`}>
        <RichText html={c.html} />
        {signature && <p className="m-0 mt-3 text-xs text-texte-discret">{signature}</p>}
      </div>
      {c.public_link && <PublicLink id={m.id} link={c.public_link.link} feedback={feedback} />}
    </section>
  );
}

export function MeetingMinutes({ m, feedback: page }: { m: MeetingPage; feedback: Feedback }) {
  // The refusals of the minutes are shown next to the minutes, not above the
  // page header; announcements still go through the page's live region.
  const [refusalText, setRefusal] = useState<{ text: string; n: number } | null>(null);
  const refusalRef = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (refusalText) refusalRef.current?.focus();
  }, [refusalText]);
  const feedback = useMemo<Feedback>(
    () => ({
      announce: (text) => {
        setRefusal(null);
        page.announce(text);
      },
      fail: (error) => setRefusal((x) => ({ text: minutesRefusal(error), n: (x?.n ?? 0) + 1 })),
      refuse: (text) => setRefusal((x) => ({ text, n: (x?.n ?? 0) + 1 })),
      clear: () => setRefusal(null),
      focus: page.focus,
    }),
    [page],
  );
  const g = m.minutes_gestures;
  const client = useQueryClient();
  const refocus = useRefocus();
  const write = useWriteMinutes(m.id);
  const ask = useAskNova(m.id);
  const share = useShareMinutes(m.id);
  const regenerate = useRegenerateSummary(m.id);
  const [editing, setEditing] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const [waiting, setWaiting] = useState<string | null>(null);
  const [errorText, setError, key] = useAlertText();
  const editor = useRef<EditorHandle>(null);
  const busy = write.isPending || ask.isPending || share.isPending || regenerate.isPending;
  const html = m.minutes?.html ?? null;

  // While Nova writes, reread the page; its text arriving ends the wait.
  useEffect(() => {
    if (waiting === null) return;
    if ((html ?? "") !== waiting) {
      setWaiting(null);
      feedback.announce("Le compte rendu de Nova est arrivé.");
      return;
    }
    let n = 0;
    const t = window.setInterval(() => {
      n += 1;
      if (n > MAX_WAITING) {
        window.clearInterval(t);
        setWaiting(null);
        feedback.announce("Nova n'a pas encore fini : recharge la page plus tard.");
        return;
      }
      void client.invalidateQueries({ queryKey: ["meetings", "page", String(m.id)] });
    }, WAITING_MS);
    return () => window.clearInterval(t);
  }, [waiting, html, client, m.id, feedback]);

  useEffect(() => {
    if (editing) editor.current?.focus();
  }, [editing]);

  const closeEditing = () => {
    setEditing(false);
    setError(null);
    refocus("minutes-write");
  };

  const save = () => {
    if (busy) return;
    const content = editor.current?.html() ?? "";
    write.mutate(textOf(content) ? content : "", {
      onSuccess: () => {
        feedback.announce(textOf(content) ? "Le compte rendu est enregistré." : "Le compte rendu est vidé.");
        closeEditing();
      },
      onError: (e) => setError(minutesRefusal(e)),
    });
  };

  const request = (force: boolean) => {
    if (busy) return;
    ask.mutate(force, {
      onSuccess: () => {
        setConfirm(false);
        setWaiting(html ?? "");
        feedback.announce("Nova rédige le compte rendu : il apparaîtra ici dans quelques instants.");
        refocus("minutes-ask");
      },
      onError: (e) => {
        if (e instanceof ApiError && e.code === "minutes_by_hand") {
          setConfirm(true);
          refocus("minutes-replace");
          return;
        }
        setConfirm(false);
        feedback.refuse(minutesRefusal(e));
      },
    });
  };

  const shareIt = () => {
    if (busy) return;
    share.mutate(undefined, {
      onSuccess: () => {
        feedback.announce("Les participants sont prévenus du compte rendu.");
        refocus("minutes-share");
      },
      onError: (e) => feedback.refuse(minutesRefusal(e, "share")),
    });
  };

  const summarize = () => {
    if (busy) return;
    regenerate.mutate(undefined, {
      onSuccess: () => {
        feedback.announce("Nova reprend le résumé de cette réunion : il apparaîtra sur la prochaine édition.");
        refocus("minutes-summary");
      },
      onError: (e) => {
        const code = e instanceof ApiError ? e.code : null;
        feedback.refuse(
          code === "organizers_only" ? "Seuls les organisateurs peuvent regénérer le résumé." : code === "no_minutes" ? "Il n'y a pas de compte rendu à résumer." : refusal(e),
        );
      },
    });
  };

  // The signature of the v1 card: Nova's badge with its date and template,
  // then the last human hand (« Retouché par … le … à … »), or « Écrit par …
  // le … à … » for minutes written by hand.
  const byNova = !!m.minutes && (m.minutes.by_nova || m.minutes.retouched);
  const signature = m.minutes
    ? [byNova ? ["Rédigé par Nova", m.minutes.nova_stamp].filter(Boolean).join(", ") : null, m.minutes.edit_stamp].filter(Boolean).map((x) => `${x}.`)
    : [];

  return (
    <section aria-labelledby="meeting-minutes" className="flex flex-col gap-3">
      <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-2">
        <h2 id="meeting-minutes" className={sectionTitleClass}>
          Compte rendu
        </h2>
        {m.can_regenerate_summary && m.minutes && (
          <button type="button" data-focus="minutes-summary" aria-disabled={busy || undefined} onClick={summarize} className={neutralClass}>
            Regénérer le résumé
          </button>
        )}
        {g?.can_share && (
          <button type="button" data-focus="minutes-share" aria-disabled={busy || undefined} onClick={shareIt} className={neutralClass}>
            Partager le compte rendu
          </button>
        )}
      </div>

      {refusalText && (
        <p key={refusalText.n} ref={refusalRef} role="alert" tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-4 py-3 font-bold text-ton-erreur outline-none" data-testid="minutes-alert">
          {refusalText.text}
        </p>
      )}

      {editing ? null : m.minutes ? (
        <>
          {signature.length > 0 && (
            <p className="m-0 text-sm text-texte-discret" data-testid="meeting-minutes-signature">
              {signature.join(" ")}
            </p>
          )}
          <RichText html={m.minutes.html} className="rounded-xl bg-fond-vide px-5 py-4" data-testid="meeting-minutes" />
        </>
      ) : (
        <EmptyState>Pas encore de compte rendu.</EmptyState>
      )}

      {waiting !== null && (
        <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-encre" data-testid="minutes-waiting">
          Nova rédige le compte rendu : il apparaîtra ici dans quelques instants.
        </p>
      )}

      {g && editing && (
        <div
          className="flex flex-col gap-2"
          data-testid="minutes-form"
          onKeyDown={(e) => {
            if (e.key === "Escape" && !e.defaultPrevented) {
              e.preventDefault();
              closeEditing();
            }
          }}
        >
          <span id="minutes-editor-label" className="text-sm font-bold text-encre-douce">
            Le compte rendu
          </span>
          <div className="min-w-0">
            <DocumentEditor
              ref={editor}
              id="minutes-editor"
              label="Le compte rendu"
              labelledBy="minutes-editor-label"
              placeholder="Ce qui s'est dit, ce qui a été décidé, ce qui reste à faire…"
              initial={g.source}
              invalid={errorText ? true : undefined}
              describedBy={errorText ? "minutes-error" : undefined}
            />
          </div>
          {errorText && (
            <p id="minutes-error" key={key} role="alert" className="m-0 text-sm font-bold text-alerte">
              {errorText}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button type="button" aria-disabled={write.isPending || undefined} onClick={save} className={primaryClass}>
              {write.isPending ? "Enregistrement…" : "Enregistrer le compte rendu"}
            </button>
            <button type="button" onClick={closeEditing} className={neutralClass}>
              Annuler
            </button>
          </div>
        </div>
      )}

      {g && !editing && (
        <div className="flex flex-col gap-2" data-testid="minutes-gestures">
          <div className="flex flex-wrap gap-2">
            <button type="button" data-focus="minutes-write" onClick={() => setEditing(true)} className={secondaryClass}>
              {m.minutes ? "Modifier le compte rendu" : "Écrire le compte rendu"}
            </button>
            {g.can_request && !confirm && (
              <button
                type="button"
                data-focus="minutes-ask"
                aria-disabled={busy || waiting !== null || undefined}
                onClick={() => {
                  if (waiting !== null) return;
                  if (g.by_hand) {
                    setConfirm(true);
                    refocus("minutes-replace");
                  } else request(false);
                }}
                className={secondaryClass}
              >
                {ask.isPending ? "Demande en cours…" : m.minutes?.by_nova ? "Redemander à Nova" : "Demander à Nova"}
              </button>
            )}
          </div>
          <p className="m-0 text-sm text-texte-discret">
            {m.minutes?.by_nova
              ? "Tu peux corriger ou compléter le texte de Nova : l'éditeur s'ouvre ici, prérempli ; ta retouche sera signée."
              : m.minutes
                ? "L'éditeur s'ouvre ici, prérempli avec le texte actuel."
                : "Tu peux l'écrire toi-même : l'éditeur s'ouvre ici, sur le compte rendu seul."}
            {g.can_request &&
              (g.by_hand
                ? " Un compte rendu écrit à la main est là : Nova te demandera confirmation avant de le remplacer."
                : " Nova s'appuie sur l'ordre du jour, les notes prises par point, les notes de chacun, la retranscription, les tâches et le fil.")}
          </p>
          {confirm && (
            <div
              role="group"
              aria-labelledby="minutes-replace-q"
              aria-describedby="minutes-replace-d"
              className="flex flex-col gap-2 rounded-xl bg-fond-vide px-4 py-3"
              data-testid="minutes-replace-confirm"
              onKeyDown={(e) => {
                if (e.key === "Escape") {
                  e.preventDefault();
                  setConfirm(false);
                  refocus("minutes-ask");
                }
              }}
            >
              <p id="minutes-replace-q" className="m-0 font-bold text-encre">
                Remplacer le compte rendu existant ?
              </p>
              <p id="minutes-replace-d" className="m-0 text-sm text-encre-douce">
                Ce compte rendu a été écrit ou retouché à la main. Nova va le remplacer par le sien : le texte actuel sera perdu.
              </p>
              <div className="flex flex-wrap gap-2">
                <button type="button" data-focus="minutes-replace" aria-disabled={busy || undefined} onClick={() => request(true)} className={primaryClass}>
                  {ask.isPending ? "Demande en cours…" : "Remplacer"}
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setConfirm(false);
                    refocus("minutes-ask");
                  }}
                  className={neutralClass}
                >
                  Annuler
                </button>
              </div>
            </div>
          )}
        </div>
      )}

      {g?.public_link && !editing && <PublicLink id={m.id} link={g.public_link.link} feedback={feedback} />}
    </section>
  );
}

// Le lien public du compte rendu (v1 `public_links/_control` sur un
// événement) : la personne extérieure lit le compte rendu seul, sans compte.
// Obtenu une fois, il se copie, s'ouvre, se désactive (l'adresse répond alors
// « plus disponible ») et se réactive. Le focus suit le bouton qui remplace
// celui qu'on a pressé.
function linkRefusal(error: unknown): string {
  if (error instanceof ApiError && error.code === "impersonation_refused") {
    return "Pendant une prise d'identité, on n'ouvre ni ne rouvre de lien public : fais-le en ton nom propre.";
  }
  return refusal(error);
}

export function PublicLink({ id, link: link, feedback }: { id: number; link: { active: boolean; path: string } | null; feedback: Feedback }) {
  const create = useCreateMinutesLink(id);
  const toggle = useToggleMinutesLink(id);
  const refocus = useRefocus();
  const busy = create.isPending || toggle.isPending;
  const url = link ? `${window.location.origin}${link.path}` : "";
  const obtain = () => {
    if (busy) return;
    create.mutate(undefined, {
      onSuccess: () => {
        feedback.announce("Lien public du compte rendu créé.");
        refocus("minutes-link-copy");
      },
      onError: (e) => feedback.refuse(linkRefusal(e)),
    });
  };
  const change = (active: boolean) => {
    if (busy) return;
    toggle.mutate(active, {
      onSuccess: () => {
        feedback.announce(active ? "Lien public réactivé." : "Lien public désactivé : l'adresse ne mène plus au compte rendu.");
        refocus("minutes-link-toggle");
      },
      onError: (e) => feedback.refuse(linkRefusal(e)),
    });
  };
  return (
    <div className="flex min-w-0 flex-col gap-2 border-t border-encre/10 pt-4" data-testid="minutes-public-link">
      <div className="flex flex-wrap items-center gap-2">
        <h3 className="m-0 text-h3-carte font-black text-encre">Lien public du compte rendu</h3>
        {link && (
          <span
            className={`rounded-full px-2.5 py-0.5 text-sm font-bold ${link.active ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}
            data-testid="minutes-link-status"
          >
            {link.active ? "Actif" : "Désactivé"}
          </span>
        )}
      </div>
      <p id={`minutes-link-hint-${id}`} className="m-0 text-sm text-texte-discret">
        La personne qui reçoit ce lien lit le compte rendu, sans compte. Rien d'autre de la réunion.
      </p>
      {link ? (
        <div className="flex min-w-0 flex-wrap items-center gap-2">
          <label htmlFor={`minutes-link-url-${id}`} className="sr-only">
            Adresse du lien public
          </label>
          <input
            id={`minutes-link-url-${id}`}
            type="text"
            readOnly
            value={url}
            onFocus={(e) => e.currentTarget.select()}
            aria-describedby={`minutes-link-hint-${id}`}
            className={`min-h-11 w-full min-w-0 rounded-xl border border-filet-champ bg-fond-vide px-3 text-sm text-encre-douce sm:w-auto sm:flex-1 ${focusVisible}`}
            data-testid="minutes-link-url"
          />
          <CopyLink url={url} what="public du compte rendu" feedback={feedback} testId="minutes-link-copy" focusName="minutes-link-copy" />
          <a href={link.path} target="_blank" rel="noopener noreferrer" className={neutralClass} data-testid="minutes-link-open">
            Ouvrir<span className="sr-only"> le compte rendu public (s'ouvre dans un nouvel onglet)</span>
          </a>
          <button
            type="button"
            data-focus="minutes-link-toggle"
            aria-disabled={busy || undefined}
            onClick={() => change(!link.active)}
            className={`${neutralClass} aria-disabled:cursor-wait aria-disabled:opacity-70`}
            data-testid="minutes-link-toggle"
          >
            {link.active ? "Désactiver le lien" : "Réactiver le lien"}
          </button>
        </div>
      ) : (
        <div>
          <button type="button" aria-disabled={busy || undefined} onClick={obtain} className={secondaryClass} data-testid="minutes-link-create">
            {create.isPending ? "Création du lien…" : "Obtenir un lien public"}
          </button>
        </div>
      )}
    </div>
  );
}
