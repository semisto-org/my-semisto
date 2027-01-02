import { useEffect, useId, useRef, useState, type KeyboardEvent } from "react";
import { Link, useNavigate } from "react-router";
import {
  useArchiveMeeting,
  useCancelEvent,
  useDeleteMeeting,
  useEndMeeting,
  useMeetingMode,
  useMoveMeeting,
  useMoveTargets,
  useReinstateEvent,
  useResetMeeting,
  useResyncGoogle,
  useStartMeeting,
  type MeetingEvent,
  type MeetingPage,
} from "../../api/meetings";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { SearchableList } from "../../ui/SearchableList";
import { button as buttonClass, focus as focusRing } from "../academy/AcademyLayout";
import { refusal, useRefocus, type Feedback } from "./Common";

// Single « ··· » overflow on the meeting header: Organisation (edit, meeting
// mode, Google, cancel / reinstate, delete) and Rangement (move, archive).
// Start (before) and End (while it runs) are the primary beside ···, in the
// header, as in v1: an organizer finds them without scrolling to the agenda. Delete is organizers and creator only
// (`event.can_delete`).

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const item = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre no-underline hover:bg-survol-liste ${focus}`;
const itemDanger = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-alerte no-underline hover:bg-tuile-rose ${focus}`;
const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focusRing}`;
const titleSectionClass = "m-0 px-3 pb-1 pt-2 text-xs font-bold text-texte-discret";

type Scope = "this" | "following" | "all";

export function organisationActionHas(m: MeetingPage) {
  const e = m.event;
  const mode = Boolean(e.can_toggle_meeting_mode) && m.status !== "running";
  const google = Boolean(e.can_resync_google);
  return mode || google || m.can_write || Boolean(m.can_reset_meeting) || e.can_cancel || e.can_reinstate || Boolean(e.can_delete);
}

export function filingActionHas(e: MeetingEvent) {
  return Boolean(e.can_move || e.can_archive);
}

export function MeetingOrganisation({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const e = m.event;
  const start = useStartMeeting(m.id);
  const end = useEndMeeting(m.id);
  const mode = useMeetingMode(m.id);
  const resend = useResyncGoogle(m.id);
  const cancel = useCancelEvent(m.id);
  const restore = useReinstateEvent(m.id);
  const putBack = useResetMeeting(m.id);
  const remove = useDeleteMeeting(m.id);
  const move = useMoveMeeting(m.id);
  const archive = useArchiveMeeting(m.id);
  const navigate = useNavigate();
  const refocus = useRefocus();
  const [open, setOpen] = useState(false);
  const [confirmEnd, setConfirmEnd] = useState(false);
  const [confirmMode, setConfirmMode] = useState(false);
  const [confirmCancel, setConfirmCancel] = useState(false);
  const [confirmRestore, setConfirmRestore] = useState(false);
  const [confirmPutBack, setConfirmPutBack] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState<Scope | null>(null);
  const [choose, setChoose] = useState(false);
  const [target, setTarget] = useState("");
  const [reason, setReason] = useState("");
  const targets = useMoveTargets(m.id, choose);
  const reasonField = useRef<HTMLInputElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const list = useRef<HTMLDivElement>(null);
  const idMenu = useId();
  const cancelId = useId();
  const idOrg = useId();
  const rankId = useId();

  const orgAvailable = organisationActionHas(m);
  const availableRank = filingActionHas(e);
  const availableMenu = orgAvailable || availableRank;
  const startAvailable = m.can_organize && m.meeting_mode && !m.cancelled && m.status === "upcoming";
  const finishAvailable = m.can_organize && m.meeting_mode && !m.cancelled && m.status === "running";
  const modeAvailable = Boolean(e.can_toggle_meeting_mode) && m.status !== "running";
  const googleAvailable = Boolean(e.can_resync_google);
  const editAvailable = m.can_write;
  const cancelAvailable = Boolean(e.can_cancel);
  const restoreAvailable = Boolean(e.can_reinstate);
  const putBackAvailable = Boolean(m.can_reset_meeting);
  const deleteAvailable = Boolean(e.can_delete);
  const meeting = m.meeting_mode;
  const name = meeting ? "la réunion" : "l'événement";

  useEffect(() => {
    if (!open) return;
    const outside = (ev: MouseEvent) => {
      const nodeTarget = ev.target as Node;
      if (!list.current?.contains(nodeTarget) && !trigger.current?.contains(nodeTarget)) setOpen(false);
    };
    document.addEventListener("mousedown", outside);
    return () => document.removeEventListener("mousedown", outside);
  }, [open]);

  useEffect(() => {
    if (!open) return;
    const first = list.current?.querySelector<HTMLElement>('[role="menuitem"]');
    first?.focus();
  }, [open]);

  useEffect(() => {
    if (confirmCancel) reasonField.current?.focus();
  }, [confirmCancel]);

  if (!availableMenu && !startAvailable && !finishAvailable && !confirmEnd && !confirmMode && !confirmCancel && !confirmRestore && !confirmPutBack && !confirmDelete && !choose) return null;

  const close = () => {
    setOpen(false);
    trigger.current?.focus();
  };

  const items = () => [...(list.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  const onKey = (ev: KeyboardEvent<HTMLDivElement>) => {
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const go = (j: number) => {
      ev.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (ev.key === "ArrowDown") go(i + 1);
    else if (ev.key === "ArrowUp") go(i - 1);
    else if (ev.key === "Home") go(0);
    else if (ev.key === "End") go(l.length - 1);
    else if (ev.key === "Escape" || ev.key === "Tab") {
      ev.preventDefault();
      close();
    }
  };

  const requestEnd = () => {
    setOpen(false);
    setConfirmEnd(true);
    refocus("meeting-end-yes");
  };

  const finish = () => {
    if (end.isPending) return;
    end.mutate(undefined, {
      onSuccess: () => {
        setConfirmEnd(false);
        feedback.announce("La réunion est terminée : place au compte rendu et au tri des tâches.");
        refocus("meeting-title");
      },
      onError: feedback.fail,
    });
  };

  const toggleMode = () => {
    if (mode.isPending) return;
    feedback.clear();
    const wanted = !meeting;
    mode.mutate(wanted, {
      onSuccess: () => {
        setConfirmMode(false);
        feedback.announce(
          wanted
            ? "Le mode réunion est activé : l'ordre du jour et le compte rendu reviennent."
            : "Le mode réunion est désactivé. Rien n'est supprimé : le réactiver retrouve l'ordre du jour et le compte rendu.",
        );
        refocus("meeting-organisation");
      },
      onError: (err) => {
        setConfirmMode(false);
        feedback.fail(err);
        refocus("meeting-organisation");
      },
    });
  };

  const requestMode = () => {
    setOpen(false);
    if (meeting && e.meeting_data) {
      setConfirmMode(true);
      return;
    }
    toggleMode();
  };

  const google = () => {
    if (resend.isPending) return;
    setOpen(false);
    feedback.clear();
    resend.mutate(undefined, {
      onSuccess: () => {
        feedback.announce("L'événement a été renvoyé vers Google Agenda.");
        refocus("meeting-organisation");
      },
      onError: (err) => {
        feedback.refuse(refusal(err));
        refocus("meeting-organisation");
      },
    });
  };

  const requestCancel = () => {
    setOpen(false);
    setConfirmRestore(false);
    setConfirmDelete(null);
    setChoose(false);
    setConfirmCancel(true);
  };

  const closeCancel = () => {
    setConfirmCancel(false);
    setReason("");
    refocus("meeting-organisation");
  };

  const requestRestore = () => {
    setOpen(false);
    setConfirmCancel(false);
    setConfirmDelete(null);
    setChoose(false);
    setConfirmRestore(true);
  };

  const requestDeletion = (scope: Scope) => {
    setOpen(false);
    setConfirmCancel(false);
    setConfirmRestore(false);
    setChoose(false);
    setConfirmDelete(scope);
  };

  const confirmDeletion = (scope: Scope) => {
    if (remove.isPending) return;
    feedback.clear();
    remove.mutate(
      { scope, hubId: m.next_edition?.hub_id },
      {
        onSuccess: () => void navigate("/agenda", { state: { message: scope === "all" ? "Série supprimée." : "Événement supprimé." } }),
        onError: (err) => {
          setConfirmDelete(null);
          feedback.refuse(refusal(err));
          refocus("meeting-organisation");
        },
      },
    );
  };

  const filingAction = <V,>(
    mutation: { isPending: boolean; mutate: (v: V, o: { onSuccess: () => void; onError: (err: unknown) => void }) => void },
    value: V,
    says: string,
  ) => {
    if (mutation.isPending) return;
    setOpen(false);
    feedback.clear();
    mutation.mutate(value, {
      onSuccess: () => {
        feedback.announce(says);
        refocus("meeting-organisation");
      },
      onError: (err) => {
        feedback.refuse(refusal(err));
        refocus("meeting-organisation");
      },
    });
  };

  const options = [{ value: "", label: "Choisir une équipe ou une activité" }, ...(targets.data ?? []).map((p) => ({ value: String(p.id), label: p.name }))];
  const project = targets.data?.find((p) => String(p.id) === target);

  const confirmMove = () => {
    if (!project || move.isPending) return;
    feedback.clear();
    move.mutate(project.id, {
      onSuccess: () => {
        setChoose(false);
        setTarget("");
        feedback.announce(`${meeting ? "La réunion" : "L'événement"} est déplacé${meeting ? "e" : ""} vers ${project.name}.`);
        refocus("meeting-organisation");
      },
      onError: (err) => {
        feedback.refuse(refusal(err));
        refocus("meeting-organisation");
      },
    });
  };

  const occupiedCancellation = cancel.isPending || restore.isPending;

  const deletionEntries: [Scope, string][] = e.in_series
    ? [
        ["this", "Supprimer cet événement"],
        ["following", "Supprimer celui-ci et les suivants"],
        ["all", "Supprimer toute la série"],
      ]
    : [["this", "Supprimer l'événement"]];

  return (
    <div className="relative flex flex-col items-end gap-2" data-testid="meeting-organisation">
      {(availableMenu || startAvailable || finishAvailable) && (
        <div className="flex flex-wrap items-center justify-end gap-2">
          {startAvailable && (
            <button
              type="button"
              data-focus="meeting-start-primary"
              data-testid="meeting-start-primary"
              aria-disabled={start.isPending || undefined}
              onClick={() => {
                if (start.isPending) return;
                start.mutate(undefined, {
                  onSuccess: () => {
                    feedback.announce("La réunion a démarré.");
                    feedback.focus("meeting-end-primary");
                  },
                  onError: feedback.fail,
                });
              }}
              className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-bold text-white hover:bg-encre-douce aria-disabled:cursor-wait aria-disabled:opacity-70 ${focus}`}
            >
              {start.isPending ? "Démarrage…" : "Démarrer la réunion"}
            </button>
          )}
          {finishAvailable && (
            <button
              type="button"
              data-focus="meeting-end-primary"
              data-testid="meeting-end-primary"
              onClick={requestEnd}
              className={`inline-flex min-h-11 items-center rounded-full border-2 border-prune bg-white px-4 text-sm font-bold text-prune hover:bg-survol-liste ${focus}`}
            >
              Terminer la réunion
            </button>
          )}
          {availableMenu && (
            <div className="relative">
              <button
                ref={trigger}
                type="button"
                data-focus="meeting-organisation"
                aria-haspopup="menu"
                aria-expanded={open}
                aria-controls={open ? idMenu : undefined}
                aria-label="Organisation et rangement"
                title="Organisation et rangement"
                onClick={() => {
                  setConfirmEnd(false);
                  setConfirmMode(false);
                  setConfirmCancel(false);
                  setConfirmRestore(false);
                  setConfirmPutBack(false);
                  setConfirmDelete(null);
                  setChoose(false);
                  setTarget("");
                  setReason("");
                  setOpen((o) => !o);
                }}
                className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-encre-douce hover:bg-survol-liste ${focus}`}
                data-testid="meeting-organisation-trigger"
              >
                <span aria-hidden="true" className="text-xl leading-none tracking-tight">
                  ···
                </span>
              </button>
              {open && (
                <div
                  ref={list}
                  id={idMenu}
                  role="menu"
                  aria-label="Organisation et rangement"
                  onKeyDown={onKey}
                  className="absolute right-0 top-full z-20 mt-1 w-72 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg"
                >
                  {orgAvailable && (
                    <div role="group" aria-labelledby={idOrg} data-testid="meeting-menu-organisation">
                      <p id={idOrg} className={titleSectionClass}>
                        Organisation
                      </p>
                      {editAvailable && (
                        <Link to={`/events/${m.id}/edit`} role="menuitem" className={item} data-testid="meeting-edit" onClick={() => setOpen(false)}>
                          Modifier
                        </Link>
                      )}
                      {modeAvailable && (
                        <button
                          type="button"
                          role="menuitem"
                          data-focus="meeting-mode"
                          aria-disabled={mode.isPending || undefined}
                          onClick={requestMode}
                          className={item}
                          data-testid="meeting-mode-toggle"
                        >
                          {meeting ? "Désactiver le mode réunion" : "Activer le mode réunion"}
                        </button>
                      )}
                      {googleAvailable && (
                        <button type="button" role="menuitem" aria-disabled={resend.isPending || undefined} onClick={google} className={item} data-testid="event-google-resync">
                          {resend.isPending ? "Envoi vers Google…" : "Renvoyer vers Google Agenda"}
                        </button>
                      )}
                      {putBackAvailable && (
                        <button
                          type="button"
                          role="menuitem"
                          data-focus="meeting-reset"
                          onClick={() => {
                            setOpen(false);
                            setConfirmCancel(false);
                            setConfirmRestore(false);
                            setConfirmDelete(null);
                            setChoose(false);
                            setConfirmPutBack(true);
                          }}
                          className={item}
                          data-testid="meeting-reset"
                        >
                          {m.status === "running" ? "Annuler le démarrage…" : "Cette réunion n'a pas eu lieu…"}
                        </button>
                      )}
                      {cancelAvailable && (
                        <button type="button" role="menuitem" data-focus="event-cancel-open" onClick={requestCancel} className={item} data-testid="event-cancel-open">
                          Annuler l'événement…
                        </button>
                      )}
                      {restoreAvailable && (
                        <button type="button" role="menuitem" data-focus="event-reinstate" onClick={requestRestore} className={item} data-testid="event-reinstate">
                          Rétablir l'événement
                        </button>
                      )}
                      {deleteAvailable &&
                        deletionEntries.map(([scope, label]) => (
                          <button
                            key={scope}
                            type="button"
                            role="menuitem"
                            data-focus={`meeting-delete-${scope}`}
                            onClick={() => requestDeletion(scope)}
                            className={itemDanger}
                            data-testid={`meeting-delete-${scope}`}
                          >
                            {label}
                          </button>
                        ))}
                    </div>
                  )}
                  {availableRank && (
                    <div role="group" aria-labelledby={rankId} data-testid="meeting-menu-rangement">
                      <p id={rankId} className={titleSectionClass}>
                        Rangement
                      </p>
                      {e.can_move && (
                        <button
                          type="button"
                          role="menuitem"
                          data-focus="meeting-move"
                          onClick={() => {
                            setOpen(false);
                            setChoose(true);
                            setTarget("");
                          }}
                          className={item}
                          data-testid="meeting-move"
                        >
                          Déplacer vers une autre équipe ou activité…
                        </button>
                      )}
                      {e.can_archive && (
                        <button
                          type="button"
                          role="menuitem"
                          data-focus="meeting-archive"
                          aria-disabled={archive.isPending || undefined}
                          onClick={() =>
                            filingAction(
                              archive,
                              !e.archived,
                              e.archived
                                ? `${meeting ? "La réunion" : "L'événement"} est désarchivé${meeting ? "e" : ""}.`
                                : `${meeting ? "La réunion" : "L'événement"} est archivé${meeting ? "e" : ""}.`,
                            )
                          }
                          className={item}
                          data-testid="meeting-archive"
                        >
                          {e.archived ? "Désarchiver" : "Archiver"}
                        </button>
                      )}
                    </div>
                  )}
                </div>
              )}
            </div>
          )}
        </div>
      )}

      {/* Confirmations float under « ··· » like the menu: in the header's narrow column they squeezed the title to a
          letter-wide strip on a phone. */}
      <div className="absolute right-0 top-full z-20 mt-2 flex w-[min(30rem,calc(100vw-2rem))] flex-col items-stretch gap-2 empty:hidden [&>*]:max-w-none [&>*]:bg-white [&>*]:shadow-lg">
      {confirmEnd && (
        <div
          role="group"
          aria-labelledby="meeting-end-q"
          className="w-full max-w-md rounded-xl bg-fond-vide px-4 py-3 text-left"
          data-testid="meeting-end-confirm"
          onKeyDown={(ev) => {
            if (ev.key === "Escape") {
              ev.preventDefault();
              setConfirmEnd(false);
              refocus("meeting-end-primary");
            }
          }}
        >
          <p id="meeting-end-q" className="m-0 font-bold text-encre">
            Terminer la réunion ?
          </p>
          <p className="m-0 mt-1 text-sm text-encre-douce">La page repasse en mode normal : place au compte rendu et au tri des tâches. Les notes et les tâches restent telles quelles.</p>
          <div className="mt-3 flex flex-wrap gap-2">
            <button type="button" data-focus="meeting-end-yes" aria-disabled={end.isPending || undefined} onClick={finish} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
              {end.isPending ? "Fin en cours…" : "Oui, terminer"}
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirmEnd(false);
                refocus("meeting-end-primary");
              }}
              className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}
            >
              Annuler
            </button>
          </div>
        </div>
      )}

      {confirmMode && meeting && (
        <ConfirmationOnline
          text="Désactiver le mode réunion ? L'ordre du jour, le transcript et le compte rendu seront masqués. Rien n'est supprimé : réactiver le mode réunion les retrouve."
          label="Oui, désactiver le mode réunion"
          backLabel="Non, rester en mode réunion"
          namedByQuestion
          sending={mode.isPending}
          onConfirm={toggleMode}
          onCancel={() => {
            setConfirmMode(false);
            refocus("meeting-organisation");
          }}
          testId="meeting-mode-confirm"
        />
      )}

      {confirmCancel && cancelAvailable && (
        <form
          id={`${cancelId}-annuler`}
          aria-labelledby={`${cancelId}-annuler-titre`}
          className="w-full max-w-md rounded-xl border border-encre/10 bg-fond-vide/80 p-4 text-left"
          data-testid="event-cancel-form"
          onKeyDown={(k) => {
            if (k.key === "Escape") {
              k.preventDefault();
              closeCancel();
            }
          }}
          onSubmit={(s) => {
            s.preventDefault();
            if (occupiedCancellation) return;
            feedback.clear();
            cancel.mutate(reason, {
              onSuccess: () => {
                setConfirmCancel(false);
                setReason("");
                feedback.announce("L'événement est annulé. Les participants et les organisateurs sont prévenus.");
                refocus("meeting-organisation");
              },
              onError: feedback.fail,
            });
          }}
        >
          <h3 id={`${cancelId}-annuler-titre`} className="m-0 text-base font-extrabold text-encre">
            Annuler cet événement ?
          </h3>
          <p className="m-0 mt-1 text-sm text-encre-douce">
            L'événement reste au calendrier, barré. Les rappels se taisent, les participants et les organisateurs sont prévenus. On peut le rétablir à tout moment.
          </p>
          <label className="mt-3 flex flex-col gap-1">
            <span className="text-sm font-bold text-encre">Motif (facultatif)</span>
            <input
              ref={reasonField}
              value={reason}
              onChange={(c) => setReason(c.target.value)}
              maxLength={200}
              autoComplete="off"
              placeholder="Reporté, trop peu d'inscrits, météo…"
              className={fieldClass}
              data-testid="event-cancel-reason"
            />
          </label>
          <div className="mt-3 flex flex-wrap gap-2">
            <button type="submit" aria-disabled={occupiedCancellation || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`} data-testid="event-cancel-confirm">
              {cancel.isPending ? "Annulation…" : "Oui, annuler l'événement"}
            </button>
            <button type="button" onClick={closeCancel} className={`${buttonClass} border border-encre/20 text-encre`}>
              Non, le garder
            </button>
          </div>
        </form>
      )}

      {confirmRestore && restoreAvailable && (
        <ConfirmationOnline
          text="Rétablir cet événement ? Les rappels repartiront."
          label="Rétablir l'événement"
          namedByQuestion
          sending={restore.isPending}
          testId="event-reinstate-confirm"
          onConfirm={() => {
            feedback.clear();
            restore.mutate(undefined, {
              onSuccess: () => {
                setConfirmRestore(false);
                feedback.announce("L'événement est rétabli. Les rappels repartent.");
                refocus("meeting-organisation");
              },
              onError: feedback.fail,
            });
          }}
          backLabel="Ne pas rétablir"
          onCancel={() => {
            setConfirmRestore(false);
            refocus("meeting-organisation");
          }}
        />
      )}

      {confirmPutBack && putBackAvailable && (
        <ConfirmationOnline
          text="Remettre la réunion à venir ? Le compte rendu, les notes et les tâches restent."
          label="Remettre à venir"
          namedByQuestion
          sending={putBack.isPending}
          testId="meeting-reset-confirm"
          onConfirm={() => {
            feedback.clear();
            putBack.mutate(undefined, {
              onSuccess: () => {
                setConfirmPutBack(false);
                feedback.announce("La réunion est de nouveau à venir.");
                refocus("meeting-organisation");
              },
              onError: feedback.fail,
            });
          }}
          backLabel="Ne rien changer"
          onCancel={() => {
            setConfirmPutBack(false);
            refocus("meeting-organisation");
          }}
        />
      )}

      {confirmDelete && deleteAvailable && (
        <ConfirmationOnline
          text={confirmDelete === "all" ? "Supprimer toute la série ?" : "Supprimer cet événement ?"}
          label="Oui, supprimer"
          backLabel="Annuler"
          namedByQuestion
          danger
          sending={remove.isPending}
          onConfirm={() => confirmDeletion(confirmDelete)}
          onCancel={() => {
            setConfirmDelete(null);
            refocus("meeting-organisation");
          }}
          testId="meeting-delete-confirm"
        />
      )}

      {e.can_move && choose && (
        <div className="flex w-full max-w-md flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/80 p-3 text-left" data-testid="meeting-move-panel">
          {targets.isPending ? (
            <p role="status" className="m-0 text-sm text-texte-discret">
              Chargement des destinations…
            </p>
          ) : targets.error ? (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              Impossible de charger les destinations. Réessaie dans un instant.
            </p>
          ) : (targets.data ?? []).length === 0 ? (
            <p role="status" className="m-0 text-sm text-texte-discret" data-testid="meeting-move-empty">
              Aucune autre équipe ni activité ne peut accueillir {name} : il faut y écrire et y avoir un Calendrier.
            </p>
          ) : (
            <div data-focus="meeting-move-field">
              <SearchableList label="Destination" visibleLabel="text-sm font-bold text-encre" options={options} value={target} onChoose={setTarget} testId="meeting-move-project" />
            </div>
          )}
          {project && (
            <ConfirmationOnline
              text={`Déplacer ${name} vers « ${project.name} » ?`}
              label="Oui, déplacer"
              backLabel="Annuler"
              namedByQuestion
              sending={move.isPending}
              onConfirm={confirmMove}
              onCancel={() => {
                setChoose(false);
                setTarget("");
                refocus("meeting-organisation");
              }}
              testId="meeting-move-confirm"
            />
          )}
          {!project && (
            <button
              type="button"
              onClick={() => {
                setChoose(false);
                setTarget("");
                refocus("meeting-organisation");
              }}
              className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}
            >
              Annuler
            </button>
          )}
        </div>
      )}
      </div>
    </div>
  );
}
