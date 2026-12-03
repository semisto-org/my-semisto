import { useEffect, useRef, useState, type FormEvent } from "react";
import { useCategoriesOrigine, useEnregistrerCategories, useReglagesCategories, type ReglagesCategories } from "../../api/hubReglages";
import { bouton, CadreReglages, carte, champ, lienDiscret, raison, useAdminDuHub, useRefus } from "./CadreReglages";

// Les Catégories de messages des Réglages du hub, d'après l'écran v1
// `/hub_settings/message_categories` : la liste que porteront les PROCHAINS
// projets, enregistrée d'un bloc. Les projets existants et les modèles gardent
// les leurs. Une liste personnalisée peut revenir aux cinq d'origine. Admins du hub.

type Ligne = { cle: number; emoji: string; name: string };

export function Categories() {
  const admin = useAdminDuHub();
  const requete = useReglagesCategories(admin === true);
  const [annonce, setAnnonce] = useState("");

  return (
    <CadreReglages titre="Catégories de messages" ecran="categories_messages" admin={admin} requete={requete}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-loam-800 empty:sr-only">
            {annonce}
          </p>
          <Liste d={d} annoncer={setAnnonce} />
          {d.personnalisees && <Origine d={d} annoncer={setAnnonce} />}
        </>
      )}
    </CadreReglages>
  );
}

function Liste({ d, annoncer }: { d: ReglagesCategories; annoncer: (t: string) => void }) {
  const enregistrer = useEnregistrerCategories();
  const prochaine = useRef(0);
  const depuis = (cs: ReglagesCategories["categories"]) => cs.map((c) => ({ cle: prochaine.current++, emoji: c.emoji ?? "", name: c.name }));
  const [lignes, setLignes] = useState<Ligne[]>(() => depuis(d.categories));
  const aFocaliser = useRef<string | null>(null);
  const { poser: setErreur, message } = useRefus("categories-erreur");
  // La liste relue (après un enregistrement ou un retour à l'origine) remplace la saisie.
  const signature = JSON.stringify(d.categories);
  const lue = useRef(signature);
  useEffect(() => {
    if (lue.current === signature) return;
    lue.current = signature;
    setLignes(depuis(d.categories));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [signature]);
  useEffect(() => {
    if (!aFocaliser.current) return;
    document.getElementById(aFocaliser.current)?.focus();
    aFocaliser.current = null;
  });

  const modifier = (cle: number, k: "emoji" | "name", v: string) => setLignes((ls) => ls.map((l) => (l.cle === cle ? { ...l, [k]: v } : l)));
  const ajouter = () => {
    const l = { cle: prochaine.current++, emoji: "", name: "" };
    setLignes((ls) => [...ls, l]);
    aFocaliser.current = `categorie-${l.cle}-nom`;
  };
  const retirer = (i: number) => {
    const reste = lignes.filter((_, j) => j !== i);
    setLignes(reste);
    const voisine = reste[Math.min(i, reste.length - 1)];
    aFocaliser.current = voisine ? `categorie-${voisine.cle}-nom` : "categories-ajouter";
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    const categories = lignes.filter((l) => l.name.trim()).map((l) => ({ emoji: l.emoji.trim() || null, name: l.name.trim() }));
    if (categories.length === 0) {
      setErreur(
        d.personnalisees
          ? "Garde au moins une catégorie. Pour retrouver les cinq d'origine, utilise « Revenir aux catégories d'origine »."
          : "Garde au moins une catégorie.",
      );
      return;
    }
    setErreur(null);
    annoncer("");
    enregistrer.mutate(categories, {
      onSuccess: () => annoncer("Catégories enregistrées. Elles vaudront pour les prochains projets."),
      onError: (x) => setErreur(`Pas enregistré : ${raison(x, "réessaie.")}`),
    });
  };

  return (
    <section aria-labelledby="categories-titre" className={`${carte} flex flex-col gap-4 p-4 sm:p-5`}>
      <div className="flex flex-col gap-1">
        <h2 id="categories-titre" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
          Catégories des prochains projets
        </h2>
        <p className="m-0 text-sm text-loam-600">
          Chaque projet peut ensuite ajouter les siennes depuis son tableau de messages. Les projets existants et les modèles gardent leurs catégories : ce qui
          est écrit ici ne vaut que pour la suite.
        </p>
        {!d.personnalisees && <p className="m-0 text-sm font-bold text-loam-700">Ce hub utilise les catégories d'origine.</p>}
      </div>
      <form onSubmit={envoyer} noValidate aria-labelledby="categories-titre" className="flex flex-col gap-3">
        <div aria-hidden="true" className="flex gap-2 text-sm font-bold text-loam-800">
          <span className="w-16 flex-none text-center">Emoji</span>
          <span>Nom</span>
        </div>
        <ol className="m-0 flex list-none flex-col gap-2 p-0">
          {lignes.map((l, i) => (
            <li key={l.cle} className="flex items-center gap-2">
              <label htmlFor={`categorie-${l.cle}-emoji`} className="sr-only">
                {`Emoji de la catégorie ${i + 1}`}
              </label>
              <input
                id={`categorie-${l.cle}-emoji`}
                value={l.emoji}
                onChange={(e) => modifier(l.cle, "emoji", e.target.value)}
                className={`${champ.replace("w-full ", "")} w-16 flex-none text-center`}
              />
              <label htmlFor={`categorie-${l.cle}-nom`} className="sr-only">
                {`Nom de la catégorie ${i + 1}`}
              </label>
              <input
                id={`categorie-${l.cle}-nom`}
                value={l.name}
                onChange={(e) => modifier(l.cle, "name", e.target.value)}
                placeholder="Ajouter une catégorie…"
                className={`${champ.replace("w-full ", "")} w-0 min-w-0 flex-1`}
              />
              <button
                type="button"
                onClick={() => retirer(i)}
                aria-label={`Retirer la catégorie ${l.name.trim() || i + 1}`}
                className={`${bouton} flex-none px-3 text-loam-700 hover:bg-loam-900/5`}
              >
                Retirer
              </button>
            </li>
          ))}
        </ol>
        <div>
          <button id="categories-ajouter" type="button" onClick={ajouter} className={`${bouton} border border-loam-200 text-brand-700 hover:bg-loam-900/5`}>
            + Une autre catégorie
          </button>
        </div>
        {message}
        <div>
          <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            {enregistrer.isPending ? "Enregistrement…" : "Enregistrer les catégories"}
          </button>
        </div>
      </form>
    </section>
  );
}

function Origine({ d, annoncer }: { d: ReglagesCategories; annoncer: (t: string) => void }) {
  const revenir = useCategoriesOrigine();
  const [confirmer, setConfirmer] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const { poser: setErreur, message } = useRefus("categories-origine-erreur");
  useEffect(() => {
    if (confirmer) question.current?.focus();
  }, [confirmer]);

  const lancer = () => {
    if (revenir.isPending) return;
    setErreur(null);
    annoncer("");
    // Une promesse : ce bloc disparaît avec la liste relue (plus de personnalisation).
    revenir.mutateAsync().then(
      () => {
        annoncer("Retour aux catégories d'origine.");
        document.getElementById("categories-titre")?.focus();
      },
      (x) => {
        setConfirmer(false);
        setErreur(`Rien n'a changé : ${raison(x, "réessaie.")}`);
      },
    );
  };

  return (
    <section aria-labelledby="categories-origine" className={`${carte} flex flex-col gap-3 p-4 sm:p-5`}>
      <h2 id="categories-origine" className="m-0 text-lg font-bold text-loam-900">
        Catégories d'origine
      </h2>
      <ul aria-label="Les cinq catégories d'origine" className="m-0 flex list-none flex-wrap gap-2 p-0">
        {d.origine.map((c) => (
          <li key={c.name} className="rounded-full bg-loam-50 px-3 py-1 text-sm text-loam-800">
            {c.emoji ? `${c.emoji} ` : ""}
            {c.name}
          </li>
        ))}
      </ul>
      {!confirmer ? (
        <div>
          <button ref={declencheur} type="button" onClick={() => setConfirmer(true)} className={`${bouton} border border-loam-200 text-loam-800 hover:bg-loam-900/5`}>
            Revenir aux catégories d'origine
          </button>
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-loam-900 focus:outline-none">
            Revenir aux cinq catégories d'origine ? La liste personnalisée sera oubliée ; les projets existants gardent leurs catégories.
          </p>
          <button type="button" onClick={lancer} aria-disabled={revenir.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            {revenir.isPending ? "Retour…" : "Revenir à l'origine"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirmer(false);
              requestAnimationFrame(() => declencheur.current?.focus());
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
        </div>
      )}
      {message}
    </section>
  );
}
