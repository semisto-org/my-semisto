import { useId, useState, type RefObject } from "react";
import { ApiError } from "../../api/client";
import {
  folderPath,
  useFoldersOrFile,
  useImportInLibrary,
  type LibraryItem,
} from "../../api/library";
import { SearchableList } from "../../ui/SearchableList";

// « Ranger dans la Bibliothèque » : un dossier, un document, un fichier ou un
// lien du coffre d'un projet part dans un dossier (ou sous-dossier) de la
// Bibliothèque du collectif, avec tout ce qu'il contient. Il quitte le projet :
// plus rien ne le relie à lui. Le choix du dossier se cherche dans tout l'arbre.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center rounded-full border border-encre/14 bg-white px-4 text-[15px] font-bold text-encre hover:bg-survol-liste aria-disabled:opacity-60 ${focus}`;
const mainButtonClass = `inline-flex min-h-11 items-center justify-center rounded-full bg-prune px-4 text-[15px] font-bold text-white hover:bg-prune-fonce aria-disabled:opacity-60 ${focus}`;

const reason = (e: unknown) => {
  const code = e instanceof ApiError ? e.code : "";
  if (code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire.";
  if (code === "bibliotheque_forbidden") return "La Bibliothèque est réservée aux membres actifs du collectif.";
  if (code === "import_refused") return "Cet élément ne peut pas être rangé là.";
  return "Le rangement n'a pas pu être fait.";
};

export function FileInLibrary({
  ids,
  nom: name,
  titre: title,
  onFinished,
  onCancel,
}: {
  ids: number[];
  // « ce document », « 3 éléments » : le texte du titre.
  nom: string;
  titre?: RefObject<HTMLHeadingElement | null>;
  // Après le rangement : ce qui est parti, et le dossier d'arrivée.
  onFinished: (ranges: LibraryItem[], folder: { id: number; chemin: string }) => void;
  onCancel: () => void;
}) {
  const id = useId();
  const field = `${id}-dossier`;
  const { data: folders, isLoading, error } = useFoldersOrFile();
  const importing = useImportInLibrary();
  const [choice, setChoice] = useState("");
  const [inProgress, setInProgress] = useState(false);
  const [errorText, setError] = useState<string | null>(null);

  const options = [
    { valeur: "", libelle: "Choisir un dossier" },
    ...(folders ?? []).map((d) => ({ valeur: String(d.id), libelle: folderPath(d) })),
  ];

  const file = async () => {
    if (inProgress) return;
    const target = folders?.find((d) => String(d.id) === choice);
    if (!target) {
      setError("Choisis le dossier de la Bibliothèque où ranger.");
      window.setTimeout(() => document.getElementById(field)?.focus());
      return;
    }
    if (ids.length === 0) {
      setError("Choisis au moins un élément.");
      return;
    }
    setError(null);
    setInProgress(true);
    const ranges: LibraryItem[] = [];
    let refusal: unknown = null;
    // Un à un : chaque élément part avec son contenu ; un refus n'empêche pas les autres.
    for (const recordingId of ids) {
      try {
        const r = await importing.mutateAsync({ recording_id: recordingId, parent_id: target.id });
        ranges.push(r.item);
      } catch (e) {
        refusal = e;
      }
    }
    setInProgress(false);
    if (ranges.length === 0) {
      setError(reason(refusal));
      return;
    }
    if (refusal) setError(`${ids.length - ranges.length} élément(s) n'ont pas pu être rangés. ${reason(refusal)}`);
    onFinished(ranges, { id: target.id, chemin: folderPath(target) });
  };

  return (
    <form
      aria-labelledby={`${id}-titre`}
      className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-white p-4"
      onSubmit={(e) => {
        e.preventDefault();
        void file();
      }}
    >
      <h2 id={`${id}-titre`} ref={title} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
        Ranger {name} dans la Bibliothèque
      </h2>
      <p className="m-0 text-sm text-encre-douce">
        L'élément quitte le projet avec tout ce qu'il contient et rejoint la Bibliothèque du collectif, ouverte à tous les membres actifs (sauf dossier restreint).
      </p>
      {isLoading ? (
        <p className="m-0 text-sm text-texte-discret">Chargement des dossiers…</p>
      ) : error ? (
        <p className="m-0 text-sm text-alerte">{reason(error)}</p>
      ) : (
        <SearchableList
          etiquette="Dossier de la Bibliothèque"
          visibleLabel="text-sm font-bold text-encre"
          options={options}
          valeur={choice}
          onChoose={(v) => {
            setChoice(v);
            setError(null);
          }}
          inputId={field}
          invalid={!!errorText && !choice}
          describedBy={errorText ? `${id}-erreur` : undefined}
          className="min-w-72"
          testId="ranger-dossier"
        />
      )}
      {errorText && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {errorText}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={inProgress || !!error || undefined} className={mainButtonClass}>
          {inProgress ? "Rangement…" : "Ranger dans la Bibliothèque"}
        </button>
        <button type="button" onClick={onCancel} className={buttonClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}
