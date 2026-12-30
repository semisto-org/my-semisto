import { useEffect, useId, useMemo, useState } from "react";
import { Link } from "react-router";
import { useLibraryTrash, useFoldersOrFile, type FolderOrFile } from "../../api/library";
import { Icon } from "../../ui/Icon";

// L'arbre des dossiers, à gauche (comme les Documents de Claudy) : on déplie
// dossier par dossier, le dossier ouvert est surligné, et le chemin qui y mène
// est déplié d'office.
// Chaque dossier reçoit aussi des fichiers glissés depuis l'ordinateur (`data-drop-folder`) ;
// `cible` est celui qu'on survole.
export function LibraryTree({ currentId, cible: target = null, corbeille: trash = false }: { currentId: number | null; cible?: number | null; corbeille?: boolean }) {
  // Le nombre d'éléments dans la corbeille, comme dans la maquette.
  const discarded = useLibraryTrash().data?.length ?? 0;
  const { data: folders } = useFoldersOrFile();
  const root = folders?.find((d) => d.root);
  const byParent = useMemo(() => {
    const card = new Map<number, FolderOrFile[]>();
    for (const d of folders ?? []) {
      if (d.root || d.parent_id == null) continue;
      card.set(d.parent_id, [ ...(card.get(d.parent_id) ?? []), d ]);
    }
    return card;
  }, [folders]);

  // Les ancêtres du dossier ouvert : dépliés d'office, à chaque navigation.
  const [openIds, setOpen] = useState<Set<number>>(new Set());
  useEffect(() => {
    if (!folders) return;
    const byId = new Map(folders.map((d) => [ d.id, d ]));
    const path = new Set<number>();
    let current = currentId != null ? byId.get(currentId) : undefined;
    while (current && !current.root) {
      path.add(current.id);
      current = current.parent_id != null ? byId.get(current.parent_id) : undefined;
    }
    setOpen((before) => new Set([ ...before, ...path ]));
  }, [folders, currentId]);

  // Sur mobile, l'arbre se replie derrière un bouton : il répéterait la liste des
  // dossiers sur tout le premier écran. Il se referme quand on change de dossier.
  const [unfolded, setUnfolded] = useState(false);
  const contentId = useId();
  useEffect(() => setUnfolded(false), [currentId, trash]);

  const toggle = (id: number) =>
    setOpen((before) => {
      const continuation = new Set(before);
      if (continuation.has(id)) continuation.delete(id);
      else continuation.add(id);
      return continuation;
    });

  if (!root) return null;

  const branch = (parentId: number, depth: number) =>
    (byParent.get(parentId) ?? []).map((d) => {
      const children = byParent.get(d.id) ?? [];
      const open = openIds.has(d.id);
      const active = d.id === currentId;
      return (
        <li key={d.id}>
          <div
            data-drop-folder={d.id}
            className={`flex items-center rounded-lg ${target === d.id ? "outline-2 outline-prune" : ""}`}
            style={{ paddingLeft: depth * 14 }}
          >
            {children.length > 0 ? (
              <button
                type="button"
                onClick={() => toggle(d.id)}
                aria-expanded={open}
                aria-label={`${open ? "Replier" : "Déplier"} ${d.title}`}
                className="inline-flex h-8 w-6 shrink-0 items-center justify-center rounded text-texte-discret hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
              >
                <span className={`inline-flex transition-transform motion-reduce:transition-none ${open ? "rotate-90" : ""}`}>
                  <Icon name="chevronRight" size={14} />
                </span>
              </button>
            ) : (
              <span className="w-6 shrink-0" aria-hidden />
            )}
            <Link
              to={`/library/folders/${d.id}`}
              aria-current={active ? "page" : undefined}
              className={`flex min-h-9 min-w-0 flex-1 items-center gap-2 rounded-lg px-2 text-sm text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune ${active ? "bg-tuile-ble font-black hover:bg-tuile-ble" : ""}`}
            >
              <Icon name="folder" size={17} />
              <span className="min-w-0 flex-1 truncate">{d.title}</span>
              {d.restricted && (
                <span className="text-texte-discret" title="Accès restreint à des groupes">
                  <Icon name="cadenas" size={14} label="Accès restreint" />
                </span>
              )}
            </Link>
          </div>
          {open && children.length > 0 && <ul className="m-0 list-none p-0">{branch(d.id, depth + 1)}</ul>}
        </li>
      );
    });

  const activeRoot = root.id === currentId;
  return (
    <nav aria-label="Dossiers de la Bibliothèque" data-help="library-tree" className="w-full shrink-0 self-start rounded-2xl border border-encre/10 bg-white p-1.5 md:w-72 md:p-3">
      <button
        type="button"
        onClick={() => setUnfolded((v) => !v)}
        aria-expanded={unfolded}
        aria-controls={contentId}
        className="flex min-h-11 w-full items-center gap-2 rounded-xl px-3 text-left text-sm font-bold text-encre hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune md:hidden"
      >
        <Icon name="library" size={17} />
        <span className="flex-1">Parcourir les dossiers</span>
        <span className={`inline-flex text-texte-discret transition-transform motion-reduce:transition-none ${unfolded ? "rotate-90" : ""}`}>
          <Icon name="chevronRight" size={16} />
        </span>
      </button>
      <div id={contentId} className={`${unfolded ? "mt-1.5 border-t border-encre/10 p-1.5" : "hidden"} md:mt-0 md:block md:border-t-0 md:p-0`}>
        <Link
          to="/library"
          data-drop-folder={root.id}
          aria-current={activeRoot ? "page" : undefined}
          className={`flex min-h-9 items-center gap-2 rounded-lg px-2 text-sm text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune ${activeRoot ? "bg-tuile-ble font-black hover:bg-tuile-ble" : "font-bold"} ${target === root.id ? "outline-2 outline-prune" : ""}`}
        >
          <Icon name="library" size={17} />
          Toute la Bibliothèque
        </Link>
        <ul className="m-0 mt-1 list-none p-0">{branch(root.id, 0)}</ul>
        <div className="mt-2 border-t border-encre/10 pt-2">
          <Link
            to="/library/trash"
            aria-current={trash ? "page" : undefined}
            className={`flex min-h-9 items-center gap-2 rounded-lg px-2 text-sm text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune ${trash ? "bg-tuile-ble font-black hover:bg-tuile-ble" : ""}`}
          >
            <Icon name="trash" size={17} />
            <span className="flex-1">Corbeille</span>
            {discarded > 0 && <span className="text-xs font-bold text-texte-discret">{discarded}</span>}
          </Link>
        </div>
      </div>
    </nav>
  );
}
