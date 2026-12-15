import { useId, useState, type RefObject } from "react";
import { ApiError } from "../../api/client";
import {
  cheminDuDossier,
  useDossiersOuRanger,
  useImporterDansBibliotheque,
  type ItemBibliotheque,
} from "../../api/bibliotheque";
import { ListeCherchable } from "../../ui/ListeCherchable";

// « Ranger dans la Bibliothèque » : un dossier, un document, un fichier ou un
// lien du coffre d'un projet part dans un dossier (ou sous-dossier) de la
// Bibliothèque du collectif, avec tout ce qu'il contient. Il quitte le projet :
// plus rien ne le relie à lui. Le choix du dossier se cherche dans tout l'arbre.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full border border-encre/14 bg-white px-4 text-[15px] font-bold text-encre hover:bg-survol-liste aria-disabled:opacity-60 ${focus}`;
const boutonPrincipal = `inline-flex min-h-11 items-center justify-center rounded-full bg-prune px-4 text-[15px] font-bold text-white hover:bg-prune-fonce aria-disabled:opacity-60 ${focus}`;

const raison = (e: unknown) => {
  const code = e instanceof ApiError ? e.code : "";
  if (code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire.";
  if (code === "bibliotheque_forbidden") return "La Bibliothèque est réservée aux membres actifs du collectif.";
  if (code === "import_refused") return "Cet élément ne peut pas être rangé là.";
  return "Le rangement n'a pas pu être fait.";
};

export function RangerDansLaBibliotheque({
  ids,
  nom,
  titre,
  onFini,
  onAnnuler,
}: {
  ids: number[];
  // « ce document », « 3 éléments » : le texte du titre.
  nom: string;
  titre?: RefObject<HTMLHeadingElement | null>;
  // Après le rangement : ce qui est parti, et le dossier d'arrivée.
  onFini: (ranges: ItemBibliotheque[], dossier: { id: number; chemin: string }) => void;
  onAnnuler: () => void;
}) {
  const id = useId();
  const champ = `${id}-dossier`;
  const { data: dossiers, isLoading, error } = useDossiersOuRanger();
  const importer = useImporterDansBibliotheque();
  const [choix, setChoix] = useState("");
  const [enCours, setEnCours] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);

  const options = [
    { valeur: "", libelle: "Choisir un dossier" },
    ...(dossiers ?? []).map((d) => ({ valeur: String(d.id), libelle: cheminDuDossier(d) })),
  ];

  const ranger = async () => {
    if (enCours) return;
    const cible = dossiers?.find((d) => String(d.id) === choix);
    if (!cible) {
      setErreur("Choisis le dossier de la Bibliothèque où ranger.");
      window.setTimeout(() => document.getElementById(champ)?.focus());
      return;
    }
    if (ids.length === 0) {
      setErreur("Choisis au moins un élément.");
      return;
    }
    setErreur(null);
    setEnCours(true);
    const ranges: ItemBibliotheque[] = [];
    let refus: unknown = null;
    // Un à un : chaque élément part avec son contenu ; un refus n'empêche pas les autres.
    for (const recordingId of ids) {
      try {
        const r = await importer.mutateAsync({ recording_id: recordingId, parent_id: cible.id });
        ranges.push(r.item);
      } catch (e) {
        refus = e;
      }
    }
    setEnCours(false);
    if (ranges.length === 0) {
      setErreur(raison(refus));
      return;
    }
    if (refus) setErreur(`${ids.length - ranges.length} élément(s) n'ont pas pu être rangés. ${raison(refus)}`);
    onFini(ranges, { id: cible.id, chemin: cheminDuDossier(cible) });
  };

  return (
    <form
      aria-labelledby={`${id}-titre`}
      className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-white p-4"
      onSubmit={(e) => {
        e.preventDefault();
        void ranger();
      }}
    >
      <h2 id={`${id}-titre`} ref={titre} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
        Ranger {nom} dans la Bibliothèque
      </h2>
      <p className="m-0 text-sm text-encre-douce">
        L'élément quitte le projet avec tout ce qu'il contient et rejoint la Bibliothèque du collectif, ouverte à tous les membres actifs (sauf dossier restreint).
      </p>
      {isLoading ? (
        <p className="m-0 text-sm text-texte-discret">Chargement des dossiers…</p>
      ) : error ? (
        <p className="m-0 text-sm text-alerte">{raison(error)}</p>
      ) : (
        <ListeCherchable
          etiquette="Dossier de la Bibliothèque"
          etiquetteVisible="text-sm font-bold text-encre"
          options={options}
          valeur={choix}
          onChoisir={(v) => {
            setChoix(v);
            setErreur(null);
          }}
          inputId={champ}
          invalid={!!erreur && !choix}
          describedBy={erreur ? `${id}-erreur` : undefined}
          className="min-w-72"
          testId="ranger-dossier"
        />
      )}
      {erreur && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={enCours || !!error || undefined} className={boutonPrincipal}>
          {enCours ? "Rangement…" : "Ranger dans la Bibliothèque"}
        </button>
        <button type="button" onClick={onAnnuler} className={bouton}>
          Annuler
        </button>
      </div>
    </form>
  );
}
