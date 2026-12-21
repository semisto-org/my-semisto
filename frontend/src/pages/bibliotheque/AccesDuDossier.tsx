import { useId, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useAccesDossier, useGroupesBibliotheque, type DossierBibliotheque } from "../../api/bibliotheque";

// Qui voit un dossier de la Bibliothèque. Par défaut, tous les membres actifs
// du collectif ; restreint, seulement les membres des groupes choisis (et ce
// qu'il contient avec lui). Un sous-dossier garde la restriction de ses
// parents : il peut se fermer davantage, jamais se rouvrir.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full bg-prune px-4 text-bouton font-bold text-white hover:bg-prune-fonce aria-disabled:opacity-60 md:min-h-9 ${focus}`;
const boutonSecondaire = `inline-flex min-h-11 items-center justify-center rounded-full border border-encre/20 bg-white px-4 text-bouton font-bold text-encre hover:bg-canevas md:min-h-9 ${focus}`;

const liste = (noms: string[]) => (noms.length <= 1 ? noms.join("") : `${noms.slice(0, -1).join(", ")} et ${noms[noms.length - 1]}`);

export function AccesDuDossier({ dossier }: { dossier: DossierBibliotheque }) {
  const [ouvert, setOuvert] = useState(false);
  const restreint = dossier.groups.length > 0;
  const herite = dossier.inherited_restriction ?? null;

  return (
    <section aria-label="Accès au dossier" data-help="library-access" className="mb-6 rounded-2xl border border-encre/10 bg-white px-4 py-3 shadow-sm">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="min-w-0 text-sm text-encre">
          <p className="m-0">
            <span className="font-bold">Accès : </span>
            {restreint ? (
              <>réservé aux membres de {liste(dossier.groups.map((g) => `« ${g.name} »`))}</>
            ) : herite ? (
              <>comme son dossier parent</>
            ) : (
              <>tous les membres actifs du collectif</>
            )}
          </p>
          {herite && (
            <p className="m-0 mt-1 text-texte-discret">
              Le dossier{" "}
              <Link to={`/bibliotheque/dossiers/${herite.folder.id}`} className="text-prune underline-offset-2 hover:underline">
                {herite.folder.title}
              </Link>{" "}
              est réservé à {liste(herite.groups.map((g) => `« ${g.name} »`))} : cette restriction vaut aussi ici.
            </p>
          )}
        </div>
        {dossier.writable && !ouvert && (
          <button type="button" className={boutonSecondaire} aria-expanded={false} onClick={() => setOuvert(true)}>
            Modifier les accès
          </button>
        )}
      </div>
      {ouvert && <FormulaireAcces dossier={dossier} onFermer={() => setOuvert(false)} />}
    </section>
  );
}

function FormulaireAcces({ dossier, onFermer }: { dossier: DossierBibliotheque; onFermer: () => void }) {
  const id = useId();
  const { data: groupes, isLoading, error } = useGroupesBibliotheque();
  const enregistrer = useAccesDossier();
  const [mode, setMode] = useState<"tous" | "groupes">(dossier.groups.length > 0 ? "groupes" : "tous");
  const [choisis, setChoisis] = useState<number[]>(dossier.groups.map((g) => g.id));
  const [erreur, setErreur] = useState<string | null>(null);

  const valider = () => {
    if (enregistrer.isPending) return;
    const ids = mode === "tous" ? [] : choisis;
    if (mode === "groupes" && ids.length === 0) {
      setErreur("Coche au moins un groupe.");
      return;
    }
    if (mode === "groupes" && groupes && !groupes.some((g) => g.member && ids.includes(g.id))) {
      setErreur("Coche au moins un groupe dont tu fais partie : sinon tu perdrais toi-même l'accès à ce dossier.");
      return;
    }
    setErreur(null);
    enregistrer.mutate(
      { id: dossier.id, group_ids: ids },
      {
        onSuccess: onFermer,
        onError: (e) => {
          const code = e instanceof ApiError ? e.code : "";
          setErreur(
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
        valider();
      }}
    >
      <h2 id={`${id}-titre`} className="m-0 text-base font-black text-encre">
        Qui peut voir « {dossier.title} » ?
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
          ) : !groupes?.length ? (
            <p className="m-0 text-sm text-texte-discret">
              Le collectif n'a encore aucun groupe.{" "}
              <Link to="/hub/reglages/groupes" className="text-prune underline-offset-2 hover:underline">
                Créer un groupe
              </Link>
            </p>
          ) : (
            <ul className="m-0 grid list-none gap-1 p-0 sm:grid-cols-2">
              {groupes.map((g) => (
                <li key={g.id}>
                  <label className="flex min-h-11 items-center gap-2 rounded-lg px-2 text-sm text-encre hover:bg-white md:min-h-9">
                    <input
                      type="checkbox"
                      checked={choisis.includes(g.id)}
                      onChange={(e) => {
                        setErreur(null);
                        setChoisis((cur) => (e.target.checked ? [ ...cur, g.id ] : cur.filter((x) => x !== g.id)));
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

      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" className={bouton} aria-disabled={enregistrer.isPending || undefined}>
          {enregistrer.isPending ? "Enregistrement…" : "Enregistrer les accès"}
        </button>
        <button type="button" className={boutonSecondaire} onClick={onFermer}>
          Annuler
        </button>
      </div>
    </form>
  );
}
