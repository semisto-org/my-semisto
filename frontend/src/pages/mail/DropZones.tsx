import { useEffect, useState } from "react";
import { Icon, type IconName } from "../../ui/Icon";
import { isPicture } from "./pictures";

// Files held over the page: the editor says where they can be let go.

type Held = "pictures" | "files";

const hasFiles = (e: DragEvent) => !!e.dataTransfer?.types.includes("Files");

/** What comes from outside; a picture moved inside the text is not that. */
function useHeldFiles(): [Held | null, () => void] {
  const [held, setHeld] = useState<Held | null>(null);
  useEffect(() => {
    let inside = false;
    let timer = 0;
    const start = () => { inside = true; };
    const end = () => { inside = false; };
    // It keeps coming as long as they are there: its silence says they have left.
    const over = (e: DragEvent) => {
      if (inside || !hasFiles(e)) return;
      e.preventDefault();
      const items = [...(e.dataTransfer?.items ?? [])];
      // Some browsers only tell once they are dropped.
      setHeld(items.length && !items.some((i) => isPicture(i.type)) ? "files" : "pictures");
      window.clearTimeout(timer);
      timer = window.setTimeout(() => setHeld(null), 700);
    };
    // Beside the editor, the browser would open the file in the place of the app.
    const drop = (e: DragEvent) => {
      if (!inside && hasFiles(e)) e.preventDefault();
      setHeld(null);
    };
    const all = [["dragstart", start], ["dragend", end], ["dragover", over], ["drop", drop]] as const;
    all.forEach(([name, on]) => window.addEventListener(name, on as EventListener));
    return () => {
      window.clearTimeout(timer);
      all.forEach(([name, on]) => window.removeEventListener(name, on as EventListener));
    };
  }, []);
  return [held, () => setHeld(null)];
}

export function DropZones({ onAttach, onPlace }: { onAttach: (files: File[]) => void; onPlace: (files: File[]) => void }) {
  const [held, done] = useHeldFiles();
  if (!held) return null;
  const zone = (label: string, about: string, icon: IconName, onFiles: (files: File[]) => void) => <Zone label={label} about={about} icon={icon} onFiles={(files) => { done(); onFiles(files); }} />;
  return (
    <div data-testid="mail-drop" className="absolute inset-0 z-30 flex gap-2.5 rounded-[inherit] bg-white p-2.5">
      {held === "pictures" && zone("Dans le texte", "Les images se voient dans l'email", "image", onPlace)}
      {zone("En pièce jointe", held === "pictures" ? "À ouvrir ou à télécharger" : "Dépose tes fichiers ici", "trombone", onAttach)}
    </div>
  );
}

function Zone({ label, about, icon, onFiles }: { label: string; about: string; icon: IconName; onFiles: (files: File[]) => void }) {
  const [over, setOver] = useState(false);
  return (
    <div
      role="group"
      aria-label={label}
      onDragEnter={() => setOver(true)}
      onDragLeave={() => setOver(false)}
      onDrop={(e) => {
        e.preventDefault();
        onFiles([...e.dataTransfer.files]);
      }}
      className={`flex min-w-0 flex-1 flex-col items-center justify-center gap-1 rounded-xl border-2 border-dashed px-3 text-center ${over ? "border-prune bg-tuile-lavande" : "border-encre/20"}`}
    >
      <span className="pointer-events-none flex flex-col items-center gap-1">
        <span className="mb-1 text-prune"><Icon name={icon} size={26} /></span>
        <strong className="text-corps font-black text-encre">{label}</strong>
        <span className="text-secondaire text-encre-douce">{about}</span>
      </span>
    </div>
  );
}
