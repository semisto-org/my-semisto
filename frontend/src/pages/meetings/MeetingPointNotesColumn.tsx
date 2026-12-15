import { useEffect, useRef, useState } from "react";
import { useSavePointNote, type AgendaPoint, type MeetingPage } from "../../api/meetings";
import { useAlertText } from "../../lib/announce";
import { Avatar } from "../../ui/Avatar";
import { IconButton } from "../../ui/Button";
import { EditeurDocument, type EditeurHandle } from "../messagerie/EditeurRiche";
import { refusal, titreSection, type Feedback } from "./Common";

// Right column while the meeting is running (v1 `agenda_notes/_panel`): chips
// to pin a point, shared note with autosave, follows the current agenda
// cursor unless a chip is pinned. The heading's width button asks the page to
// give this card the full row.

const DELAI = 1200;
const corps = (html: string) => (html.trim() ? html : "<p></p>");

function prenom(name: string): string {
  return name.trim().split(/\s+/)[0] ?? name;
}

export function MeetingPointNotesColumn({
  m,
  feedback,
  pin,
  onPin,
  wide = false,
  onToggleWide,
}: {
  m: MeetingPage;
  feedback: Feedback;
  pin: number | null;
  onPin: (id: number | null) => void;
  wide?: boolean;
  onToggleWide?: () => void;
}) {
  const points = m.agenda.filter((p) => p.kind === "point");
  const courant = points.find((p) => p.state === "current") ?? null;
  const affiche = (pin != null ? points.find((p) => p.id === pin) : null) ?? courant;

  // When the live cursor moves, drop a pin that no longer matches reality —
  // same idea as v1 `notes_panel_controller`.
  useEffect(() => {
    if (pin == null || !courant) return;
    if (pin !== courant.id) onPin(null);
  }, [courant?.id]); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <section aria-labelledby="meeting-point-notes" className="flex flex-col" data-testid="agenda-note-panel">
      <div className="flex items-center justify-between gap-3">
        <h2 id="meeting-point-notes" className={`${titreSection} min-w-0 uppercase tracking-[0.08em]`}>
          Notes du point
        </h2>
        {onToggleWide && (
          <IconButton
            label={wide ? "Réduire les notes" : "Agrandir les notes"}
            aria-pressed={wide}
            onClick={onToggleWide}
            data-testid="point-notes-width"
            className="aria-pressed:bg-tuile-lavande aria-pressed:text-encre"
          >
            <WidthIcon collapse={wide} />
          </IconButton>
        )}
      </div>

      {points.length > 0 && (
        <div className="mt-2.5 flex flex-wrap gap-1.5" data-testid="agenda-note-panel-chips">
          {points.map((p, i) => {
            const lu = affiche?.id === p.id;
            const enCours = courant?.id === p.id;
            return (
              <button
                key={p.id}
                type="button"
                onClick={() => onPin(p.id)}
                title={p.title}
                aria-current={lu || undefined}
                data-testid="agenda-note-chip"
                data-current={enCours || undefined}
                data-active={lu || undefined}
                className={`inline-flex max-w-full items-center gap-1.5 rounded-full border px-2.5 py-0.5 text-xs font-medium transition ${
                  lu ? "border-encre bg-encre text-white" : "border-encre/14 text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {enCours && <span className={`inline-flex h-1.5 w-1.5 flex-none rounded-full ${lu ? "bg-white" : "bg-ton-succes"}`} aria-hidden="true" />}
                <span className="truncate">
                  {i + 1}. {p.title}
                </span>
              </button>
            );
          })}
        </div>
      )}

      {affiche ? (
        <NoteAutosave key={affiche.id} m={m} point={affiche} feedback={feedback} wide={wide} />
      ) : (
        <p className="m-0 mt-4 text-sm text-texte-discret" data-testid="agenda-note-panel-empty">
          {points.length > 0
            ? "Aucun point en cours : choisis un point ci-dessus, ou passe à un point dans l'ordre du jour."
            : "Pas de point à l'ordre du jour : les notes se prennent point par point."}
        </p>
      )}
    </section>
  );
}

function NoteAutosave({ m, point, feedback, wide }: { m: MeetingPage; point: AgendaPoint; feedback: Feedback; wide: boolean }) {
  const save = useSavePointNote(m.id);
  const editeur = useRef<EditeurHandle>(null);
  const initial = useRef(point.note_source ?? "");
  const envoye = useRef(initial.current);
  const courant = useRef(initial.current);
  const enVol = useRef(false);
  const timer = useRef<number | undefined>(undefined);
  const [etat, setEtat] = useState<"repos" | "modifie" | "envoi" | "enregistre">("repos");
  const [erreur, setErreur, cle] = useAlertText();
  const id = `agenda-note-panel-${point.id}`;
  const peutEcrire = Boolean(point.can_note);

  useEffect(() => {
    initial.current = point.note_source ?? "";
    envoye.current = initial.current;
    courant.current = initial.current;
    setEtat("repos");
    setErreur(null);
  }, [point.id]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => () => window.clearTimeout(timer.current), []);

  const envoyer = async (background: boolean) => {
    if (!peutEcrire || enVol.current) return;
    if (courant.current === envoye.current) {
      setEtat("repos");
      return;
    }
    enVol.current = true;
    setEtat("envoi");
    const html = corps(courant.current);
    try {
      await save.mutateAsync({ pointId: point.id, html, background });
      envoye.current = courant.current;
      setErreur(null);
      setEtat("enregistre");
      if (!background) feedback.announce(`La note de « ${point.title} » est enregistrée.`);
    } catch (e) {
      setErreur(refusal(e));
      setEtat("modifie");
    } finally {
      enVol.current = false;
    }
  };

  const surChange = (html: string) => {
    if (!peutEcrire) return;
    courant.current = html;
    setEtat("modifie");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => void envoyer(true), DELAI);
  };

  return (
    <div className="mt-3 flex flex-col gap-2" data-testid="agenda-note-panel-editor">
      <div className="flex items-center gap-2">
        <h3 className="m-0 min-w-0 flex-1 truncate text-base font-semibold text-encre" data-testid="agenda-note-panel-title">
          {point.title}
        </h3>
        {point.owner && (
          <span className="flex flex-none items-center gap-1.5 text-xs text-encre-douce">
            <Avatar name={point.owner} size={20} />
            {prenom(point.owner)}
          </span>
        )}
      </div>
      <div className="min-w-0">
        <EditeurDocument
          ref={editeur}
          id={`${id}-input`}
          label={`Note du point « ${point.title} »`}
          placeholder="Les notes de la réunion sur ce point : tout le monde les voit, en direct."
          initial={initial.current}
          invalid={!!erreur}
          describedBy={erreur ? `${id}-error` : `${id}-hint`}
          onChange={surChange}
          hauteur={wide ? "min-h-64 lg:min-h-80" : "min-h-40"}
        />
      </div>
      {erreur && (
        <p id={`${id}-error`} key={cle} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <div id={`${id}-hint`} className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 text-xs text-texte-discret">
        <span data-testid="agenda-note-panel-status">
          {etat === "envoi" && "Enregistrement…"}
          {etat === "enregistre" && "Enregistré à l'instant"}
          {etat === "modifie" && "Tape, c'est enregistré tout seul."}
          {etat === "repos" && "Tape, c'est enregistré tout seul."}
        </span>
        <span>Tout le monde écrit dans la même note, en direct.</span>
      </div>
    </div>
  );
}

// Corner arrows: outward to widen the card, inward to put it back in the column.
function WidthIcon({ collapse }: { collapse: boolean }) {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.75} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d={collapse ? "M9 4v5H4M15 4v5h5M9 20v-5H4M15 20v-5h5" : "M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5"} />
    </svg>
  );
}
