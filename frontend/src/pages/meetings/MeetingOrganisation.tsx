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
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton, focus as focusRing } from "../academy/CadreAcademy";
import { refusal, useRefocus, type Feedback } from "./Common";

// Single « ··· » overflow on the meeting header: Organisation (edit, meeting
// mode, Google, cancel / reinstate, delete) and Rangement (move, archive).
// Start (before) and End (while it runs) are the primary beside ···, in the
// header, as in v1: an organizer finds them without scrolling to the agenda. Delete is organizers and creator only
// (`event.can_delete`).

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const item = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre no-underline hover:bg-survol-liste ${focus}`;
const itemDanger = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-alerte no-underline hover:bg-tuile-rose ${focus}`;
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focusRing}`;
const sectionTitre = "m-0 px-3 pb-1 pt-2 text-xs font-bold text-texte-discret";

type Scope = "this" | "following" | "all";

export function aDesGestesOrganisation(m: MeetingPage) {
  const e = m.event;
  const mode = Boolean(e.can_toggle_meeting_mode) && m.status !== "running";
  const google = Boolean(e.can_resync_google);
  return mode || google || m.can_write || Boolean(m.can_reset_meeting) || e.can_cancel || e.can_reinstate || Boolean(e.can_delete);
}

export function aDesGestesDeRangement(e: MeetingEvent) {
  return Boolean(e.can_move || e.can_archive);
}

export function MeetingOrganisation({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const e = m.event;
  const start = useStartMeeting(m.id);
  const end = useEndMeeting(m.id);
  const mode = useMeetingMode(m.id);
  const renvoyer = useResyncGoogle(m.id);
  const annuler = useCancelEvent(m.id);
  const retablir = useReinstateEvent(m.id);
  const remettre = useResetMeeting(m.id);
  const supprimer = useDeleteMeeting(m.id);
  const deplacer = useMoveMeeting(m.id);
  const archiver = useArchiveMeeting(m.id);
  const navigate = useNavigate();
  const refocus = useRefocus();
  const [ouvert, setOuvert] = useState(false);
  const [confirmFin, setConfirmFin] = useState(false);
  const [confirmMode, setConfirmMode] = useState(false);
  const [confirmAnnuler, setConfirmAnnuler] = useState(false);
  const [confirmRetablir, setConfirmRetablir] = useState(false);
  const [confirmRemettre, setConfirmRemettre] = useState(false);
  const [confirmSupprimer, setConfirmSupprimer] = useState<Scope | null>(null);
  const [choisir, setChoisir] = useState(false);
  const [cible, setCible] = useState("");
  const [motif, setMotif] = useState("");
  const cibles = useMoveTargets(m.id, choisir);
  const champMotif = useRef<HTMLInputElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const liste = useRef<HTMLDivElement>(null);
  const idMenu = useId();
  const idAnnuler = useId();
  const idOrg = useId();
  const idRang = useId();

  const orgDispo = aDesGestesOrganisation(m);
  const rangDispo = aDesGestesDeRangement(e);
  const menuDispo = orgDispo || rangDispo;
  const demarrerDispo = m.can_organize && m.meeting_mode && !m.cancelled && m.status === "upcoming";
  const terminerDispo = m.can_organize && m.meeting_mode && !m.cancelled && m.status === "running";
  const modeDispo = Boolean(e.can_toggle_meeting_mode) && m.status !== "running";
  const googleDispo = Boolean(e.can_resync_google);
  const modifierDispo = m.can_write;
  const annulerDispo = Boolean(e.can_cancel);
  const retablirDispo = Boolean(e.can_reinstate);
  const remettreDispo = Boolean(m.can_reset_meeting);
  const supprimerDispo = Boolean(e.can_delete);
  const reunion = m.meeting_mode;
  const nom = reunion ? "la réunion" : "l'événement";

  useEffect(() => {
    if (!ouvert) return;
    const dehors = (ev: MouseEvent) => {
      const cibleNode = ev.target as Node;
      if (!liste.current?.contains(cibleNode) && !declencheur.current?.contains(cibleNode)) setOuvert(false);
    };
    document.addEventListener("mousedown", dehors);
    return () => document.removeEventListener("mousedown", dehors);
  }, [ouvert]);

  useEffect(() => {
    if (!ouvert) return;
    const premier = liste.current?.querySelector<HTMLElement>('[role="menuitem"]');
    premier?.focus();
  }, [ouvert]);

  useEffect(() => {
    if (confirmAnnuler) champMotif.current?.focus();
  }, [confirmAnnuler]);

  if (!menuDispo && !demarrerDispo && !terminerDispo && !confirmFin && !confirmMode && !confirmAnnuler && !confirmRetablir && !confirmRemettre && !confirmSupprimer && !choisir) return null;

  const fermer = () => {
    setOuvert(false);
    declencheur.current?.focus();
  };

  const items = () => [...(liste.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  const surTouche = (ev: KeyboardEvent<HTMLDivElement>) => {
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const aller = (j: number) => {
      ev.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (ev.key === "ArrowDown") aller(i + 1);
    else if (ev.key === "ArrowUp") aller(i - 1);
    else if (ev.key === "Home") aller(0);
    else if (ev.key === "End") aller(l.length - 1);
    else if (ev.key === "Escape" || ev.key === "Tab") {
      ev.preventDefault();
      fermer();
    }
  };

  const demanderFin = () => {
    setOuvert(false);
    setConfirmFin(true);
    refocus("meeting-end-yes");
  };

  const terminer = () => {
    if (end.isPending) return;
    end.mutate(undefined, {
      onSuccess: () => {
        setConfirmFin(false);
        feedback.announce("La réunion est terminée : place au compte rendu et au tri des tâches.");
        refocus("meeting-title");
      },
      onError: feedback.fail,
    });
  };

  const basculerMode = () => {
    if (mode.isPending) return;
    feedback.clear();
    const voulu = !reunion;
    mode.mutate(voulu, {
      onSuccess: () => {
        setConfirmMode(false);
        feedback.announce(
          voulu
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

  const demanderMode = () => {
    setOuvert(false);
    if (reunion && e.meeting_data) {
      setConfirmMode(true);
      return;
    }
    basculerMode();
  };

  const google = () => {
    if (renvoyer.isPending) return;
    setOuvert(false);
    feedback.clear();
    renvoyer.mutate(undefined, {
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

  const demanderAnnuler = () => {
    setOuvert(false);
    setConfirmRetablir(false);
    setConfirmSupprimer(null);
    setChoisir(false);
    setConfirmAnnuler(true);
  };

  const fermerAnnuler = () => {
    setConfirmAnnuler(false);
    setMotif("");
    refocus("meeting-organisation");
  };

  const demanderRetablir = () => {
    setOuvert(false);
    setConfirmAnnuler(false);
    setConfirmSupprimer(null);
    setChoisir(false);
    setConfirmRetablir(true);
  };

  const demanderSuppression = (scope: Scope) => {
    setOuvert(false);
    setConfirmAnnuler(false);
    setConfirmRetablir(false);
    setChoisir(false);
    setConfirmSupprimer(scope);
  };

  const confirmerSuppression = (scope: Scope) => {
    if (supprimer.isPending) return;
    feedback.clear();
    supprimer.mutate(
      { scope, hubId: m.next_edition?.hub_id },
      {
        onSuccess: () => void navigate("/agenda", { state: { message: scope === "all" ? "Série supprimée." : "Événement supprimé." } }),
        onError: (err) => {
          setConfirmSupprimer(null);
          feedback.refuse(refusal(err));
          refocus("meeting-organisation");
        },
      },
    );
  };

  const gesteRangement = <V,>(
    mutation: { isPending: boolean; mutate: (v: V, o: { onSuccess: () => void; onError: (err: unknown) => void }) => void },
    valeur: V,
    dit: string,
  ) => {
    if (mutation.isPending) return;
    setOuvert(false);
    feedback.clear();
    mutation.mutate(valeur, {
      onSuccess: () => {
        feedback.announce(dit);
        refocus("meeting-organisation");
      },
      onError: (err) => {
        feedback.refuse(refusal(err));
        refocus("meeting-organisation");
      },
    });
  };

  const options = [{ valeur: "", libelle: "Choisir un projet" }, ...(cibles.data ?? []).map((p) => ({ valeur: String(p.id), libelle: p.name }))];
  const projet = cibles.data?.find((p) => String(p.id) === cible);

  const confirmerDeplacement = () => {
    if (!projet || deplacer.isPending) return;
    feedback.clear();
    deplacer.mutate(projet.id, {
      onSuccess: () => {
        setChoisir(false);
        setCible("");
        feedback.announce(`${reunion ? "La réunion" : "L'événement"} est déplacé${reunion ? "e" : ""} vers ${projet.name}.`);
        refocus("meeting-organisation");
      },
      onError: (err) => {
        feedback.refuse(refusal(err));
        refocus("meeting-organisation");
      },
    });
  };

  const occupeAnnulation = annuler.isPending || retablir.isPending;

  const entreesSuppression: [Scope, string][] = e.in_series
    ? [
        ["this", "Supprimer cet événement"],
        ["following", "Supprimer celui-ci et les suivants"],
        ["all", "Supprimer toute la série"],
      ]
    : [["this", "Supprimer l'événement"]];

  return (
    <div className="relative flex flex-col items-end gap-2" data-testid="meeting-organisation">
      {(menuDispo || demarrerDispo || terminerDispo) && (
        <div className="flex flex-wrap items-center justify-end gap-2">
          {demarrerDispo && (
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
          {terminerDispo && (
            <button
              type="button"
              data-focus="meeting-end-primary"
              data-testid="meeting-end-primary"
              onClick={demanderFin}
              className={`inline-flex min-h-11 items-center rounded-full border-2 border-prune bg-white px-4 text-sm font-bold text-prune hover:bg-survol-liste ${focus}`}
            >
              Terminer la réunion
            </button>
          )}
          {menuDispo && (
            <div className="relative">
              <button
                ref={declencheur}
                type="button"
                data-focus="meeting-organisation"
                aria-haspopup="menu"
                aria-expanded={ouvert}
                aria-controls={ouvert ? idMenu : undefined}
                aria-label="Organisation et rangement"
                title="Organisation et rangement"
                onClick={() => {
                  setConfirmFin(false);
                  setConfirmMode(false);
                  setConfirmAnnuler(false);
                  setConfirmRetablir(false);
                  setConfirmRemettre(false);
                  setConfirmSupprimer(null);
                  setChoisir(false);
                  setCible("");
                  setMotif("");
                  setOuvert((o) => !o);
                }}
                className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-encre-douce hover:bg-survol-liste ${focus}`}
                data-testid="meeting-organisation-trigger"
              >
                <span aria-hidden="true" className="text-xl leading-none tracking-tight">
                  ···
                </span>
              </button>
              {ouvert && (
                <div
                  ref={liste}
                  id={idMenu}
                  role="menu"
                  aria-label="Organisation et rangement"
                  onKeyDown={surTouche}
                  className="absolute right-0 top-full z-20 mt-1 w-72 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg"
                >
                  {orgDispo && (
                    <div role="group" aria-labelledby={idOrg} data-testid="meeting-menu-organisation">
                      <p id={idOrg} className={sectionTitre}>
                        Organisation
                      </p>
                      {modifierDispo && (
                        <Link to={`/events/${m.id}/edit`} role="menuitem" className={item} data-testid="meeting-edit" onClick={() => setOuvert(false)}>
                          Modifier
                        </Link>
                      )}
                      {modeDispo && (
                        <button
                          type="button"
                          role="menuitem"
                          data-focus="meeting-mode"
                          aria-disabled={mode.isPending || undefined}
                          onClick={demanderMode}
                          className={item}
                          data-testid="meeting-mode-toggle"
                        >
                          {reunion ? "Désactiver le mode réunion" : "Activer le mode réunion"}
                        </button>
                      )}
                      {googleDispo && (
                        <button type="button" role="menuitem" aria-disabled={renvoyer.isPending || undefined} onClick={google} className={item} data-testid="event-google-resync">
                          {renvoyer.isPending ? "Envoi vers Google…" : "Renvoyer vers Google Agenda"}
                        </button>
                      )}
                      {remettreDispo && (
                        <button
                          type="button"
                          role="menuitem"
                          data-focus="meeting-reset"
                          onClick={() => {
                            setOuvert(false);
                            setConfirmAnnuler(false);
                            setConfirmRetablir(false);
                            setConfirmSupprimer(null);
                            setChoisir(false);
                            setConfirmRemettre(true);
                          }}
                          className={item}
                          data-testid="meeting-reset"
                        >
                          {m.status === "running" ? "Annuler le démarrage…" : "Cette réunion n'a pas eu lieu…"}
                        </button>
                      )}
                      {annulerDispo && (
                        <button type="button" role="menuitem" data-focus="event-cancel-open" onClick={demanderAnnuler} className={item} data-testid="event-cancel-open">
                          Annuler l'événement…
                        </button>
                      )}
                      {retablirDispo && (
                        <button type="button" role="menuitem" data-focus="event-reinstate" onClick={demanderRetablir} className={item} data-testid="event-reinstate">
                          Rétablir l'événement
                        </button>
                      )}
                      {supprimerDispo &&
                        entreesSuppression.map(([scope, libelle]) => (
                          <button
                            key={scope}
                            type="button"
                            role="menuitem"
                            data-focus={`meeting-delete-${scope}`}
                            onClick={() => demanderSuppression(scope)}
                            className={itemDanger}
                            data-testid={`meeting-delete-${scope}`}
                          >
                            {libelle}
                          </button>
                        ))}
                    </div>
                  )}
                  {rangDispo && (
                    <div role="group" aria-labelledby={idRang} data-testid="meeting-menu-rangement">
                      <p id={idRang} className={sectionTitre}>
                        Rangement
                      </p>
                      {e.can_move && (
                        <button
                          type="button"
                          role="menuitem"
                          data-focus="meeting-move"
                          onClick={() => {
                            setOuvert(false);
                            setChoisir(true);
                            setCible("");
                          }}
                          className={item}
                          data-testid="meeting-move"
                        >
                          Déplacer vers un autre projet…
                        </button>
                      )}
                      {e.can_archive && (
                        <button
                          type="button"
                          role="menuitem"
                          data-focus="meeting-archive"
                          aria-disabled={archiver.isPending || undefined}
                          onClick={() =>
                            gesteRangement(
                              archiver,
                              !e.archived,
                              e.archived
                                ? `${reunion ? "La réunion" : "L'événement"} est désarchivé${reunion ? "e" : ""}.`
                                : `${reunion ? "La réunion" : "L'événement"} est archivé${reunion ? "e" : ""}.`,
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
      {confirmFin && (
        <div
          role="group"
          aria-labelledby="meeting-end-q"
          className="w-full max-w-md rounded-xl bg-fond-vide px-4 py-3 text-left"
          data-testid="meeting-end-confirm"
          onKeyDown={(ev) => {
            if (ev.key === "Escape") {
              ev.preventDefault();
              setConfirmFin(false);
              refocus("meeting-end-primary");
            }
          }}
        >
          <p id="meeting-end-q" className="m-0 font-bold text-encre">
            Terminer la réunion ?
          </p>
          <p className="m-0 mt-1 text-sm text-encre-douce">La page repasse en mode normal : place au compte rendu et au tri des tâches. Les notes et les tâches restent telles quelles.</p>
          <div className="mt-3 flex flex-wrap gap-2">
            <button type="button" data-focus="meeting-end-yes" aria-disabled={end.isPending || undefined} onClick={terminer} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
              {end.isPending ? "Fin en cours…" : "Oui, terminer"}
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirmFin(false);
                refocus("meeting-end-primary");
              }}
              className={`${bouton} border border-encre/14 bg-white text-encre-douce`}
            >
              Annuler
            </button>
          </div>
        </div>
      )}

      {confirmMode && reunion && (
        <ConfirmationEnLigne
          texte="Désactiver le mode réunion ? L'ordre du jour, le transcript et le compte rendu seront masqués. Rien n'est supprimé : réactiver le mode réunion les retrouve."
          libelle="Oui, désactiver le mode réunion"
          libelleRetour="Non, rester en mode réunion"
          nommeeParLaQuestion
          envoi={mode.isPending}
          onConfirmer={basculerMode}
          onAnnuler={() => {
            setConfirmMode(false);
            refocus("meeting-organisation");
          }}
          testId="meeting-mode-confirm"
        />
      )}

      {confirmAnnuler && annulerDispo && (
        <form
          id={`${idAnnuler}-annuler`}
          aria-labelledby={`${idAnnuler}-annuler-titre`}
          className="w-full max-w-md rounded-xl border border-encre/10 bg-fond-vide/80 p-4 text-left"
          data-testid="event-cancel-form"
          onKeyDown={(k) => {
            if (k.key === "Escape") {
              k.preventDefault();
              fermerAnnuler();
            }
          }}
          onSubmit={(s) => {
            s.preventDefault();
            if (occupeAnnulation) return;
            feedback.clear();
            annuler.mutate(motif, {
              onSuccess: () => {
                setConfirmAnnuler(false);
                setMotif("");
                feedback.announce("L'événement est annulé. Les participants et les organisateurs sont prévenus.");
                refocus("meeting-organisation");
              },
              onError: feedback.fail,
            });
          }}
        >
          <h3 id={`${idAnnuler}-annuler-titre`} className="m-0 text-base font-extrabold text-encre">
            Annuler cet événement ?
          </h3>
          <p className="m-0 mt-1 text-sm text-encre-douce">
            L'événement reste au calendrier, barré. Les rappels se taisent, les participants et les organisateurs sont prévenus. On peut le rétablir à tout moment.
          </p>
          <label className="mt-3 flex flex-col gap-1">
            <span className="text-sm font-bold text-encre">Motif (facultatif)</span>
            <input
              ref={champMotif}
              value={motif}
              onChange={(c) => setMotif(c.target.value)}
              maxLength={200}
              autoComplete="off"
              placeholder="Reporté, trop peu d'inscrits, météo…"
              className={champ}
              data-testid="event-cancel-reason"
            />
          </label>
          <div className="mt-3 flex flex-wrap gap-2">
            <button type="submit" aria-disabled={occupeAnnulation || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`} data-testid="event-cancel-confirm">
              {annuler.isPending ? "Annulation…" : "Oui, annuler l'événement"}
            </button>
            <button type="button" onClick={fermerAnnuler} className={`${bouton} border border-encre/20 text-encre`}>
              Non, le garder
            </button>
          </div>
        </form>
      )}

      {confirmRetablir && retablirDispo && (
        <ConfirmationEnLigne
          texte="Rétablir cet événement ? Les rappels repartiront."
          libelle="Rétablir l'événement"
          nommeeParLaQuestion
          envoi={retablir.isPending}
          testId="event-reinstate-confirm"
          onConfirmer={() => {
            feedback.clear();
            retablir.mutate(undefined, {
              onSuccess: () => {
                setConfirmRetablir(false);
                feedback.announce("L'événement est rétabli. Les rappels repartent.");
                refocus("meeting-organisation");
              },
              onError: feedback.fail,
            });
          }}
          libelleRetour="Ne pas rétablir"
          onAnnuler={() => {
            setConfirmRetablir(false);
            refocus("meeting-organisation");
          }}
        />
      )}

      {confirmRemettre && remettreDispo && (
        <ConfirmationEnLigne
          texte="Remettre la réunion à venir ? Le compte rendu, les notes et les tâches restent."
          libelle="Remettre à venir"
          nommeeParLaQuestion
          envoi={remettre.isPending}
          testId="meeting-reset-confirm"
          onConfirmer={() => {
            feedback.clear();
            remettre.mutate(undefined, {
              onSuccess: () => {
                setConfirmRemettre(false);
                feedback.announce("La réunion est de nouveau à venir.");
                refocus("meeting-organisation");
              },
              onError: feedback.fail,
            });
          }}
          libelleRetour="Ne rien changer"
          onAnnuler={() => {
            setConfirmRemettre(false);
            refocus("meeting-organisation");
          }}
        />
      )}

      {confirmSupprimer && supprimerDispo && (
        <ConfirmationEnLigne
          texte={confirmSupprimer === "all" ? "Supprimer toute la série ?" : "Supprimer cet événement ?"}
          libelle="Oui, supprimer"
          libelleRetour="Annuler"
          nommeeParLaQuestion
          danger
          envoi={supprimer.isPending}
          onConfirmer={() => confirmerSuppression(confirmSupprimer)}
          onAnnuler={() => {
            setConfirmSupprimer(null);
            refocus("meeting-organisation");
          }}
          testId="meeting-delete-confirm"
        />
      )}

      {e.can_move && choisir && (
        <div className="flex w-full max-w-md flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/80 p-3 text-left" data-testid="meeting-move-panel">
          {cibles.isPending ? (
            <p role="status" className="m-0 text-sm text-texte-discret">
              Chargement des projets…
            </p>
          ) : cibles.error ? (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              Impossible de charger les projets. Réessaie dans un instant.
            </p>
          ) : (cibles.data ?? []).length === 0 ? (
            <p role="status" className="m-0 text-sm text-texte-discret" data-testid="meeting-move-empty">
              Aucun autre projet ne peut accueillir {nom} : il faut y écrire et y avoir un Calendrier.
            </p>
          ) : (
            <div data-focus="meeting-move-field">
              <ListeCherchable etiquette="Projet de destination" etiquetteVisible="text-sm font-bold text-encre" options={options} valeur={cible} onChoisir={setCible} testId="meeting-move-project" />
            </div>
          )}
          {projet && (
            <ConfirmationEnLigne
              texte={`Déplacer ${nom} vers « ${projet.name} » ?`}
              libelle="Oui, déplacer"
              libelleRetour="Annuler"
              nommeeParLaQuestion
              envoi={deplacer.isPending}
              onConfirmer={confirmerDeplacement}
              onAnnuler={() => {
                setChoisir(false);
                setCible("");
                refocus("meeting-organisation");
              }}
              testId="meeting-move-confirm"
            />
          )}
          {!projet && (
            <button
              type="button"
              onClick={() => {
                setChoisir(false);
                setCible("");
                refocus("meeting-organisation");
              }}
              className={`${bouton} border border-encre/14 bg-white text-encre-douce`}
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
