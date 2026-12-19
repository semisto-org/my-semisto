import { useEffect, useRef, useState } from "react";
import { api } from "../api/client";
import { actif, monter, type Commande, type EditeurCollabHandle } from "./editor";
import type { CollabStatus } from "./cableProvider";
import "../styles/collab-editor.css";

const BOUTONS: { nom: Commande; label: string; nomAccessible: string }[] = [
  { nom: "gras", label: "G", nomAccessible: "Gras" },
  { nom: "italique", label: "I", nomAccessible: "Italique" },
  { nom: "titre", label: "H", nomAccessible: "Titre" },
  { nom: "liste", label: "•", nomAccessible: "Liste à puces" },
  { nom: "numerotee", label: "1.", nomAccessible: "Liste numérotée" },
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
  enregistrer?: (html: string, background: boolean) => Promise<unknown>;
  // Accessible name of the writing area.
  label?: string;
  // Fill the available height (the meeting's slides view).
  pleine?: boolean;
};

export function EditeurCollab({ subjectType, subjectId, recordingId, user, writable, placeholder, initialHtml, enregistrer, label, pleine = false }: Props) {
  const enregistrerRef = useRef(enregistrer);
  enregistrerRef.current = enregistrer;
  const champRef = useRef<HTMLDivElement>(null);
  const editeurRef = useRef<EditeurCollabHandle | null>(null);
  const lastSent = useRef<string | null>(null);
  const modifie = useRef(false);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const [etat, setEtat] = useState<CollabStatus>("connecting");
  const [actifs, setActifs] = useState<Record<Commande, boolean>>({
    gras: false,
    italique: false,
    titre: false,
    liste: false,
    numerotee: false,
  });

  useEffect(() => {
    const el = champRef.current;
    if (!el) return;
    let detruit = false;
    let handle: EditeurCollabHandle | null = null;

    const sauver = async ({ background = false } = {}) => {
      if (!handle || handle.provider.readonly) return;
      // Only this participant's own edits are saved: the HTML copy must never
      // be rewritten long after the last co-edit by someone who only watched.
      if (!modifie.current) return;
      const value = handle.html();
      if (background && handle.vide()) return;
      if (value === lastSent.current) return;
      try {
        if (enregistrerRef.current) await enregistrerRef.current(value, background);
        else
          await api(`/my/library/documents/${recordingId}`, {
            method: "PATCH",
            body: { body: value, ...(background ? { background: "1" } : {}) },
          });
        lastSent.current = value;
        modifie.current = false;
      } catch {
        /* keep typing; next debounce retries */
      }
    };

    const flushOnLeave = () => {
      void sauver({ background: true });
    };

    handle = monter({
      element: el,
      subjectType,
      subjectId,
      user,
      onLocalChange: () => {
        modifie.current = true;
        clearTimeout(timer.current);
        timer.current = setTimeout(() => void sauver(), 1500);
      },
      onStatus: (s) => {
        if (!detruit) setEtat(s);
      },
      onSelection: (state) => {
        if (detruit) return;
        setActifs({
          gras: actif(state, "gras"),
          italique: actif(state, "italique"),
          titre: actif(state, "titre"),
          liste: actif(state, "liste"),
          numerotee: actif(state, "numerotee"),
        });
      },
    });
    editeurRef.current = handle;
    window.addEventListener("beforeunload", flushOnLeave);

    return () => {
      detruit = true;
      clearTimeout(timer.current);
      window.removeEventListener("beforeunload", flushOnLeave);
      void sauver({ background: true });
      handle?.detruire();
      editeurRef.current = null;
    };
  }, [subjectType, subjectId, recordingId, user.id, user.name]);

  const lectureSeule = !writable || etat === "readonly" || etat === "rejected";
  const libelle =
    etat === "connecting"
      ? "Connexion…"
      : etat === "offline"
        ? "Hors ligne, les frappes seront renvoyées"
        : etat === "readonly" || etat === "rejected"
          ? "Lecture seule"
          : etat === "online"
            ? "Enregistré"
            : "";

  return (
    <div className={`tn-collab${pleine ? " tn-collab--pleine" : ""}`} data-readonly={lectureSeule ? "true" : undefined}>
      {!lectureSeule && (
        <div className="tn-collab-toolbar" role="toolbar" aria-label="Mise en forme">
          {BOUTONS.map((b) => (
            <button
              key={b.nom}
              type="button"
              className={`tn-collab-btn${actifs[b.nom] ? " is-active" : ""}`}
              aria-pressed={actifs[b.nom]}
              aria-label={b.nomAccessible}
              title={b.nomAccessible}
              onMouseDown={(e) => {
                e.preventDefault();
                editeurRef.current?.executer(b.nom);
              }}
            >
              {b.label}
            </button>
          ))}
        </div>
      )}
      <div
        ref={champRef}
        className="tn-collab-field prose max-w-none"
        data-placeholder={placeholder ?? "Écrire…"}
        aria-label={label}
      >
        {initialHtml ? (
          <div className="tn-collab-static" dangerouslySetInnerHTML={{ __html: initialHtml }} />
        ) : null}
      </div>
      <p className={`m-0 mt-2 text-sm text-texte-discret${pleine ? " flex-none text-right text-xs" : ""}`} role="status">
        {libelle}
      </p>
    </div>
  );
}
