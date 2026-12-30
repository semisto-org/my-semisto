import { useId, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useFolderAccess, useLibraryGroups, type LibraryFolder } from "../../api/library";

// Qui voit un dossier de la Bibliothèque. Par défaut, tous les membres actifs
// du collectif ; restreint, seulement les membres des groupes choisis (et ce
// qu'il contient avec lui). Un sous-dossier garde la restriction de ses
// parents : il peut se fermer davantage, jamais se rouvrir.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center rounded-full bg-prune px-4 text-bouton font-bold text-white hover:bg-prune-fonce aria-disabled:opacity-60 md:min-h-9 ${focus}`;
const secondaryButtonClass = `inline-flex min-h-11 items-center justify-center rounded-full border border-encre/20 bg-white px-4 text-bouton font-bold text-encre hover:bg-canevas md:min-h-9 ${focus}`;

const list = (names: string[]) => (names.length <= 1 ? names.join("") : `${names.slice(0, -1).join(", ")} et ${names[names.length - 1]}`);

export function FolderAccess({ dossier: folder }: { dossier: LibraryFolder }) {
  const [open, setOpen] = useState(false);
  const restricted = folder.groups.length > 0;
  const herite = folder.inherited_restriction ?? null;

  return (
    <section aria-label="Accès au dossier" data-help="library-access" className="mb-6 rounded-2xl border border-encre/10 bg-white px-4 py-3 shadow-sm">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="min-w-0 text-sm text-encre">
          <p className="m-0">
            <span className="font-bold">Accès : </span>
            {restricted ? (
              <>réservé aux membres de {list(folder.groups.map((g) => `« ${g.name} »`))}</>
            ) : herite ? (
              <>comme son dossier parent</>
            ) : (
              <>tous les membres actifs du collectif</>
            )}
          </p>
          {herite && (
            <p className="m-0 mt-1 text-texte-discret">
              Le dossier{" "}
              <Link to={`/library/folders/${herite.folder.id}`} className="text-prune underline-offset-2 hover:underline">
                {herite.folder.title}
              </Link>{" "}
              est réservé à {list(herite.groups.map((g) => `« ${g.name} »`))} : cette restriction vaut aussi ici.
            </p>
          )}
        </div>
        {folder.writable && !open && (
          <button type="button" className={secondaryButtonClass} aria-expanded={false} onClick={() => setOpen(true)}>
            Modifier les accès
          </button>
        )}
      </div>
      {open && <AccessForm dossier={folder} onClose={() => setOpen(false)} />}
    </section>
  );
}

function AccessForm({ dossier: folder, onClose }: { dossier: LibraryFolder; onClose: () => void }) {
  const id = useId();
  const { data: groups, isLoading, error } = useLibraryGroups();
  const save = useFolderAccess();
  const [mode, setMode] = useState<"tous" | "groupes">(folder.groups.length > 0 ? "groupes" : "tous");
  const [chosen, setChosen] = useState<number[]>(folder.groups.map((g) => g.id));
  const [errorText, setError] = useState<string | null>(null);

  const validate = () => {
    if (save.isPending) return;
    const ids = mode === "tous" ? [] : chosen;
    if (mode === "groupes" && ids.length === 0) {
      setError("Coche au moins un groupe.");
      return;
    }
    if (mode === "groupes" && groups && !groups.some((g) => g.member && ids.includes(g.id))) {
      setError("Coche au moins un groupe dont tu fais partie : sinon tu perdrais toi-même l'accès à ce dossier.");
      return;
    }
    setError(null);
    save.mutate(
      { id: folder.id, group_ids: ids },
      {
        onSuccess: onClose,
        onError: (e) => {
          const code = e instanceof ApiError ? e.code : "";
          setError(
            code === "would_lock_you_out"
              ? "Coche au moins un groupe dont tu fais partie : sinon tu perdrais toi-même l'accès à ce dossier."
              : "Les accès n'ont pas pu être enregistrés. Rien n'a été changé.",
          );
        },
      },
    );
  };

  return (
    <form
      className="mt-4 flex flex-col gap-4 border-t border-encre/10 pt-4"
      aria-labelledby={`${id}-titre`}
      onSubmit={(e) => {
        e.preventDefault();
        validate();
      }}
    >
      <h2 id={`${id}-titre`} className="m-0 text-base font-black text-encre">
        Qui peut voir « {folder.title} » ?
      </h2>
      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
        <legend className="sr-only">Accès au dossier</legend>
        <label className="flex items-start gap-2 text-sm text-encre">
          <input type="radio" name={`${id}-mode`} className="mt-1" checked={mode === "tous"} onChange={() => setMode("tous")} />
          <span>
            <span className="font-bold">Tous les membres actifs</span>
            <span className="block text-texte-discret">Le dossier est ouvert à tout le collectif.</span>
          </span>
        </label>
        <label className="flex items-start gap-2 text-sm text-encre">
          <input type="radio" name={`${id}-mode`} className="mt-1" checked={mode === "groupes"} onChange={() => setMode("groupes")} />
          <span>
            <span className="font-bold">Seulement certains groupes</span>
            <span className="block text-texte-discret">Seuls leurs membres voient ce dossier, ses sous-dossiers et tout ce qu'il contient.</span>
          </span>
        </label>
      </fieldset>

      {mode === "groupes" && (
        <fieldset className="m-0 flex flex-col gap-2 rounded-xl border border-encre/10 bg-canevas p-3">
          <legend className="px-1 text-sm font-bold text-encre">Groupes</legend>
          {isLoading ? (
            <p className="m-0 text-sm text-texte-discret">Chargement des groupes…</p>
          ) : error ? (
            <p className="m-0 text-sm text-alerte">Les groupes n'ont pas pu être chargés.</p>
          ) : !groups?.length ? (
            <p className="m-0 text-sm text-texte-discret">
              Le collectif n'a encore aucun groupe.{" "}
              <Link to="/hub/settings/groups" className="text-prune underline-offset-2 hover:underline">
                Créer un groupe
              </Link>
            </p>
          ) : (
            <ul className="m-0 grid list-none gap-1 p-0 sm:grid-cols-2">
              {groups.map((g) => (
                <li key={g.id}>
                  <label className="flex min-h-11 items-center gap-2 rounded-lg px-2 text-sm text-encre hover:bg-white md:min-h-9">
                    <input
                      type="checkbox"
                      checked={chosen.includes(g.id)}
                      onChange={(e) => {
                        setError(null);
                        setChosen((cur) => (e.target.checked ? [ ...cur, g.id ] : cur.filter((x) => x !== g.id)));
                      }}
                    />
                    <span className="min-w-0 flex-1">
                      <span className="font-semibold">{g.name}</span>{" "}
                      <span className="text-texte-discret">
                        · {g.members_count} {g.members_count > 1 ? "personnes" : "personne"}
                        {g.member ? " · tu en fais partie" : ""}
                      </span>
                    </span>
                  </label>
                </li>
              ))}
            </ul>
          )}
        </fieldset>
      )}

      {errorText && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {errorText}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" className={buttonClass} aria-disabled={save.isPending || undefined}>
          {save.isPending ? "Enregistrement…" : "Enregistrer les accès"}
        </button>
        <button type="button" className={secondaryButtonClass} onClick={onClose}>
          Annuler
        </button>
      </div>
    </form>
  );
}
