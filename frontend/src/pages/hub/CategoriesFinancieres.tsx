import { useEffect, useRef, useState, type FormEvent } from "react";
import {
  useCreerCategorieFinanciere,
  useModifierCategorieFinanciere,
  useReglagesCategoriesFinancieres,
  type CategorieFinanciere,
  type CoteCategorie,
} from "../../api/hubReglages";
import { bouton, CadreReglages, carte, champ, etiquette, raison, useAdminDuHub, useRefus } from "./CadreReglages";

// Les « Catégories comptables » des Réglages du hub, d'après l'écran v1
// `/hub_settings/finance_categories` (#387) : le référentiel des dépenses et des
// recettes du hub. On renomme une catégorie (les pièces déjà encodées suivent),
// on change son côté, on l'active ou la désactive (le libellé reste sur les
// pièces), on en ajoute une en bas de la liste. Admins du hub, SANS la lentille
// Administratif : qui l'a ouvre l'écran complet de l'Administratif (ordonner,
// supprimer, rattacher), qui offre plus que cette page.

const COTES: { cote: CoteCategorie; libelle: string }[] = [
  { cote: "expense", libelle: "Dépenses" },
  { cote: "revenue", libelle: "Recettes" },
  { cote: "both", libelle: "Les deux" },
];

const libelleDuCote = (c: CoteCategorie) => COTES.find((x) => x.cote === c)?.libelle ?? c;

export function CategoriesFinancieres() {
  const admin = useAdminDuHub();
  const requete = useReglagesCategoriesFinancieres(admin === true);
  const [annonce, setAnnonce] = useState("");

  return (
    <CadreReglages titre="Catégories comptables" ecran="finance_categories" admin={admin} requete={requete}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-loam-800 empty:sr-only">
            {annonce}
          </p>
          <section aria-labelledby="categories-financieres-liste" className="flex flex-col gap-3">
            <h2 id="categories-financieres-liste" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
              Catégories du hub <span className="font-normal text-loam-600">({d.categories.length})</span>
            </h2>
            <p className="m-0 text-sm text-loam-600">
              Le référentiel des catégories des dépenses et des recettes du hub. Il alimente la saisie : une catégorie hors liste reste possible. Renommer une
              catégorie renomme aussi les pièces qui la portent.
            </p>
            {d.categories.length === 0 ? (
              <p className="m-0 text-loam-700" data-testid="categories-financieres-vide">
                Aucune catégorie pour l'instant. Ajoute la première ci-dessous.
              </p>
            ) : (
              <ul className="m-0 flex list-none flex-col gap-3 p-0" data-testid="finance-categories-list">
                {d.categories.map((c) => (
                  <Ligne key={c.id} categorie={c} annoncer={setAnnonce} />
                ))}
              </ul>
            )}
          </section>
          <Ajouter annoncer={setAnnonce} />
        </>
      )}
    </CadreReglages>
  );
}

function Ligne({ categorie, annoncer }: { categorie: CategorieFinanciere; annoncer: (t: string) => void }) {
  const modifier = useModifierCategorieFinanciere();
  const [nom, setNom] = useState(categorie.libelle);
  const idNom = `categorie-${categorie.id}-nom`;
  const idCote = `categorie-${categorie.id}-cote`;
  const { poser: setErreur, marque, message } = useRefus(`${idNom}-erreur`);
  useEffect(() => setNom(categorie.libelle), [categorie.libelle]);

  const renommer = (e: FormEvent) => {
    e.preventDefault();
    if (modifier.isPending) return;
    const n = nom.trim();
    if (!n) {
      setErreur("Nom de la catégorie : à remplir.", idNom);
      return;
    }
    if (n === categorie.libelle) return;
    setErreur(null);
    annoncer("");
    modifier.mutate(
      { id: categorie.id, label: n },
      {
        onSuccess: () => annoncer(`Catégorie renommée en « ${n} ».`),
        onError: (x) => setErreur(`Pas renommée : ${raison(x, "réessaie.")}`, idNom),
      },
    );
  };

  const changerDeCote = (cote: CoteCategorie) => {
    if (modifier.isPending || cote === categorie.cote) return;
    setErreur(null);
    annoncer("");
    modifier.mutate(
      { id: categorie.id, kind: cote },
      {
        onSuccess: () => annoncer(`« ${categorie.libelle} » : ${libelleDuCote(cote).toLowerCase()}.`),
        onError: (x) => setErreur(`Côté pas changé : ${raison(x, "réessaie.")}`, idCote),
      },
    );
  };

  const basculer = () => {
    if (modifier.isPending) return;
    setErreur(null);
    annoncer("");
    modifier.mutate(
      { id: categorie.id, enabled: !categorie.actif },
      {
        onSuccess: () => annoncer(categorie.actif ? `Catégorie « ${categorie.libelle} » désactivée.` : `Catégorie « ${categorie.libelle} » activée.`),
        onError: () => setErreur("L'état de la catégorie n'a pas changé : réessaie."),
      },
    );
  };

  return (
    <li className={`${carte} flex flex-col gap-3 p-4`} data-testid="finance-category-row">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex min-w-0 flex-col">
          <span className="break-words text-lg font-bold text-loam-900">{categorie.libelle}</span>
          <span className={`text-sm font-bold ${categorie.actif ? "text-feuille-700" : "text-loam-600"}`}>{categorie.actif ? "Activée" : "Désactivée"}</span>
        </div>
        <button
          type="button"
          onClick={basculer}
          aria-disabled={modifier.isPending || undefined}
          aria-label={`${categorie.actif ? "Désactiver" : "Activer"} la catégorie ${categorie.libelle}`}
          className={`${bouton} border border-loam-200 text-loam-800 hover:bg-loam-900/5`}
        >
          {categorie.actif ? "Désactiver" : "Activer"}
        </button>
      </div>
      <form onSubmit={renommer} noValidate className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <label htmlFor={idNom} className={etiquette}>
            Nom
          </label>
          <input id={idNom} value={nom} onChange={(e) => setNom(e.target.value)} aria-required="true" {...marque(idNom)} className={champ} />
        </div>
        <button
          type="submit"
          aria-disabled={modifier.isPending || undefined}
          aria-label={`Renommer la catégorie ${categorie.libelle}`}
          className={`${bouton} border border-loam-200 text-brand-700 hover:bg-loam-900/5`}
        >
          Renommer
        </button>
        <div className="flex w-44 flex-col gap-1">
          <label htmlFor={idCote} className={etiquette}>
            Côté
          </label>
          <select id={idCote} value={categorie.cote} onChange={(e) => changerDeCote(e.target.value as CoteCategorie)} {...marque(idCote)} className={champ}>
            {COTES.map((x) => (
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

function Ajouter({ annoncer }: { annoncer: (t: string) => void }) {
  const creer = useCreerCategorieFinanciere();
  const [nom, setNom] = useState("");
  const [cote, setCote] = useState<CoteCategorie>("both");
  const champNom = useRef<HTMLInputElement>(null);
  const { poser: setErreur, marque, message } = useRefus("categorie-nouvelle-erreur");

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    const n = nom.trim();
    if (!n) {
      setErreur("Nom de la catégorie : à remplir.", "categorie-nouvelle-nom");
      return;
    }
    setErreur(null);
    annoncer("");
    creer.mutate(
      { label: n, kind: cote },
      {
        onSuccess: () => {
          setNom("");
          setCote("both");
          annoncer(`Catégorie « ${n} » ajoutée.`);
          champNom.current?.focus();
        },
        onError: (x) => setErreur(`Pas ajoutée : ${raison(x, "réessaie.")}`, "categorie-nouvelle-nom"),
      },
    );
  };

  return (
    <form onSubmit={envoyer} noValidate aria-labelledby="categorie-nouvelle-titre" className={`${carte} flex flex-wrap items-end gap-3 p-4`}>
      <h2 id="categorie-nouvelle-titre" className="m-0 basis-full text-lg font-bold text-loam-900">
        Ajouter une catégorie
      </h2>
      <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
        <label htmlFor="categorie-nouvelle-nom" className={etiquette}>
          Nouvelle catégorie
        </label>
        <input
          ref={champNom}
          id="categorie-nouvelle-nom"
          value={nom}
          onChange={(e) => setNom(e.target.value)}
          aria-required="true"
          data-testid="new-finance-category-label"
          {...marque("categorie-nouvelle-nom")}
          className={champ}
        />
      </div>
      <div className="flex w-44 flex-col gap-1">
        <label htmlFor="categorie-nouvelle-cote" className={etiquette}>
          Côté
        </label>
        <select id="categorie-nouvelle-cote" value={cote} onChange={(e) => setCote(e.target.value as CoteCategorie)} className={champ}>
          {COTES.map((x) => (
            <option key={x.cote} value={x.cote}>
              {x.libelle}
            </option>
          ))}
        </select>
      </div>
      <button type="submit" aria-disabled={creer.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`} data-testid="add-finance-category">
        {creer.isPending ? "Ajout…" : "Ajouter"}
      </button>
      {message}
    </form>
  );
}
