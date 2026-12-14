import { useState } from "react";
import { useArchiveMeeting, useCloseComments, useMoveMeeting, useMoveTargets, useSpotlightMeeting, type MeetingEvent, type MeetingPage } from "../../api/meetings";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton } from "../academy/CadreAcademy";
import { refusal, useRefocus, type Feedback } from "./Common";

// The rest of the v1 event menu (`shared/_recording_management`): « Déplacer
// vers… » another project (a list one searches, the projects where the person
// writes), « Archiver » and « Désarchiver », « Mettre en avant » on the project's
// page (and take it back), « Clore les commentaires » (and reopen them), and the
// line saying who was notified. There is no « Copier » here: the v1 offers none
// for an event (`Recording#copyable?` is only true for a message, a document and
// a card).

const neutre = `${bouton} border border-encre/14 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-60`;

export function aDesGestesDeRangement(e: MeetingEvent) {
  return Boolean(e.can_move || e.can_archive || e.can_spotlight || e.can_unspotlight || e.can_close_comments);
}

// « Qui a été prévenu » informe, ce n'est pas un geste : hors de la section « Gérer ».
export function PersonnesPrevenues({ e }: { e: MeetingEvent }) {
  if (!e.notified) return null;
  return (
    <p className="m-0 text-sm text-texte-discret" data-testid="meeting-notified">
      {e.notified.length > 0 ? `Personnes prévenues : ${e.notified.join(", ")}.` : "Personne n'a été prévenu."}
    </p>
  );
}

export function MeetingRangement({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const e = m.event;
  const refocus = useRefocus();
  const deplacer = useMoveMeeting(m.id);
  const archiver = useArchiveMeeting(m.id);
  const avant = useSpotlightMeeting(m.id);
  const commentaires = useCloseComments(m.id);
  const [choisir, setChoisir] = useState(false);
  const [cible, setCible] = useState("");
  const cibles = useMoveTargets(m.id, choisir);
  const nom = m.meeting_mode ? "la réunion" : "l'événement";

  // One gesture at a time: the page is reread when it settles, and the focus
  // comes back to the control that asked (it may come back under another label).
  const geste = <V,>(mutation: { isPending: boolean; mutate: (v: V, o: { onSuccess: () => void; onError: (err: unknown) => void }) => void }, valeur: V, dit: string, focus: string) => {
    if (mutation.isPending) return;
    feedback.clear();
    mutation.mutate(valeur, {
      onSuccess: () => {
        feedback.announce(dit);
        refocus(focus);
      },
      onError: (err) => {
        feedback.refuse(refusal(err));
        refocus(focus);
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
        feedback.announce(`${m.meeting_mode ? "La réunion" : "L'événement"} est déplacé${m.meeting_mode ? "e" : ""} vers ${projet.name}.`);
        refocus("meeting-move");
      },
      onError: (err) => {
        feedback.refuse(refusal(err));
        refocus("meeting-move");
      },
    });
  };

  return (
    <div className="flex flex-col gap-3" data-testid="meeting-rangement">
      <ul className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
        {e.can_move && (
          <li>
            <button
              type="button"
              data-focus="meeting-move"
              aria-expanded={choisir}
              onClick={() => {
                setChoisir(!choisir);
                setCible("");
              }}
              className={neutre}
              data-testid="meeting-move"
            >
              Déplacer vers un autre projet…
            </button>
          </li>
        )}
        {(e.can_spotlight || e.can_unspotlight) && (
          <li>
            <button
              type="button"
              data-focus="meeting-spotlight"
              aria-disabled={avant.isPending || undefined}
              onClick={() =>
                geste(
                  avant,
                  !e.spotlighted,
                  e.spotlighted ? `${m.meeting_mode ? "La réunion" : "L'événement"} n'est plus mis${m.meeting_mode ? "e" : ""} en avant.` : `${m.meeting_mode ? "La réunion" : "L'événement"} est mis${m.meeting_mode ? "e" : ""} en avant sur la page du projet.`,
                  // Archived, the button leaves once the spotlight is taken back: the focus goes to « Désarchiver ».
                  e.archived ? "meeting-archive" : "meeting-spotlight",
                )
              }
              className={neutre}
              data-testid="meeting-spotlight"
            >
              {e.spotlighted ? "Ne plus mettre en avant" : "Mettre en avant sur la page du projet"}
            </button>
          </li>
        )}
        {e.can_close_comments && (
          <li>
            <button
              type="button"
              data-focus="meeting-close-comments"
              aria-disabled={commentaires.isPending || undefined}
              onClick={() => geste(commentaires, !m.comments_closed, m.comments_closed ? "Les commentaires sont rouverts." : "Les commentaires sont clos.", "meeting-close-comments")}
              className={neutre}
              data-testid="meeting-close-comments"
            >
              {m.comments_closed ? "Rouvrir les commentaires" : "Clore les commentaires"}
            </button>
          </li>
        )}
        {e.can_archive && (
          <li>
            <button
              type="button"
              data-focus="meeting-archive"
              aria-disabled={archiver.isPending || undefined}
              onClick={() => geste(archiver, !e.archived, e.archived ? `${m.meeting_mode ? "La réunion" : "L'événement"} est désarchivé${m.meeting_mode ? "e" : ""}.` : `${m.meeting_mode ? "La réunion" : "L'événement"} est archivé${m.meeting_mode ? "e" : ""}.`, "meeting-archive")}
              className={neutre}
              data-testid="meeting-archive"
            >
              {e.archived ? "Désarchiver" : "Archiver"}
            </button>
          </li>
        )}
      </ul>
      {e.can_move && choisir && (
        <div className="flex max-w-md flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/80 p-3" data-testid="meeting-move-panel">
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
                refocus("meeting-move");
              }}
              testId="meeting-move-confirm"
            />
          )}
        </div>
      )}
    </div>
  );
}
