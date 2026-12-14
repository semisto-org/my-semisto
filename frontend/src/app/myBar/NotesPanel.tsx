import { useRef } from "react";
import { useMyNotes } from "../../api/myNotes";
import { Pad, ReadOnlyPad, remembered } from "../../pages/MesNotes";
import { meta } from "./Panel";

// « Notes » of the My Bar: my personal note, the tab I left on « Mes notes »
// (else the first), written in place with the editor of that screen. It saves
// after a pause and when the panel closes, without leaving the page.

export function useNoteTab() {
  const notes = useMyNotes();
  const tabs = notes.data ?? [];
  const wanted = remembered();
  return { notes, tab: tabs.find((t) => t.id === wanted) ?? tabs[0] ?? null };
}

export function NotesPanel() {
  const { notes, tab } = useNoteTab();
  const discarded = useRef<number | null>(null);
  if (notes.isPending) return <p className={`${meta} mt-3`}>Chargement…</p>;
  if (notes.isError || !tab)
    return (
      <p role="alert" className="m-0 mt-3 text-sm text-ton-erreur">
        Impossible de charger ta note.
      </p>
    );
  return (
    <div className="mt-3 overflow-hidden rounded-champ border border-encre/12">
      {tab.editable_here ? <Pad tab={tab} discarded={discarded} height="min-h-[220px]" inPanel /> : <ReadOnlyPad tab={tab} height="min-h-[160px]" />}
    </div>
  );
}
