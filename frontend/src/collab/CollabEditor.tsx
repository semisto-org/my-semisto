import { useEffect, useRef, useState } from "react";
import { api } from "../api/client";
import { active, moveUp, type Command, type CollabEditorHandle } from "./editor";
import type { CollabStatus } from "./cableProvider";
import "../styles/collab-editor.css";

const BUTTONS: { name: Command; label: string; accessibleName: string }[] = [
  { name: "gras", label: "G", accessibleName: "Gras" },
  { name: "italique", label: "I", accessibleName: "Italique" },
  { name: "title", label: "H", accessibleName: "Titre" },
  { name: "list", label: "•", accessibleName: "Liste à puces" },
  { name: "numerotee", label: "1.", accessibleName: "Liste numérotée" },
];

type Props = {
  subjectType: "Document" | "AgendaItem";
  subjectId: number;
  recordingId: number;
  user: { id: number; name: string };
  writable: boolean;
  placeholder?: string;
  initialHtml?: string | null;
  // Where the HTML copy is saved (debounced, and once more on leaving). Default:
  // the Bibliothèque document of `recordingId`.
  save?: (html: string, background: boolean) => Promise<unknown>;
  // Accessible name of the writing area.
  label?: string;
  // Fill the available height (the meeting's slides view).
  full?: boolean;
};

export function CollabEditor({ subjectType, subjectId, recordingId, user, writable, placeholder, initialHtml, save: submitSave, label, full = false }: Props) {
  const saveRef = useRef(submitSave);
  saveRef.current = submitSave;
  const fieldRef = useRef<HTMLDivElement>(null);
  const editorRef = useRef<CollabEditorHandle | null>(null);
  const lastSent = useRef<string | null>(null);
  const edited = useRef(false);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const [currentState, setState] = useState<CollabStatus>("connecting");
  const [activeItems, setActive] = useState<Record<Command, boolean>>({
    gras: false,
    italique: false,
    title: false,
    list: false,
    numerotee: false,
  });

  useEffect(() => {
    const el = fieldRef.current;
    if (!el) return;
    let destroyed = false;
    let handle: CollabEditorHandle | null = null;

    const save = async ({ background = false } = {}) => {
      if (!handle || handle.provider.readonly) return;
      // Only this participant's own edits are saved: the HTML copy must never
      // be rewritten long after the last co-edit by someone who only watched.
      if (!edited.current) return;
      const value = handle.html();
      if (background && handle.empty()) return;
      if (value === lastSent.current) return;
      try {
        if (saveRef.current) await saveRef.current(value, background);
        else
          await api(`/my/library/documents/${recordingId}`, {
            method: "PATCH",
            body: { body: value, ...(background ? { background: "1" } : {}) },
          });
        lastSent.current = value;
        edited.current = false;
      } catch {
        /* keep typing; next debounce retries */
      }
    };

    const flushOnLeave = () => {
      void save({ background: true });
    };

    handle = moveUp({
      element: el,
      subjectType,
      subjectId,
      user,
      onLocalChange: () => {
        edited.current = true;
        clearTimeout(timer.current);
        timer.current = setTimeout(() => void save(), 1500);
      },
      onStatus: (s) => {
        if (!destroyed) setState(s);
      },
      onSelection: (state) => {
        if (destroyed) return;
        setActive({
          gras: active(state, "gras"),
          italique: active(state, "italique"),
          title: active(state, "title"),
          list: active(state, "list"),
          numerotee: active(state, "numerotee"),
        });
      },
    });
    editorRef.current = handle;
    window.addEventListener("beforeunload", flushOnLeave);

    return () => {
      destroyed = true;
      clearTimeout(timer.current);
      window.removeEventListener("beforeunload", flushOnLeave);
      void save({ background: true });
      handle?.destroy();
      editorRef.current = null;
    };
  }, [subjectType, subjectId, recordingId, user.id, user.name]);

  const singleReading = !writable || currentState === "readonly" || currentState === "rejected";
  const labelText =
    currentState === "connecting"
      ? "Connexion…"
      : currentState === "offline"
        ? "Hors ligne, les frappes seront renvoyées"
        : currentState === "readonly" || currentState === "rejected"
          ? "Lecture seule"
          : currentState === "online"
            ? "Enregistré"
            : "";

  return (
    <div className={`tn-collab${full ? " tn-collab--pleine" : ""}`} data-readonly={singleReading ? "true" : undefined}>
      {!singleReading && (
        <div className="tn-collab-toolbar" role="toolbar" aria-label="Mise en forme">
          {BUTTONS.map((b) => (
            <button
              key={b.name}
              type="button"
              className={`tn-collab-btn${activeItems[b.name] ? " is-active" : ""}`}
              aria-pressed={activeItems[b.name]}
              aria-label={b.accessibleName}
              title={b.accessibleName}
              onMouseDown={(e) => {
                e.preventDefault();
                editorRef.current?.run(b.name);
              }}
            >
              {b.label}
            </button>
          ))}
        </div>
      )}
      <div
        ref={fieldRef}
        className="tn-collab-field prose max-w-none"
        data-placeholder={placeholder ?? "Écrire…"}
        aria-label={label}
      >
        {initialHtml ? (
          <div className="tn-collab-static" dangerouslySetInnerHTML={{ __html: initialHtml }} />
        ) : null}
      </div>
      <p className={`m-0 mt-2 text-sm text-texte-discret${full ? " flex-none text-right text-xs" : ""}`} role="status">
        {labelText}
      </p>
    </div>
  );
}
