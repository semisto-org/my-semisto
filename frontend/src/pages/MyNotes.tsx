import { useEffect, useRef, useState, type DragEvent, type FormEvent, type KeyboardEvent, type MutableRefObject, type ReactNode } from "react";
import { useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import {
  saveNoteBody,
  useAddTab,
  useDeleteTab,
  useKeepBody,
  useMoveTab,
  useMyNotes,
  useRenameTab,
  useSaveNoteBody,
  type NoteTab,
} from "../api/myNotes";
import { useAlertText, useAnnouncer } from "../lib/announce";
import { ConfirmationOnline } from "../ui/InlineConfirmation";
import { RichText } from "../components/RichText";
import { sendFile } from "../api/directUpload";
import { DocumentEditor } from "./messaging/RichEditor";
import { button as buttonClass, card as cardClass, focus } from "./academy/AcademyLayout";
import { useFocusToArrival } from "./project/arrivalAnnouncement";

// Helpers partagés avec le panneau My Bar. L'écran plein `/notes` n'est plus proposé.
// Le carnet personnel du hub (v1 `NotesController`, `/my/notes`), en onglets. On écrit, c'est enregistré (pause de 800 ms,
// et en quittant l'onglet ou la page) ; le carnet se tait tant que tout va
// bien, seul l'échec a droit à une ligne. Les onglets se créent, se renomment,
// se suppriment (avec confirmation, jamais le dernier) et se réordonnent en
// les glissant, ou au clavier par « Déplacer à gauche / à droite ». On rouvre
// sur l'onglet qu'on avait laissé (l'adresse `?tab=`, sinon ce navigateur).

const DELAY = 800;
const LAST_TAB = "my-notes-tab";
const TITLE_MAX = 60;

export const remembered = () => {
  try {
    return Number(window.localStorage.getItem(LAST_TAB)) || null;
  } catch {
    return null;
  }
};
export const remember = (id: number) => {
  try {
    window.localStorage.setItem(LAST_TAB, String(id));
  } catch {
    // A private window: the address still says which tab.
  }
};

const reason = (x: unknown, fallback: string) =>
  (x instanceof ApiError ? (x.details.error as { message?: string } | undefined)?.message : undefined) ?? fallback;

// Focus moves after the render that shows its target, once per request: a
// refetch never moves it.
function useFocusRequest() {
  const [request, setRequest] = useState<{ id: string; select: boolean; n: number } | null>(null);
  const served = useRef(0);
  useEffect(() => {
    if (!request || request.n === served.current) return;
    served.current = request.n;
    const el = document.getElementById(request.id);
    el?.focus();
    if (request.select && el instanceof HTMLInputElement) el.select();
  }, [request]);
  return (id: string, select = false) => setRequest((r) => ({ id, select, n: (r?.n ?? 0) + 1 }));
}

const tabId = (id: number) => `note-tab-${id}`;

export function MyNotes() {
  const query = useMyNotes();
  const tabs = query.data;
  const [params, setParams] = useSearchParams();
  const wanted = Number(params.get("tab")) || remembered();
  const active = tabs?.find((t) => t.id === wanted) ?? tabs?.[0];

  const add = useAddTab();
  const rename = useRenameTab();
  const del = useDeleteTab();
  const move = useMoveTab();
  const [renaming, setRenaming] = useState(false);
  const [confirming, setConfirming] = useState(false);
  const [said, announce] = useAnnouncer();
  const [failure, setFailure, failureKey] = useAlertText();
  const focusOn = useFocusRequest();
  // The tab being deleted: its editor closes without saving what was due.
  const discarded = useRef<number | null>(null);

  const open = (id: number, moveFocus = false) => {
    setRenaming(false);
    setConfirming(false);
    setParams({ tab: String(id) }, { replace: true });
    remember(id);
    if (moveFocus) focusOn(tabId(id));
  };

  if (query.isPending) {
    return (
      <Page>
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      </Page>
    );
  }
  if (!tabs || !active) {
    return (
      <Page>
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes notes.</p>
          <button type="button" onClick={() => void query.refetch()} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      </Page>
    );
  }

  const index = tabs.findIndex((t) => t.id === active.id);

  const onTabKey = (e: KeyboardEvent<HTMLButtonElement>, i: number) => {
    const to = e.key === "ArrowRight" ? i + 1 : e.key === "ArrowLeft" ? i - 1 : e.key === "Home" ? 0 : e.key === "End" ? tabs.length - 1 : null;
    if (to === null) return;
    e.preventDefault();
    const next = tabs[(to + tabs.length) % tabs.length]!;
    open(next.id, true);
  };

  const moveTo = (position: number, focusId: string) => {
    if (move.isPending || position < 0 || position >= tabs.length || position === index) return;
    move.mutate(
      { id: active.id, position },
      {
        onSuccess: () => {
          // The moved tab stays open, wherever it lands.
          open(active.id);
          announce(`« ${active.title} » déplacé en position ${position + 1} sur ${tabs.length}.`);
          focusOn(focusId);
        },
        onError: (x) => setFailure(reason(x, "L'onglet n'a pas pu être déplacé. Réessaie.")),
      },
    );
  };

  // Drag and drop: the dragged tab lands where it is dropped.
  const drop = (e: DragEvent, target: number) => {
    e.preventDefault();
    const id = Number(e.dataTransfer.getData("text/plain"));
    const from = tabs.findIndex((t) => t.id === id);
    if (move.isPending || from < 0) return;
    open(id);
    if (from === target) return;
    const dragged = tabs[from]!;
    move.mutate(
      { id, position: target },
      {
        onSuccess: () => announce(`« ${dragged.title} » déplacé en position ${target + 1} sur ${tabs.length}.`),
        onError: (x) => setFailure(reason(x, "L'onglet n'a pas pu être déplacé. Réessaie.")),
      },
    );
  };

  const addTab = () => {
    if (add.isPending) return;
    add.mutate(undefined, {
      onSuccess: (r) => {
        open(r.note.id);
        // Like v1: a new tab opens ready to be named.
        setRenaming(true);
        focusOn("note-tab-title", true);
      },
      onError: (x) => setFailure(reason(x, "L'onglet n'a pas pu être créé. Réessaie.")),
    });
  };

  const deleteTab = () => {
    if (del.isPending) return;
    const gone = active;
    const neighbour = tabs[index - 1] ?? tabs[index + 1];
    discarded.current = gone.id;
    del.mutate(gone.id, {
      onSuccess: () => {
        setConfirming(false);
        if (neighbour) open(neighbour.id, true);
        announce(`Onglet « ${gone.title} » supprimé.`);
      },
      onError: (x) => {
        discarded.current = null;
        setConfirming(false);
        setFailure(reason(x, "L'onglet n'a pas pu être supprimé. Réessaie."));
        focusOn("note-tab-delete");
      },
    });
  };

  return (
    <Page>
      <div className="flex min-w-0 flex-col gap-2">
        <div className="flex min-w-0 flex-wrap items-end gap-2">
          <div role="tablist" aria-label="Mes notes, par onglet" className="flex min-w-0 max-w-full flex-wrap gap-1" data-testid="notes-tabs">
            {tabs.map((t, i) => {
              const selected = t.id === active.id;
              return (
                <button
                  key={t.id}
                  id={tabId(t.id)}
                  type="button"
                  role="tab"
                  aria-selected={selected}
                  aria-controls="note-panel"
                  tabIndex={selected ? 0 : -1}
                  draggable
                  onDragStart={(e) => e.dataTransfer.setData("text/plain", String(t.id))}
                  onDragOver={(e) => e.preventDefault()}
                  onDrop={(e) => drop(e, i)}
                  onClick={() => open(t.id)}
                  onKeyDown={(e) => onTabKey(e, i)}
                  className={`min-h-11 max-w-full truncate rounded-xl px-4 text-[15px] ${focus} ${
                    selected ? "bg-white font-bold text-encre shadow-sm ring-1 ring-encre/10" : "text-encre-douce hover:bg-survol-liste"
                  }`}
                >
                  {t.title}
                </button>
              );
            })}
          </div>
          <button
            type="button"
            onClick={addTab}
            aria-disabled={add.isPending || undefined}
            className={`${buttonClass} border border-encre/14 bg-white text-encre aria-disabled:opacity-60`}
          >
            <span aria-hidden="true" className="mr-1.5">+</span>Nouvel onglet
          </button>
        </div>

        {renaming ? (
          <RenameForm
            tab={active}
            pending={rename.isPending}
            onCancel={() => {
              setRenaming(false);
              focusOn("note-tab-rename");
            }}
            onSave={(title, refuse) =>
              rename.mutate(
                { id: active.id, title },
                {
                  onSuccess: (r) => {
                    setRenaming(false);
                    announce(`Onglet renommé « ${r.note.title} ».`);
                    focusOn(tabId(active.id));
                  },
                  onError: (x) => refuse(reason(x, "L'onglet n'a pas pu être renommé. Réessaie.")),
                },
              )
            }
          />
        ) : (
          <div className="flex flex-wrap gap-2" data-testid="note-tab-actions">
            <button id="note-tab-rename" type="button" onClick={() => {
                setConfirming(false);
                setRenaming(true);
                focusOn("note-tab-title", true);
              }} className={actionClass}>
              Renommer
            </button>
            {tabs.length > 1 && (
              <>
                <button
                  id="note-tab-left"
                  type="button"
                  aria-disabled={index === 0 || move.isPending || undefined}
                  onClick={() => moveTo(index - 1, index - 1 === 0 ? "note-tab-right" : "note-tab-left")}
                  className={actionClass}
                >
                  <span aria-hidden="true" className="mr-1.5">←</span>Déplacer à gauche
                </button>
                <button
                  id="note-tab-right"
                  type="button"
                  aria-disabled={index === tabs.length - 1 || move.isPending || undefined}
                  onClick={() => moveTo(index + 1, index + 1 === tabs.length - 1 ? "note-tab-left" : "note-tab-right")}
                  className={actionClass}
                >
                  Déplacer à droite<span aria-hidden="true" className="ml-1.5">→</span>
                </button>
                <button
                  id="note-tab-delete"
                  type="button"
                  aria-expanded={confirming}
                  onClick={() => setConfirming(true)}
                  className={`${actionClass} text-encre`}
                >
                  Supprimer
                </button>
              </>
            )}
          </div>
        )}
        {confirming && (
          <ConfirmationOnline
            texte={`Supprimer l'onglet « ${active.title} » et tout son contenu ? Cette action est définitive.`}
            libelle="Supprimer"
            danger
            namedByQuestion
            envoi={del.isPending}
            onConfirm={deleteTab}
            onCancel={() => {
              setConfirming(false);
              focusOn("note-tab-delete");
            }}
            testId="note-delete-confirm"
          />
        )}
        {failure && (
          <p key={failureKey} role="alert" className="m-0 font-bold text-encre" data-testid="notes-failure">
            {failure}
          </p>
        )}
        <p role="status" className="sr-only" data-testid="notes-status">
          {said}
        </p>
      </div>

      <section id="note-panel" role="tabpanel" aria-labelledby={tabId(active.id)} className={`${cardClass} min-w-0 p-1`}>
        {active.editable_here === false ? (
          <ReadOnlyPad key={active.id} tab={active} />
        ) : (
          <Pad key={active.id} tab={active} discarded={discarded} />
        )}
      </section>
    </Page>
  );
}

const actionClass = `${buttonClass} border border-encre/14 bg-white text-encre aria-disabled:opacity-50`;

// Arrivé par un lien, le focus ne reste pas sur BODY : le H1 le prend (une
// fois, la page garde le même cadre du chargement au contenu).
function Page({ children }: { children: ReactNode }) {
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusToArrival("notes", h1);
  return (
    <div className="flex min-w-0 max-w-4xl flex-col gap-5">
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
        Mes notes
      </h1>
      {children}
    </div>
  );
}

function RenameForm({
  tab,
  pending,
  onSave,
  onCancel,
}: {
  tab: NoteTab;
  pending: boolean;
  onSave: (title: string, refuse: (message: string) => void) => void;
  onCancel: () => void;
}) {
  const [title, setTitle] = useState(tab.title);
  const [refusal, setRefusal, refusalKey] = useAlertText();
  const field = useRef<HTMLInputElement>(null);
  const refuse = (message: string) => {
    setRefusal(message);
    field.current?.focus();
  };
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (pending) return;
    const clean = title.replace(/\s+/g, " ").trim();
    if (!clean) return refuse("Donne un nom à l'onglet.");
    onSave(clean, refuse);
  };
  return (
    <form noValidate onSubmit={submit} className="flex flex-wrap items-end gap-2" data-testid="note-rename">
      <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
        <label htmlFor="note-tab-title" className="text-sm font-bold text-encre">
          Nom de l'onglet
        </label>
        <input
          ref={field}
          id="note-tab-title"
          value={title}
          maxLength={TITLE_MAX}
          autoComplete="off"
          onChange={(e) => setTitle(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              onCancel();
            }
          }}
          aria-invalid={refusal ? true : undefined}
          aria-describedby={refusal ? "note-tab-title-error" : undefined}
          className={`min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
        />
      </div>
      <button type="submit" aria-disabled={pending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
        Enregistrer
      </button>
      <button type="button" onClick={onCancel} className={actionClass}>
        Annuler
      </button>
      {refusal && (
        <p key={refusalKey} id="note-tab-title-error" role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          {refusal}
        </p>
      )}
    </form>
  );
}

// A v1 checklist keeps its ticks in `aria-checked`, which the sanitizer drops:
// the read-only render writes them out as text first.
export function withCheckMarks(html: string): string {
  const doc = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html");
  doc.body.querySelectorAll("li[aria-checked]").forEach((li) => {
    li.prepend(doc.createTextNode(li.getAttribute("aria-checked") === "true" ? "☑ " : "☐ "));
  });
  return doc.body.innerHTML;
}

// A note the app's editor cannot keep whole (alignment, a code block's language, a
// style or a class on an element…): it is read here and left as it is. No editor, so
// nothing is ever saved. Checklists, attachments of any kind, tables, highlights,
// superscripts and headings down to h6 are NOT in this case: the editor keeps them.
// Exported for the Notes panel of the My Bar (`height` there is shorter).
export function ReadOnlyPad({ tab, height = "min-h-[50vh]" }: { tab: NoteTab; height?: string }) {
  return (
    <div className="flex min-w-0 flex-col gap-3 p-4" data-testid="notes-readonly">
      <p className="m-0 rounded-lg bg-fond-vide px-3 py-2 text-sm text-encre" id={`note-${tab.id}-why`}>
        Cette note contient une mise en forme que l'éditeur ne sait pas encore garder (alignement, langage d'un bloc de code, style
        propre) : tu la lis ici et elle reste telle quelle. Les cases à cocher, pièces jointes, tableaux, surlignage et exposants se
        modifient ici.
      </p>
      <RichText html={withCheckMarks(tab.html ?? tab.body)} className={height} data-testid="notes-readonly-body" />
    </div>
  );
}

// The editor of one tab. It saves after a pause, and when it closes (another
// tab, another page) whatever was still due leaves with `keepalive`, unless the
// tab is being deleted.
// `inPanel`: the My Bar panel, where no tab names the editor (its title does) and
// the ids must not meet those of the « Mes notes » page.
export function Pad({ tab, discarded, height = "min-h-[50vh]", inPanel = false }: { tab: NoteTab; discarded: MutableRefObject<number | null>; height?: string; inPanel?: boolean }) {
  const editorId = `${inPanel ? "my-bar-note" : "note"}-${tab.id}`;
  const errorId = inPanel ? "my-bar-note-save-error" : "note-save-error";
  const save = useSaveNoteBody();
  const keep = useKeepBody();
  const initial = useRef(tab.body);
  const sent = useRef(tab.body);
  const current = useRef(tab.body);
  const inFlight = useRef(false);
  const timer = useRef<number | undefined>(undefined);
  const [error, setError, errorKey] = useAlertText();

  useEffect(
    () => () => {
      window.clearTimeout(timer.current);
      if (discarded.current === tab.id || current.current === sent.current) return;
      keep(tab.id, current.current);
      void saveNoteBody(tab.id, current.current, true).catch(() => undefined);
    },
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [tab.id],
  );

  const send = () => {
    window.clearTimeout(timer.current);
    if (inFlight.current) {
      timer.current = window.setTimeout(send, 300);
      return;
    }
    const html = current.current;
    if (html === sent.current) return;
    inFlight.current = true;
    save.mutate(
      { id: tab.id, html },
      {
        onSuccess: () => {
          sent.current = html;
          setError(null);
        },
        // The value stays due: the next keystroke tries again.
        onError: () => setError("Impossible d'enregistrer pour l'instant : on réessaie à la prochaine frappe."),
        onSettled: () => {
          inFlight.current = false;
        },
      },
    );
  };

  return (
    <div className={`flex min-w-0 flex-col ${inPanel ? "min-h-0 flex-1" : ""}`} data-testid="notes-pad">
      <DocumentEditor
        id={editorId}
        label={tab.title}
        labelledBy={inPanel ? undefined : tabId(tab.id)}
        placeholder="Note quelque chose…"
        hauteur={inPanel ? undefined : height}
        full={inPanel}
        upload={(f) => sendFile(f, { hubId: null })}
        initial={initial.current}
        describedBy={error ? errorId : undefined}
        onChange={(html) => {
          current.current = html;
          window.clearTimeout(timer.current);
          timer.current = window.setTimeout(send, DELAY);
        }}
      />
      {error && (
        <p key={errorKey} id={errorId} role="alert" className="m-0 border-t border-alerte/20 bg-tuile-rose px-4 py-2 text-sm text-ton-erreur" data-testid="notes-save-error">
          {error}
        </p>
      )}
    </div>
  );
}
