import { useEffect, useRef, useState } from "react";
import { api } from "../api/client";
import { actif, monter, type Commande, type EditeurCollabHandle } from "./editor";
import type { CollabStatus } from "./cableProvider";
import "../styles/collab-editor.css";

const BOUTONS: { nom: Commande; label: string }[] = [
  { nom: "gras", label: "G" },
  { nom: "italique", label: "I" },
  { nom: "titre", label: "H" },
  { nom: "liste", label: "•" },
  { nom: "numerotee", label: "1." },
];

type Props = {
  subjectType: "Document";
  subjectId: number;
  recordingId: number;
  user: { id: number; name: string };
  writable: boolean;
  placeholder?: string;
  initialHtml?: string | null;
};

export function EditeurCollab({ subjectType, subjectId, recordingId, user, writable, placeholder, initialHtml }: Props) {
  const champRef = useRef<HTMLDivElement>(null);
  const editeurRef = useRef<EditeurCollabHandle | null>(null);
  const lastSent = useRef<string | null>(null);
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
      const value = handle.html();
      if (background && handle.vide()) return;
      if (value === lastSent.current) return;
      try {
        await api(`/my/bibliotheque/documents/${recordingId}`, {
          method: "PATCH",
          body: { body: value, ...(background ? { background: "1" } : {}) },
        });
        lastSent.current = value;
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
        ? "Hors ligne — les frappes seront renvoyées"
        : etat === "readonly" || etat === "rejected"
          ? "Lecture seule"
          : etat === "online"
            ? "Enregistré"
            : "";

  return (
    <div className="tn-collab" data-readonly={lectureSeule ? "true" : undefined}>
      {!lectureSeule && (
        <div className="tn-collab-toolbar" role="toolbar" aria-label="Mise en forme">
          {BOUTONS.map((b) => (
            <button
              key={b.nom}
              type="button"
              className={`tn-collab-btn${actifs[b.nom] ? " is-active" : ""}`}
              aria-pressed={actifs[b.nom]}
              aria-label={b.nom}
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
      >
        {initialHtml ? (
          <div className="tn-collab-static" dangerouslySetInnerHTML={{ __html: initialHtml }} />
        ) : null}
      </div>
      <p className="m-0 mt-2 text-sm text-texte-discret" role="status">
        {libelle}
      </p>
    </div>
  );
}
