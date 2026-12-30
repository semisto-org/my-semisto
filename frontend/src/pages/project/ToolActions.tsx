import { useEffect, useId, useRef, useState, type KeyboardEvent } from "react";
import { useKeepInViewport } from "../../ui/useKeepInViewport";
import { ApiError } from "../../api/client";
import { useRecordingAction, useRecordingActions } from "../../api/recordingActions";
import { copyText } from "./ItemActions";
import type { Announce } from "./RecordingThread";

// Tool-bar gestures from v1 (message board, card board, inbox, retrospectives):
// bookmark (also for readers) and « Copier le lien ». Both live behind a ··· menu
// at the top right of the header, same API routes as GestesDeLElement.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const item = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`;

export function ToolActions({ recordingId, hubId, announce }: { recordingId: number; hubId: number; announce: Announce }) {
  const query = useRecordingActions(recordingId, hubId);
  const action = useRecordingAction(recordingId);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const mark = query.data?.bookmarked;
  const trigger = useRef<HTMLButtonElement>(null);
  const list = useRef<HTMLDivElement>(null);
  useKeepInViewport(list, open);
  const idMenu = useId();

  useEffect(() => {
    if (!open) return;
    const outside = (e: MouseEvent) => {
      const target = e.target as Node;
      if (!list.current?.contains(target) && !trigger.current?.contains(target)) setOpen(false);
    };
    document.addEventListener("mousedown", outside);
    return () => document.removeEventListener("mousedown", outside);
  }, [open]);

  useEffect(() => {
    if (!open) return;
    const first = list.current?.querySelector<HTMLElement>('[role="menuitem"]');
    first?.focus();
  }, [open]);

  const close = () => {
    setOpen(false);
    trigger.current?.focus();
  };

  const items = () => [...(list.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  const onKey = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const go = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown") go(i + 1);
    else if (e.key === "ArrowUp") go(i - 1);
    else if (e.key === "Home") go(0);
    else if (e.key === "End") go(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      close();
    }
  };

  const bookmark = () => {
    if (action.isPending || typeof mark !== "boolean") return;
    setError(null);
    const wanted = !mark;
    setOpen(false);
    trigger.current?.focus();
    action.mutate(
      { hubId, chemin: "bookmark", method: wanted ? "POST" : "DELETE" },
      {
        onSuccess: () => announce(wanted ? "Signet posé." : "Signet retiré."),
        onError: (e) => setError(e instanceof ApiError && e.code === "impersonation_refused" ? "Ce geste se fait en son nom propre, pas pendant une prise d'identité." : "Le signet n'a pas pu être enregistré."),
      },
    );
  };

  const copy = () => {
    setOpen(false);
    trigger.current?.focus();
    copyText(window.location.href, announce);
  };

  return (
    <div className="flex flex-col items-end gap-2">
      <div className="relative">
        <button
          ref={trigger}
          type="button"
          aria-haspopup="menu"
          aria-expanded={open}
          aria-controls={open ? idMenu : undefined}
          aria-label="Plus d'actions"
          title="Plus d'actions"
          onClick={() => setOpen((o) => !o)}
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste ${focus}`}
        >
          <span aria-hidden="true">···</span>
        </button>
        {open && (
          <div
            ref={list}
            id={idMenu}
            role="menu"
            aria-label="Plus d'actions"
            onKeyDown={onKey}
            className="absolute right-0 top-full z-20 mt-1 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg"
          >
            {typeof mark === "boolean" && (
              <button type="button" role="menuitem" aria-pressed={mark} aria-disabled={action.isPending || undefined} onClick={bookmark} className={item}>
                {mark ? "Retirer le signet" : "Mettre un signet"}
              </button>
            )}
            <button type="button" role="menuitem" onClick={copy} className={item}>
              Copier le lien
            </button>
          </div>
        )}
      </div>
      {error && (
        <p role="alert" className="m-0 w-full text-right text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}
