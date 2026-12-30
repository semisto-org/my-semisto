import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { ApiError } from "../../api/client";
import { folderPath, useFoldersOrFile, type LibraryItem } from "../../api/library";
import { Button } from "../../ui/Button";
import { Icon, type IconName } from "../../ui/Icon";
import { SearchableList } from "../../ui/SearchableList";

// Les gestes sur les éléments de la Bibliothèque, d'après les Documents de
// Claudy : le menu ⋯ d'un élément, la barre de sélection, les panneaux
// « Renommer » et « Déplacer vers… », et le glisser d'un élément sur un dossier.

export type Action = "renommer" | "deplacer" | "lien" | "corbeille";

export const refusalReason = (e: unknown) => {
  const code = e instanceof ApiError ? e.code : "";
  if (code === "bibliotheque_forbidden") return "Tu n'as pas accès à ce dossier.";
  if (code === "root_untouchable") return "La racine de la Bibliothèque ne se renomme pas.";
  if (code === "empty_selection") return "Rien à télécharger : les dossiers restreints n'entrent pas dans une archive.";
  return "Le geste n'a pas pu être fait. Réessaie.";
};

// Le menu ⋯ d'un élément. Se ferme à Échap, au clic ailleurs et après un choix.
export function ItemMenu({ item, onAction }: { item: LibraryItem; onAction: (g: Action, item: LibraryItem) => void }) {
  const [open, setOpen] = useState(false);
  const root = useRef<HTMLSpanElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const menuId = useId();

  useEffect(() => {
    if (!open) return;
    const outside = (e: MouseEvent) => {
      if (!root.current?.contains(e.target as Node)) setOpen(false);
    };
    const key = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        setOpen(false);
        button.current?.focus();
      }
    };
    document.addEventListener("mousedown", outside);
    document.addEventListener("keydown", key);
    return () => {
      document.removeEventListener("mousedown", outside);
      document.removeEventListener("keydown", key);
    };
  }, [open]);

  const choose = (g: Action) => {
    setOpen(false);
    onAction(g, item);
  };
  const download = item.type === "upload" ? item.file?.download_url : null;

  return (
    <span ref={root} className="relative shrink-0">
      <button
        ref={button}
        type="button"
        aria-label={`Actions sur ${item.title}`}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? menuId : undefined}
        onClick={(e) => {
          e.preventDefault();
          e.stopPropagation();
          setOpen((v) => !v);
        }}
        className="inline-flex h-10 w-10 items-center justify-center rounded-full text-encre hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
      >
        <Icon name="points" size={18} />
      </button>
      {open && (
        <span id={menuId} role="menu" className="absolute right-0 top-11 z-30 block w-60 rounded-2xl border border-encre/10 bg-white p-1.5 text-left shadow-lg">
          {download && (
            <a
              role="menuitem"
              href={download}
              onClick={() => setOpen(false)}
              className="flex min-h-10 w-full items-center gap-2 rounded-xl px-3 text-sm font-bold text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
            >
              <Icon name="download" size={17} />
              Télécharger
            </a>
          )}
          <MenuChoice icon="pencil" onClick={() => choose("renommer")}>Renommer</MenuChoice>
          <MenuChoice icon="move" onClick={() => choose("deplacer")}>Déplacer vers…</MenuChoice>
          <MenuChoice icon="copy" onClick={() => choose("lien")}>Copier le lien</MenuChoice>
          <span className="my-1 block border-t border-encre/10" />
          <MenuChoice icon="trash" danger onClick={() => choose("corbeille")}>Mettre à la corbeille</MenuChoice>
        </span>
      )}
    </span>
  );
}

export function MenuChoice({ icon, onClick, danger = false, children }: { icon: IconName; onClick: () => void; danger?: boolean; children: ReactNode }) {
  return (
    <button
      type="button"
      role="menuitem"
      onClick={(e) => {
        e.preventDefault();
        e.stopPropagation();
        onClick();
      }}
      className={`flex min-h-10 w-full items-center gap-2 rounded-xl px-3 text-left text-sm font-bold hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune ${danger ? "text-alerte" : "text-encre"}`}
    >
      <Icon name={icon} size={17} />
      {children}
    </button>
  );
}

// Une case à cocher ronde, posée sur une ligne.
export function ChoiceCheckbox({ item, choisi: chosen, onToggle }: { item: LibraryItem; choisi: boolean; onToggle: (id: number) => void }) {
  return (
    <input
      type="checkbox"
      aria-label={`Choisir ${item.title}`}
      checked={chosen}
      onChange={() => onToggle(item.id)}
      onClick={(e) => e.stopPropagation()}
      className="h-5 w-5 shrink-0 cursor-pointer accent-prune"
    />
  );
}

// En bas de l'écran tant qu'au moins un élément est choisi.
export function SelectionBar({
  nombre: number,
  busy,
  onMove,
  onDownload,
  onDiscard,
  onEmpty,
}: {
  nombre: number;
  busy: boolean;
  onMove: () => void;
  onDownload: () => void;
  onDiscard: () => void;
  onEmpty: () => void;
}) {
  return (
    <div
      role="region"
      aria-label="Sélection"
      className="sticky top-4 z-20 mb-6 flex flex-wrap items-center gap-2 rounded-2xl bg-encre px-4 py-2.5 text-white shadow-lg"
    >
      <span className="mr-auto text-sm font-black">
        {number} élément{number > 1 ? "s" : ""} choisi{number > 1 ? "s" : ""}
      </span>
      <BarButton icon="move" onClick={onMove} disabled={busy}>Déplacer vers…</BarButton>
      <BarButton icon="download" onClick={onDownload} disabled={busy}>Télécharger (zip)</BarButton>
      <BarButton icon="trash" onClick={onDiscard} disabled={busy} danger>Corbeille</BarButton>
      <button
        type="button"
        onClick={onEmpty}
        className="ml-2 min-h-10 rounded-full px-2 text-sm font-bold text-white underline underline-offset-2 hover:text-white/80 focus-visible:outline-2 focus-visible:outline-white"
      >
        Tout désélectionner
      </button>
    </div>
  );
}

function BarButton({ icon, onClick, disabled, danger, children }: { icon: IconName; onClick: () => void; disabled?: boolean; danger?: boolean; children: string }) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={disabled}
      className={`inline-flex min-h-9 items-center gap-1.5 rounded-full bg-white px-3.5 text-sm font-bold hover:bg-canevas focus-visible:outline-2 focus-visible:outline-white disabled:opacity-60 ${danger ? "text-alerte" : "text-encre"}`}
    >
      <Icon name={icon} size={16} />
      {children}
    </button>
  );
}

// « Renommer » : un panneau au-dessus de la liste, le champ prêt à écrire.
export function RenamePanel({
  item,
  envoi: sending,
  erreur: error,
  onValidate,
  onCancel,
}: {
  item: { id: number; title: string; type?: string };
  envoi: boolean;
  erreur: string | null;
  onValidate: (title: string) => void;
  onCancel: () => void;
}) {
  const id = useId();
  const [title, setTitle] = useState(item.title);
  const field = useRef<HTMLInputElement>(null);
  useEffect(() => {
    const c = field.current;
    if (!c) return;
    c.focus();
    // Le nom d'un fichier se choisit sans son extension, comme dans le Finder.
    const point = item.type === "upload" ? item.title.lastIndexOf(".") : -1;
    c.setSelectionRange(0, point > 0 ? point : item.title.length);
  }, [item]);
  return (
    <form
      aria-labelledby={`${id}-titre`}
      onSubmit={(e) => {
        e.preventDefault();
        if (title.trim()) onValidate(title.trim());
      }}
      onKeyDown={(e) => {
        if (e.key === "Escape") onCancel();
      }}
      className="mb-6 rounded-2xl border border-encre/10 bg-white p-4 shadow-sm"
    >
      <p id={`${id}-titre`} className="m-0 mb-3 font-bold text-encre">
        Renommer « {item.title} »
      </p>
      <label className="mb-3 block text-sm font-medium text-encre">
        Nouveau nom
        <input ref={field} className="mt-1 w-full rounded-lg border border-encre/20 px-3 py-2" value={title} onChange={(e) => setTitle(e.target.value)} required />
      </label>
      {error && (
        <p role="alert" className="m-0 mb-3 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex gap-2">
        <Button type="submit" variant="primary" disabled={sending || !title.trim()}>
          {sending ? "Enregistrement…" : "Renommer"}
        </Button>
        <Button onClick={onCancel}>Annuler</Button>
      </div>
    </form>
  );
}

// « Déplacer vers… » : le dossier d'arrivée se cherche dans tout l'arbre. Le
// dossier ouvert et les dossiers déplacés (avec ce qu'ils contiennent) ne sont pas proposés.
export function MovePanel({
  nom: name,
  ids,
  currentFolder,
  envoi: sending,
  erreur: error,
  onValidate,
  onCancel,
}: {
  nom: string;
  ids: number[];
  currentFolder: number;
  envoi: boolean;
  erreur: string | null;
  onValidate: (folderId: number) => void;
  onCancel: () => void;
}) {
  const id = useId();
  const { data: folders, isLoading } = useFoldersOrFile();
  const [choice, setChoice] = useState("");
  const [missing, setMissing] = useState(false);
  const excluded = new Set<number>(ids);
  // Un dossier déplacé emmène ses sous-dossiers : aucun d'eux n'est une arrivée possible.
  for (const d of folders ?? []) if (d.parent_id != null && excluded.has(d.parent_id)) excluded.add(d.id);
  const options = [
    { valeur: "", libelle: "Choisir un dossier" },
    ...(folders ?? []).filter((d) => d.id !== currentFolder && !excluded.has(d.id)).map((d) => ({ valeur: String(d.id), libelle: folderPath(d) })),
  ];
  return (
    <form
      aria-labelledby={`${id}-titre`}
      onSubmit={(e) => {
        e.preventDefault();
        if (!choice) return setMissing(true);
        onValidate(Number(choice));
      }}
      className="mb-6 flex flex-col gap-3 rounded-2xl border border-encre/10 bg-white p-4 shadow-sm"
    >
      <p id={`${id}-titre`} className="m-0 font-bold text-encre">
        Déplacer {name} vers…
      </p>
      {isLoading ? (
        <p className="m-0 text-sm text-texte-discret">Chargement des dossiers…</p>
      ) : (
        <SearchableList
          etiquette="Dossier d'arrivée"
          visibleLabel="text-sm font-bold text-encre"
          options={options}
          valeur={choice}
          onChoose={(v) => {
            setChoice(v);
            setMissing(false);
          }}
          inputId={`${id}-dossier`}
          invalid={missing}
          className="min-w-72"
          testId="deplacer-dossier"
        />
      )}
      {(missing || error) && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {missing ? "Choisis le dossier d'arrivée." : error}
        </p>
      )}
      <div className="flex gap-2">
        <Button type="submit" variant="primary" disabled={sending}>
          {sending ? "Déplacement…" : "Déplacer"}
        </Button>
        <Button onClick={onCancel}>Annuler</Button>
      </div>
    </form>
  );
}

// Glisser des éléments de la liste sur un dossier (rangée ou arbre, `data-drop-folder`).
// Le type maison les distingue des fichiers venus de l'ordinateur (`useFileDrop`).
export const DRAGGED_TYPE = "application/x-semisto-bibliotheque";

const itemGate = (e: DragEvent) => Array.from(e.dataTransfer?.types ?? []).includes(DRAGGED_TYPE);
const folderUnder = (e: DragEvent) => {
  const target = e.target instanceof Element ? e.target.closest<HTMLElement>("[data-drop-folder]") : null;
  return target ? Number(target.dataset.dropFolder) : null;
};

export function useDragToFolder(active: boolean, forbidden: (folderId: number) => boolean, onUpload: (folderId: number, ids: number[]) => void) {
  const [target, setTarget] = useState<number | null>(null);
  const last = useRef({ forbidden, onUpload });
  useEffect(() => {
    last.current = { forbidden, onUpload };
  });
  useEffect(() => {
    if (!active) return;
    const hover = (e: DragEvent) => {
      if (!itemGate(e)) return;
      const id = folderUnder(e);
      if (id === null || last.current.forbidden(id)) return setTarget(null);
      e.preventDefault();
      e.dataTransfer!.dropEffect = "move";
      setTarget(id);
    };
    const end = () => setTarget(null);
    const upload = (e: DragEvent) => {
      setTarget(null);
      if (!itemGate(e)) return;
      const id = folderUnder(e);
      if (id === null || last.current.forbidden(id)) return;
      e.preventDefault();
      try {
        const ids = JSON.parse(e.dataTransfer!.getData(DRAGGED_TYPE)) as number[];
        if (Array.isArray(ids) && ids.length) last.current.onUpload(id, ids);
      } catch {
        // Un glisser venu d'ailleurs : rien à faire.
      }
    };
    window.addEventListener("dragover", hover);
    window.addEventListener("dragend", end);
    window.addEventListener("drop", upload);
    return () => {
      window.removeEventListener("dragover", hover);
      window.removeEventListener("dragend", end);
      window.removeEventListener("drop", upload);
    };
  }, [active]);
  return target;
}
