import { useEffect, useRef, useState, type FormEvent } from "react";
import {
  useCreateFinancialCategory,
  useEditFinancialCategory,
  useFinancialCategorySettings,
  type FinancialCategory,
  type CategorySide,
} from "../../api/hubSettingsScreens";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, reason, useHubAdmin, useRefusal } from "./SettingsLayout";

// Les « Catégories comptables » des Réglages du hub, d'après l'écran v1
// `/hub_settings/finance_categories` (#387) : le référentiel des dépenses et des
// recettes du hub. On renomme une catégorie (les pièces déjà encodées suivent),
// on change son côté, on l'active ou la désactive (le libellé reste sur les
// pièces), on en ajoute une en bas de la liste. Admins du hub, SANS la lentille
// Administratif : qui l'a ouvre l'écran complet de l'Administratif (ordonner,
// supprimer, rattacher), qui offre plus que cette page.

const SIDES: { cote: CategorySide; libelle: string }[] = [
  { cote: "expense", libelle: "Dépenses" },
  { cote: "revenue", libelle: "Recettes" },
  { cote: "both", libelle: "Les deux" },
];

const sideLabel = (c: CategorySide) => SIDES.find((x) => x.cote === c)?.libelle ?? c;

export function FinancialCategories() {
  const admin = useHubAdmin();
  const query = useFinancialCategorySettings(admin === true);
  const [announcement, setAnnouncement] = useState("");

  return (
    <SettingsFrame titre="Catégories comptables" screen="finance_categories" admin={admin} query={query}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {announcement}
          </p>
          <section aria-labelledby="categories-financieres-liste" className="flex flex-col gap-3">
            <h2 id="categories-financieres-liste" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
              Catégories du hub <span className="font-normal text-texte-discret">({d.categories.length})</span>
            </h2>
            <p className="m-0 text-sm text-texte-discret">
              Le référentiel des catégories des dépenses et des recettes du hub. Il alimente la saisie : une catégorie hors liste reste possible. Renommer une
              catégorie renomme aussi les pièces qui la portent.
            </p>
            {d.categories.length === 0 ? (
              <p className="m-0 text-encre-douce" data-testid="categories-financieres-vide">
                Aucune catégorie pour l'instant. Ajoute la première ci-dessous.
              </p>
            ) : (
              <ul className="m-0 flex list-none flex-col gap-3 p-0" data-testid="finance-categories-list">
                {d.categories.map((c) => (
                  <Row key={c.id} categorie={c} announce={setAnnouncement} />
                ))}
              </ul>
            )}
          </section>
          <Add announce={setAnnouncement} />
        </>
      )}
    </SettingsFrame>
  );
}

function Row({ categorie: category, announce }: { categorie: FinancialCategory; announce: (t: string) => void }) {
  const edit = useEditFinancialCategory();
  const [name, setName] = useState(category.libelle);
  const nameId = `categorie-${category.id}-nom`;
  const sideId = `categorie-${category.id}-cote`;
  const { set: setError, mark, message } = useRefusal(`${nameId}-erreur`);
  useEffect(() => setName(category.libelle), [category.libelle]);

  const rename = (e: FormEvent) => {
    e.preventDefault();
    if (edit.isPending) return;
    const n = name.trim();
    if (!n) {
      setError("Nom de la catégorie : à remplir.", nameId);
      return;
    }
    if (n === category.libelle) return;
    setError(null);
    announce("");
    edit.mutate(
      { id: category.id, label: n },
      {
        onSuccess: () => announce(`Catégorie renommée en « ${n} ».`),
        onError: (x) => setError(`Pas renommée : ${reason(x, "réessaie.")}`, nameId),
      },
    );
  };

  const changeAside = (side: CategorySide) => {
    if (edit.isPending || side === category.cote) return;
    setError(null);
    announce("");
    edit.mutate(
      { id: category.id, kind: side },
      {
        onSuccess: () => announce(`« ${category.libelle} » : ${sideLabel(side).toLowerCase()}.`),
        onError: (x) => setError(`Côté pas changé : ${reason(x, "réessaie.")}`, sideId),
      },
    );
  };

  const toggle = () => {
    if (edit.isPending) return;
    setError(null);
    announce("");
    edit.mutate(
      { id: category.id, enabled: !category.actif },
      {
        onSuccess: () => announce(category.actif ? `Catégorie « ${category.libelle} » désactivée.` : `Catégorie « ${category.libelle} » activée.`),
        onError: () => setError("L'état de la catégorie n'a pas changé : réessaie."),
      },
    );
  };

  return (
    <li className={`${cardClass} flex flex-col gap-3 p-4`} data-testid="finance-category-row">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex min-w-0 flex-col">
          <span className="break-words text-lg font-bold text-encre">{category.libelle}</span>
          <span className={`text-sm font-bold ${category.actif ? "text-ton-succes" : "text-texte-discret"}`}>{category.actif ? "Activée" : "Désactivée"}</span>
        </div>
        <button
          type="button"
          onClick={toggle}
          aria-disabled={edit.isPending || undefined}
          aria-label={`${category.actif ? "Désactiver" : "Activer"} la catégorie ${category.libelle}`}
          className={`${buttonClass} border border-encre/10 text-encre hover:bg-survol-liste`}
        >
          {category.actif ? "Désactiver" : "Activer"}
        </button>
      </div>
      <form onSubmit={rename} noValidate className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <label htmlFor={nameId} className={labelClass}>
            Nom
          </label>
          <input id={nameId} value={name} onChange={(e) => setName(e.target.value)} aria-required="true" {...mark(nameId)} className={fieldClass} />
        </div>
        <button
          type="submit"
          aria-disabled={edit.isPending || undefined}
          aria-label={`Renommer la catégorie ${category.libelle}`}
          className={`${buttonClass} border border-encre/10 text-prune hover:bg-survol-liste`}
        >
          Renommer
        </button>
        <div className="flex w-44 flex-col gap-1">
          <label htmlFor={sideId} className={labelClass}>
            Côté
          </label>
          <select id={sideId} value={category.cote} onChange={(e) => changeAside(e.target.value as CategorySide)} {...mark(sideId)} className={fieldClass}>
            {SIDES.map((x) => (
              <option key={x.cote} value={x.cote}>
                {x.libelle}
              </option>
            ))}
          </select>
        </div>
        {message}
      </form>
    </li>
  );
}

function Add({ announce }: { announce: (t: string) => void }) {
  const create = useCreateFinancialCategory();
  const [name, setName] = useState("");
  const [side, setSide] = useState<CategorySide>("both");
  const nameField = useRef<HTMLInputElement>(null);
  const { set: setError, mark, message } = useRefusal("categorie-nouvelle-erreur");

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    const n = name.trim();
    if (!n) {
      setError("Nom de la catégorie : à remplir.", "categorie-nouvelle-nom");
      return;
    }
    setError(null);
    announce("");
    create.mutate(
      { label: n, kind: side },
      {
        onSuccess: () => {
          setName("");
          setSide("both");
          announce(`Catégorie « ${n} » ajoutée.`);
          nameField.current?.focus();
        },
        onError: (x) => setError(`Pas ajoutée : ${reason(x, "réessaie.")}`, "categorie-nouvelle-nom"),
      },
    );
  };

  return (
    <form onSubmit={send} noValidate aria-labelledby="categorie-nouvelle-titre" className={`${cardClass} flex flex-wrap items-end gap-3 p-4`}>
      <h2 id="categorie-nouvelle-titre" className="m-0 basis-full text-lg font-bold text-encre">
        Ajouter une catégorie
      </h2>
      <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
        <label htmlFor="categorie-nouvelle-nom" className={labelClass}>
          Nouvelle catégorie
        </label>
        <input
          ref={nameField}
          id="categorie-nouvelle-nom"
          value={name}
          onChange={(e) => setName(e.target.value)}
          aria-required="true"
          data-testid="new-finance-category-label"
          {...mark("categorie-nouvelle-nom")}
          className={fieldClass}
        />
      </div>
      <div className="flex w-44 flex-col gap-1">
        <label htmlFor="categorie-nouvelle-cote" className={labelClass}>
          Côté
        </label>
        <select id="categorie-nouvelle-cote" value={side} onChange={(e) => setSide(e.target.value as CategorySide)} className={fieldClass}>
          {SIDES.map((x) => (
            <option key={x.cote} value={x.cote}>
              {x.libelle}
            </option>
          ))}
        </select>
      </div>
      <button type="submit" aria-disabled={create.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`} data-testid="add-finance-category">
        {create.isPending ? "Ajout…" : "Ajouter"}
      </button>
      {message}
    </form>
  );
}
