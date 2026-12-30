import { useEffect, useRef, useState } from "react";

// Files dragged from the computer onto the Bibliothèque. The whole window is the
// target, so a near miss never makes the browser open the file: over a folder card
// (`data-drop-folder`) they go into that folder, anywhere else into the open one.
// A zone that already took the event (the Messagerie panel) keeps it.

export type DropTarget = { folderId: number | null };
export type DroppedFiles = { files: File[]; directories: string[] };

const carriesFiles = (e: DragEvent) => Array.from(e.dataTransfer?.types ?? []).includes("Files");

const targetOf = (e: DragEvent): DropTarget => {
  const card = e.target instanceof Element ? e.target.closest<HTMLElement>("[data-drop-folder]") : null;
  return { folderId: card ? Number(card.dataset.dropFolder) : null };
};

// A dropped directory comes as an unreadable File: told apart here, it is named, never sent.
function readDrop(transfer: DataTransfer): DroppedFiles {
  const directories = Array.from(transfer.items ?? [])
    .map((item) => item.webkitGetAsEntry?.())
    .filter((entry) => entry?.isDirectory)
    .map((entry) => entry!.name);
  return { files: Array.from(transfer.files).filter((f) => !directories.includes(f.name)), directories };
}

export function useFileDrop(active: boolean, onDrop: (target: DropTarget, dropped: DroppedFiles) => void) {
  const [target, setTarget] = useState<DropTarget | null>(null);
  const latest = useRef(onDrop);
  useEffect(() => {
    latest.current = onDrop;
  });

  useEffect(() => {
    if (!active) return;
    const over = (e: DragEvent) => {
      if (!carriesFiles(e)) return;
      if (e.defaultPrevented) return setTarget(null);
      e.preventDefault();
      e.dataTransfer!.dropEffect = "copy";
      const next = targetOf(e);
      setTarget((t) => (t && t.folderId === next.folderId ? t : next));
    };
    // No related target: the pointer left the window.
    const leave = (e: DragEvent) => {
      if (!e.relatedTarget) setTarget(null);
    };
    const drop = (e: DragEvent) => {
      setTarget(null);
      if (!carriesFiles(e) || e.defaultPrevented) return;
      e.preventDefault();
      latest.current(targetOf(e), readDrop(e.dataTransfer!));
    };
    window.addEventListener("dragover", over);
    window.addEventListener("dragleave", leave);
    window.addEventListener("drop", drop);
    return () => {
      window.removeEventListener("dragover", over);
      window.removeEventListener("dragleave", leave);
      window.removeEventListener("drop", drop);
      setTarget(null);
    };
  }, [active]);

  return target;
}
