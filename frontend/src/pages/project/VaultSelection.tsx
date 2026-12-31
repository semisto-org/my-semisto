import { useEffect, useId, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { useArchiveSelection, useGroupAction, type GroupAction } from "../../api/documents";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { SearchableList } from "../../ui/SearchableList";
import { FileInLibrary } from "./FileInLibrary";

// Les gestes groupés d'un dossier « Docs & fichiers » (v1 `vault_items#bulk`,
// ISC-154) : déplacer, copier, renommer (un seul élément), colorer (les dossiers
// de la sélection), télécharger en zip (l'archive se prépare en arrière-plan,
// son lien apparaît dans le dossier), archiver, mettre à la corbeille.

const COLORS: [string, string][] = [
  ["", "Aucune couleur"],
  ["yellow", "Jaune"],
  ["orange", "Orange"],
  ["red", "Rouge"],
  ["pink", "Rose"],
  ["purple", "Violet"],
  ["blue", "Bleu"],
  ["green", "Vert"],
  ["brown", "Brun"],
];

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center rounded-full border border-encre/14 bg-white px-3 text-[15px] font-bold text-encre hover:bg-survol-liste aria-disabled:opacity-60 ${focus}`;

const n = (count: number, a: string, several: string, zero: string) => (count === 0 ? zero : count === 1 ? a : several.replace("%", String(count)));
const FEEDBACK: Record<GroupAction, (c: number) => string> = {
  trash: (c) => n(c, "1 élément mis à la corbeille.", "% éléments mis à la corbeille.", "Aucun élément mis à la corbeille."),
  archive: (c) => n(c, "1 élément archivé.", "% éléments archivés.", "Aucun élément archivé."),
  move: (c) => n(c, "1 élément déplacé.", "% éléments déplacés.", "Aucun élément déplacé : un dossier ne se range pas dans lui-même."),
  copy: (c) => n(c, "1 élément copié.", "% éléments copiés.", "Aucun élément copié : seuls les documents se copient."),
  rename: (c) => (c === 0 ? "Renommer demande un seul élément et un nom." : "Élément renommé."),
  color: (c) => n(c, "Couleur posée sur 1 dossier.", "Couleur posée sur % dossiers.", "Aucune couleur posée : seuls les dossiers en portent une."),
};

export type UploadTarget = { id: number; title: string };

export function SelectionBar({
  projectId,
  vaultId,
  hubId,
  ids,
  nbFolders,
  name,
  subfolders,
  parent,
  all,
  onAll,
  onFinished,
  onCancel,
  announce,
}: {
  projectId: number;
  vaultId: number;
  hubId: number;
  ids: number[];
  // Combien de dossiers dans la sélection (la couleur n'existe que sur eux).
  nbFolders: number;
  // Le titre du seul élément sélectionné, à proposer pour « Renommer ».
  name: string | null;
  subfolders: UploadTarget[];
  parent: UploadTarget | null;
  // Tout est-il déjà sélectionné ?
  all: boolean;
  onAll: () => void;
  // Après un geste réussi : la sélection est rendue, avec la phrase à dire.
  onFinished: (sentence: string) => void;
  onCancel: () => void;
  announce: (sentence: string) => void;
}) {
  const gesture = useGroupAction();
  const zip = useArchiveSelection(projectId);
  const id = useId();
  const [target, setTarget] = useState("");
  const [title, setTitle] = useState("");
  const [color, setColor] = useState("");
  const [confirm, setConfirm] = useState(false);
  const [toLibrary, setToLibrary] = useState(false);
  const [error, setError] = useState<{ sentence: string; field: "titre" | null } | null>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const trashButton = useRef<HTMLButtonElement>(null);
  // « Annuler » démonte la confirmation : le focus revient au bouton qui l'a ouverte.
  const returnFocus = useRef(false);
  const empty = ids.length === 0;

  // Le nom proposé suit la sélection : un seul élément, son nom actuel.
  useEffect(() => setTitle(name ?? ""), [name]);
  useEffect(() => {
    if (!confirm && returnFocus.current) {
      returnFocus.current = false;
      trashButton.current?.focus();
    }
  }, [confirm]);
  useEffect(() => {
    if (error && !error.field) alert.current?.focus();
  }, [error]);

  const options = [
    { value: "", label: "Ce dossier" },
    ...(parent ? [{ value: String(parent.id), label: `Dossier parent : ${parent.title}` }] : []),
    ...subfolders.map((d) => ({ value: String(d.id), label: d.title })),
  ];

  const launch = (action: GroupAction, more: { target?: number | null; title?: string; color?: string | null } = {}) => {
    if (gesture.isPending) return;
    if (empty) {
      setError({ sentence: "Choisis au moins un élément.", field: null });
      return;
    }
    setError(null);
    gesture.mutate(
      { vaultId, hubId, action, ids, ...more },
      {
        onSuccess: (r) => {
          setConfirm(false);
          onFinished(FEEDBACK[action](r.count));
        },
        onError: (e) => {
          setConfirm(false);
          const code = e instanceof ApiError ? e.code : "";
          setError({
            sentence:
              code === "read_only_project"
                ? "Tu lis ce projet sans pouvoir y écrire."
                : code === "empty_selection"
                  ? "Ces éléments ne sont plus dans ce dossier. Recharge la page."
                  : "Le geste n'a pas pu être fait. Rien n'a été changé.",
            field: null,
          });
        },
      },
    );
  };

  // « Télécharger en zip » : demande le droit d'écrire (la v1 cache la sélection au lecteur). La préparation est
  // dite tout de suite ; le lien signé arrive dans le dossier, relu jusqu'à ce
  // que l'archive soit prête.
  const download = () => {
    if (gesture.isPending || zip.isPending) return;
    if (empty) {
      setError({ sentence: "Choisis au moins un élément.", field: null });
      return;
    }
    setError(null);
    zip.mutate(
      { vaultId, ids },
      {
        onSuccess: (r) => onFinished(`${r.count === 1 ? "L'archive de 1 élément est" : `L'archive de ${r.count} éléments est`} en préparation : son lien apparaîtra dans ce dossier.`),
        onError: (e) => {
          const code = e instanceof ApiError ? e.code : "";
          setError({
            sentence:
              code === "empty_selection"
                ? "Ces éléments ne sont plus dans ce dossier. Recharge la page."
                : "L'archive n'a pas pu être demandée. Réessaie.",
            field: null,
          });
        },
      },
    );
  };

  const rename = () => {
    if (ids.length !== 1) {
      setError({ sentence: "Pour renommer, choisis un seul élément.", field: "titre" });
      titleField.current?.focus();
      return;
    }
    if (!title.trim()) {
      setError({ sentence: "Écris le nouveau nom.", field: "titre" });
      titleField.current?.focus();
      return;
    }
    launch("rename", { title: title.trim() });
  };

  return (
    <section aria-label="Actions sur la sélection" className="flex flex-col gap-3 rounded-xl border border-prune/20 bg-tuile-lavande/70 px-3 py-3 text-sm">
      <div className="flex flex-wrap items-center gap-3">
        <p className="m-0 font-bold text-encre" role="status">
          {ids.length === 0 ? "Aucun élément sélectionné" : ids.length === 1 ? "1 élément sélectionné" : `${ids.length} éléments sélectionnés`}
        </p>
        <button type="button" onClick={onAll} className={buttonClass}>
          {all ? "Tout désélectionner" : "Tout sélectionner"}
        </button>
        <button type="button" onClick={onCancel} className={buttonClass}>
          Annuler la sélection
        </button>
      </div>

      <div className="flex flex-wrap items-end gap-2">
        <SearchableList
          label="Dossier de destination"
          visibleLabel="text-sm font-bold text-encre"
          options={options}
          value={target}
          onChoose={setTarget}
          className="min-w-56"
        />
        <button type="button" aria-disabled={gesture.isPending || undefined} onClick={() => launch("move", { target: target ? Number(target) : null })} className={buttonClass}>
          Déplacer
        </button>
        <button type="button" aria-disabled={gesture.isPending || undefined} onClick={() => launch("copy", { target: target ? Number(target) : null })} className={buttonClass}>
          Copier
        </button>
      </div>

      {toLibrary ? (
        <FileInLibrary
          ids={ids}
          name={ids.length === 1 ? "l'élément sélectionné" : `les ${ids.length} éléments sélectionnés`}
          onCancel={() => setToLibrary(false)}
          onFinished={(ranges, folder) => {
            setToLibrary(false);
            onFinished(
              ranges.length === 1
                ? `1 élément rangé dans la Bibliothèque : ${folder.path}.`
                : `${ranges.length} éléments rangés dans la Bibliothèque : ${folder.path}.`,
            );
          }}
        />
      ) : (
        <div className="flex flex-wrap items-end gap-2">
          <button
            type="button"
            onClick={() => {
              if (empty) {
                setError({ sentence: "Choisis au moins un élément.", field: null });
                return;
              }
              setError(null);
              setToLibrary(true);
            }}
            className={buttonClass}
          >
            Ranger dans la Bibliothèque
          </button>
        </div>
      )}

      <div className="flex flex-wrap items-end gap-2">
        <div className="flex flex-col gap-1">
          <label htmlFor={`${id}-titre`} className="font-bold text-encre">
            Nouveau nom (1 élément)
          </label>
          <input
            id={`${id}-titre`}
            ref={titleField}
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            aria-invalid={error?.field === "titre" || undefined}
            aria-describedby={error?.field === "titre" ? `${id}-erreur` : undefined}
            className={`min-h-11 w-56 rounded-lg border border-filet-champ bg-white px-3 text-[15px] ${focus}`}
          />
        </div>
        <button type="button" aria-disabled={gesture.isPending || undefined} onClick={rename} className={buttonClass}>
          Renommer
        </button>
      </div>

      {nbFolders > 0 && (
        <div className="flex flex-wrap items-end gap-2">
          <SearchableList
            label="Couleur des dossiers"
            visibleLabel="text-sm font-bold text-encre"
            options={COLORS.map(([value, label]) => ({ value: value, label: label }))}
            value={color}
            onChoose={setColor}
            className="min-w-48"
          />
          <button type="button" aria-disabled={gesture.isPending || undefined} onClick={() => launch("color", { color: color || null })} className={buttonClass}>
            Colorer
          </button>
        </div>
      )}

      <div className="flex flex-wrap items-center gap-2">
        {!confirm && (
          <button type="button" aria-disabled={zip.isPending || undefined} onClick={download} className={buttonClass}>
            {zip.isPending ? "Préparation de l'archive…" : "Télécharger en zip"}
          </button>
        )}
        {confirm ? (
          <ConfirmationOnline
            text="Mettre les éléments sélectionnés à la corbeille ?"
            label="Mettre à la corbeille"
            danger
            sending={gesture.isPending}
            onConfirm={() => launch("trash")}
            onCancel={() => {
              returnFocus.current = true;
              setConfirm(false);
            }}
          />
        ) : (
          <>
            <button type="button" aria-disabled={gesture.isPending || undefined} onClick={() => launch("archive")} className={buttonClass}>
              Archiver
            </button>
            <button
              ref={trashButton}
              type="button"
              aria-disabled={gesture.isPending || undefined}
              onClick={() => {
                if (empty) {
                  setError({ sentence: "Choisis au moins un élément.", field: null });
                  return;
                }
                setError(null);
                setConfirm(true);
                announce("Confirme la mise à la corbeille.");
              }}
              className={buttonClass}
            >
              Mettre à la corbeille
            </button>
          </>
        )}
      </div>

      {error && (
        <p
          id={`${id}-erreur`}
          ref={alert}
          tabIndex={-1}
          role="alert"
          className="m-0 text-sm font-bold text-alerte focus:outline-none"
        >
          {error.sentence}
        </p>
      )}
    </section>
  );
}
