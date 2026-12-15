import { useEffect, useRef, useState, type FormEvent, type KeyboardEvent } from "react";
import { ApiError } from "../../api/client";
import { useAddTab, useDeleteTab, useMyNotes, useRenameTab, type NoteTab } from "../../api/myNotes";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Pad, ReadOnlyPad, remember, remembered } from "../../pages/MesNotes";
import { meta } from "./Panel";

// « Notes » of the My Bar: every personal note of this hub, as tabs, written
// in place. The tab left open on « Mes notes » (else the first) is the one
// shown. It saves after a pause and when the tab or the panel closes.
// The active tab carries rename and delete, like the v1 pad; « + » adds one.
// The last tab cannot be deleted.

const TITLE_MAX = 60;
const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";

const tabId = (id: number) => `my-bar-note-tab-${id}`;

const reason = (x: unknown, fallback: string) =>
  (x instanceof ApiError ? (x.details.error as { message?: string } | undefined)?.message : undefined) ?? fallback;

function Glyph({ d }: { d: string }) {
  return (
    <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d={d} />
    </svg>
  );
}

export function NotesPanel() {
  const notes = useMyNotes();
  const tabs = notes.data ?? [];
  const [activeId, setActiveId] = useState<number | null>(remembered);
  const [renaming, setRenaming] = useState(false);
  const [confirming, setConfirming] = useState(false);
  const [said, announce] = useAnnouncer();
  const [failure, setFailure, failureKey] = useAlertText();
  const discarded = useRef<number | null>(null);
  const focusTab = useRef<number | null>(null);
  const add = useAddTab();
  const rename = useRenameTab();
  const del = useDeleteTab();

  const tab = tabs.find((t) => t.id === activeId) ?? tabs[0] ?? null;

  useEffect(() => {
    if (focusTab.current == null) return;
    document.getElementById(tabId(focusTab.current))?.focus();
    focusTab.current = null;
  });

  const open = (id: number, moveFocus = false) => {
    setRenaming(false);
    setConfirming(false);
    setActiveId(id);
    remember(id);
    if (moveFocus) focusTab.current = id;
  };

  if (notes.isPending) return <p className={`${meta} px-5`}>Chargement…</p>;
  if (notes.isError || !tab) {
    return (
      <p role="alert" className="m-0 px-5 text-sm text-ton-erreur">
        Impossible de charger tes notes.
      </p>
    );
  }

  const index = tabs.findIndex((t) => t.id === tab.id);

  const onTabKey = (e: KeyboardEvent<HTMLButtonElement>, i: number) => {
    const to = e.key === "ArrowRight" ? i + 1 : e.key === "ArrowLeft" ? i - 1 : e.key === "Home" ? 0 : e.key === "End" ? tabs.length - 1 : null;
    if (to === null) return;
    e.preventDefault();
    const next = tabs[(to + tabs.length) % tabs.length]!;
    open(next.id, true);
  };

  const addTab = () => {
    if (add.isPending) return;
    add.mutate(undefined, {
      onSuccess: (r) => {
        open(r.note.id);
        setRenaming(true);
      },
      onError: (x) => setFailure(reason(x, "L'onglet n'a pas pu être créé. Réessaie.")),
    });
  };

  const deleteTab = () => {
    if (del.isPending || tabs.length < 2) return;
    const gone = tab;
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
      },
    });
  };

  return (
    <div className="flex min-h-0 flex-1 flex-col" data-testid="my-bar-notes">
      <div className="flex shrink-0 items-end border-b border-encre/10 bg-fond-vide">
        {/* pb-px -mb-px: overflow-x-auto would otherwise clip the active tab's -mb-px notch over the strip border. */}
        <div role="tablist" aria-label="Mes notes, par onglet" className="flex min-w-0 flex-1 items-end gap-0.5 overflow-x-auto px-2 pt-1.5 pb-px -mb-px" data-testid="notes-tabs">
          {tabs.map((t, i) => {
            const selected = t.id === tab.id;
            return (
              <div
                key={t.id}
                className={`flex min-w-0 max-w-64 flex-none items-center ${
                  selected ? "relative z-[1] -mb-px rounded-t-lg border border-b-0 border-encre/10 bg-surface text-encre" : "text-texte-discret"
                }`}
                data-testid={selected ? "notes-tab-active" : undefined}
              >
                <button
                  id={tabId(t.id)}
                  type="button"
                  role="tab"
                  aria-selected={selected}
                  aria-controls="my-bar-note-panel"
                  tabIndex={selected && !renaming ? 0 : -1}
                  onClick={() => open(t.id)}
                  onDoubleClick={() => {
                    if (!selected) return;
                    setConfirming(false);
                    setRenaming(true);
                  }}
                  onKeyDown={(e) => onTabKey(e, i)}
                  className={`${selected && renaming ? "sr-only" : "min-w-0 truncate px-3 py-1.5 text-[13px] leading-5"} ${focus} ${
                    selected ? "font-semibold" : "rounded-t-lg hover:bg-survol-liste hover:text-encre"
                  }`}
                >
                  {t.title}
                </button>
                {selected && renaming && (
                  <RenameField
                    tab={t}
                    pending={rename.isPending}
                    onCancel={() => {
                      setRenaming(false);
                      focusTab.current = t.id;
                    }}
                    onSave={(title, refuse) =>
                      rename.mutate(
                        { id: t.id, title },
                        {
                          onSuccess: (r) => {
                            setRenaming(false);
                            announce(`Onglet renommé « ${r.note.title} ».`);
                            focusTab.current = t.id;
                          },
                          onError: (x) => refuse(reason(x, "L'onglet n'a pas pu être renommé. Réessaie.")),
                        },
                      )
                    }
                  />
                )}
                {selected && !renaming && (
                  <span className="inline-flex items-center pr-0.5">
                    <button
                      type="button"
                      aria-label="Renommer l'onglet"
                      title="Renommer l'onglet"
                      onClick={() => {
                        setConfirming(false);
                        setRenaming(true);
                      }}
                      className={`inline-flex h-7 w-7 items-center justify-center rounded text-texte-discret hover:bg-survol-liste hover:text-encre ${focus}`}
                    >
                      <Glyph d="M16.5 3.5a2.12 2.12 0 0 1 3 3L8 18l-4 1 1-4z" />
                    </button>
                    {tabs.length > 1 && (
                      <button
                        id="my-bar-note-tab-delete"
                        type="button"
                        aria-label="Supprimer l'onglet"
                        title="Supprimer l'onglet"
                        aria-expanded={confirming}
                        onClick={() => setConfirming(true)}
                        className={`inline-flex h-7 w-7 items-center justify-center rounded text-texte-discret hover:bg-tuile-rose hover:text-alerte ${focus}`}
                      >
                        <Glyph d="M4 7h16M9 7V5a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2M7 7l1 13h8l1-13" />
                      </button>
                    )}
                  </span>
                )}
              </div>
            );
          })}
        </div>
        <button
          type="button"
          aria-label="Nouvel onglet"
          title="Nouvel onglet"
          aria-disabled={add.isPending || undefined}
          onClick={addTab}
          className={`mb-1 mr-1.5 inline-flex h-8 w-8 flex-none items-center justify-center rounded-md text-texte-discret hover:bg-survol-liste hover:text-prune aria-disabled:opacity-60 ${focus}`}
        >
          <Glyph d="M12 5v14M5 12h14" />
        </button>
      </div>

      {confirming && (
        <div className="shrink-0 px-4 pt-3">
          <ConfirmationEnLigne
            texte={`Supprimer l'onglet « ${tab.title} » et tout son contenu ? Cette action est définitive.`}
            libelle="Supprimer"
            danger
            nommeeParLaQuestion
            envoi={del.isPending}
            onConfirmer={deleteTab}
            onAnnuler={() => {
              setConfirming(false);
              document.getElementById("my-bar-note-tab-delete")?.focus();
            }}
            testId="note-delete-confirm"
          />
        </div>
      )}
      {failure && (
        <p key={failureKey} role="alert" className="m-0 shrink-0 px-4 pt-2 text-sm font-bold text-alerte" data-testid="notes-failure">
          {failure}
        </p>
      )}
      <p role="status" className="sr-only" data-testid="notes-status">
        {said}
      </p>

      <section id="my-bar-note-panel" role="tabpanel" aria-labelledby={tabId(tab.id)} className="flex min-h-0 flex-1 flex-col px-4 pb-4 pt-3">
        {tab.editable_here === false ? (
          <div className="min-h-0 flex-1 overflow-y-auto">
            <ReadOnlyPad key={tab.id} tab={tab} height="min-h-[160px]" />
          </div>
        ) : (
          <Pad key={tab.id} tab={tab} discarded={discarded} height="h-full min-h-48" inPanel />
        )}
      </section>
    </div>
  );
}

function RenameField({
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
  const skipBlur = useRef(false);
  useEffect(() => {
    const fieldNow = field.current;
    fieldNow?.focus();
    fieldNow?.select();
  }, []);
  const refuse = (message: string) => {
    setRefusal(message);
    field.current?.focus();
  };
  const commit = () => {
    if (pending) return;
    const clean = title.replace(/\s+/g, " ").trim();
    if (!clean) return refuse("Donne un nom à l'onglet.");
    if (clean === tab.title) return onCancel();
    onSave(clean, refuse);
  };
  const submit = (e: FormEvent) => {
    e.preventDefault();
    skipBlur.current = true;
    commit();
  };
  return (
    <form noValidate onSubmit={submit} className="px-1.5 py-1" data-testid="note-rename">
      <label htmlFor="my-bar-note-tab-title" className="sr-only">
        Nom de l'onglet
      </label>
      <input
        ref={field}
        id="my-bar-note-tab-title"
        value={title}
        maxLength={TITLE_MAX}
        autoComplete="off"
        onChange={(e) => setTitle(e.target.value)}
        onBlur={() => {
          if (skipBlur.current) {
            skipBlur.current = false;
            return;
          }
          commit();
        }}
        onKeyDown={(e) => {
          if (e.key === "Escape") {
            e.preventDefault();
            e.stopPropagation();
            skipBlur.current = true;
            onCancel();
          }
        }}
        aria-invalid={refusal ? true : undefined}
        aria-describedby={refusal ? "my-bar-note-tab-title-error" : undefined}
        className={`w-40 rounded border border-prune bg-surface px-2 py-0.5 text-[13px] font-semibold text-encre ${focus}`}
      />
      {refusal && (
        <p key={refusalKey} id="my-bar-note-tab-title-error" role="alert" className="m-0 mt-1 text-xs font-bold text-alerte">
          {refusal}
        </p>
      )}
    </form>
  );
}
