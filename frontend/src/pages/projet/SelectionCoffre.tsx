import { useEffect, useId, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { useArchiveSelection, useGesteGroupe, type GesteGroupe } from "../../api/documents";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { RangerDansLaBibliotheque } from "./RangerDansLaBibliotheque";

// Les gestes groupés d'un dossier « Docs & fichiers » (v1 `vault_items#bulk`,
// ISC-154) : déplacer, copier, renommer (un seul élément), colorer (les dossiers
// de la sélection), télécharger en zip (l'archive se prépare en arrière-plan,
// son lien apparaît dans le dossier), archiver, mettre à la corbeille.

const COULEURS: [string, string][] = [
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
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full border border-encre/14 bg-white px-3 text-[15px] font-bold text-encre hover:bg-survol-liste aria-disabled:opacity-60 ${focus}`;

const n = (count: number, un: string, plusieurs: string, zero: string) => (count === 0 ? zero : count === 1 ? un : plusieurs.replace("%", String(count)));
const RETOURS: Record<GesteGroupe, (c: number) => string> = {
  trash: (c) => n(c, "1 élément mis à la corbeille.", "% éléments mis à la corbeille.", "Aucun élément mis à la corbeille."),
  archive: (c) => n(c, "1 élément archivé.", "% éléments archivés.", "Aucun élément archivé."),
  move: (c) => n(c, "1 élément déplacé.", "% éléments déplacés.", "Aucun élément déplacé : un dossier ne se range pas dans lui-même."),
  copy: (c) => n(c, "1 élément copié.", "% éléments copiés.", "Aucun élément copié : seuls les documents se copient."),
  rename: (c) => (c === 0 ? "Renommer demande un seul élément et un nom." : "Élément renommé."),
  color: (c) => n(c, "Couleur posée sur 1 dossier.", "Couleur posée sur % dossiers.", "Aucune couleur posée : seuls les dossiers en portent une."),
};

export type CibleDeDepot = { id: number; title: string };

export function BarreSelection({
  projetId,
  vaultId,
  hubId,
  ids,
  nbDossiers,
  nom,
  sousDossiers,
  parent,
  tout,
  onTout,
  onFini,
  onAnnuler,
  annoncer,
}: {
  projetId: number;
  vaultId: number;
  hubId: number;
  ids: number[];
  // Combien de dossiers dans la sélection (la couleur n'existe que sur eux).
  nbDossiers: number;
  // Le titre du seul élément sélectionné, à proposer pour « Renommer ».
  nom: string | null;
  sousDossiers: CibleDeDepot[];
  parent: CibleDeDepot | null;
  // Tout est-il déjà sélectionné ?
  tout: boolean;
  onTout: () => void;
  // Après un geste réussi : la sélection est rendue, avec la phrase à dire.
  onFini: (phrase: string) => void;
  onAnnuler: () => void;
  annoncer: (phrase: string) => void;
}) {
  const geste = useGesteGroupe();
  const zip = useArchiveSelection(projetId);
  const id = useId();
  const [cible, setCible] = useState("");
  const [titre, setTitre] = useState("");
  const [couleur, setCouleur] = useState("");
  const [confirmer, setConfirmer] = useState(false);
  const [versBibliotheque, setVersBibliotheque] = useState(false);
  const [erreur, setErreur] = useState<{ phrase: string; champ: "titre" | null } | null>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const boutonCorbeille = useRef<HTMLButtonElement>(null);
  // « Annuler » démonte la confirmation : le focus revient au bouton qui l'a ouverte.
  const rendreLeFocus = useRef(false);
  const vide = ids.length === 0;

  // Le nom proposé suit la sélection : un seul élément, son nom actuel.
  useEffect(() => setTitre(nom ?? ""), [nom]);
  useEffect(() => {
    if (!confirmer && rendreLeFocus.current) {
      rendreLeFocus.current = false;
      boutonCorbeille.current?.focus();
    }
  }, [confirmer]);
  useEffect(() => {
    if (erreur && !erreur.champ) alerte.current?.focus();
  }, [erreur]);

  const options = [
    { valeur: "", libelle: "Ce dossier" },
    ...(parent ? [{ valeur: String(parent.id), libelle: `Dossier parent : ${parent.title}` }] : []),
    ...sousDossiers.map((d) => ({ valeur: String(d.id), libelle: d.title })),
  ];

  const lancer = (action: GesteGroupe, plus: { cible?: number | null; titre?: string; couleur?: string | null } = {}) => {
    if (geste.isPending) return;
    if (vide) {
      setErreur({ phrase: "Choisis au moins un élément.", champ: null });
      return;
    }
    setErreur(null);
    geste.mutate(
      { vaultId, hubId, action, ids, ...plus },
      {
        onSuccess: (r) => {
          setConfirmer(false);
          onFini(RETOURS[action](r.count));
        },
        onError: (e) => {
          setConfirmer(false);
          const code = e instanceof ApiError ? e.code : "";
          setErreur({
            phrase:
              code === "read_only_project"
                ? "Tu lis ce projet sans pouvoir y écrire."
                : code === "empty_selection"
                  ? "Ces éléments ne sont plus dans ce dossier. Recharge la page."
                  : "Le geste n'a pas pu être fait. Rien n'a été changé.",
            champ: null,
          });
        },
      },
    );
  };

  // « Télécharger en zip » : demande le droit d'écrire (la v1 cache la sélection au lecteur). La préparation est
  // dite tout de suite ; le lien signé arrive dans le dossier, relu jusqu'à ce
  // que l'archive soit prête.
  const telecharger = () => {
    if (geste.isPending || zip.isPending) return;
    if (vide) {
      setErreur({ phrase: "Choisis au moins un élément.", champ: null });
      return;
    }
    setErreur(null);
    zip.mutate(
      { vaultId, ids },
      {
        onSuccess: (r) => onFini(`${r.count === 1 ? "L'archive de 1 élément est" : `L'archive de ${r.count} éléments est`} en préparation : son lien apparaîtra dans ce dossier.`),
        onError: (e) => {
          const code = e instanceof ApiError ? e.code : "";
          setErreur({
            phrase:
              code === "empty_selection"
                ? "Ces éléments ne sont plus dans ce dossier. Recharge la page."
                : "L'archive n'a pas pu être demandée. Réessaie.",
            champ: null,
          });
        },
      },
    );
  };

  const renommer = () => {
    if (ids.length !== 1) {
      setErreur({ phrase: "Pour renommer, choisis un seul élément.", champ: "titre" });
      champTitre.current?.focus();
      return;
    }
    if (!titre.trim()) {
      setErreur({ phrase: "Écris le nouveau nom.", champ: "titre" });
      champTitre.current?.focus();
      return;
    }
    lancer("rename", { titre: titre.trim() });
  };

  return (
    <section aria-label="Actions sur la sélection" className="flex flex-col gap-3 rounded-xl border border-prune/20 bg-tuile-lavande/70 px-3 py-3 text-sm">
      <div className="flex flex-wrap items-center gap-3">
        <p className="m-0 font-bold text-encre" role="status">
          {ids.length === 0 ? "Aucun élément sélectionné" : ids.length === 1 ? "1 élément sélectionné" : `${ids.length} éléments sélectionnés`}
        </p>
        <button type="button" onClick={onTout} className={bouton}>
          {tout ? "Tout désélectionner" : "Tout sélectionner"}
        </button>
        <button type="button" onClick={onAnnuler} className={bouton}>
          Annuler la sélection
        </button>
      </div>

      <div className="flex flex-wrap items-end gap-2">
        <ListeCherchable
          etiquette="Dossier de destination"
          etiquetteVisible="text-sm font-bold text-encre"
          options={options}
          valeur={cible}
          onChoisir={setCible}
          className="min-w-56"
        />
        <button type="button" aria-disabled={geste.isPending || undefined} onClick={() => lancer("move", { cible: cible ? Number(cible) : null })} className={bouton}>
          Déplacer
        </button>
        <button type="button" aria-disabled={geste.isPending || undefined} onClick={() => lancer("copy", { cible: cible ? Number(cible) : null })} className={bouton}>
          Copier
        </button>
      </div>

      {versBibliotheque ? (
        <RangerDansLaBibliotheque
          ids={ids}
          nom={ids.length === 1 ? "l'élément sélectionné" : `les ${ids.length} éléments sélectionnés`}
          onAnnuler={() => setVersBibliotheque(false)}
          onFini={(ranges, dossier) => {
            setVersBibliotheque(false);
            onFini(
              ranges.length === 1
                ? `1 élément rangé dans la Bibliothèque : ${dossier.chemin}.`
                : `${ranges.length} éléments rangés dans la Bibliothèque : ${dossier.chemin}.`,
            );
          }}
        />
      ) : (
        <div className="flex flex-wrap items-end gap-2">
          <button
            type="button"
            onClick={() => {
              if (vide) {
                setErreur({ phrase: "Choisis au moins un élément.", champ: null });
                return;
              }
              setErreur(null);
              setVersBibliotheque(true);
            }}
            className={bouton}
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
            ref={champTitre}
            value={titre}
            onChange={(e) => setTitre(e.target.value)}
            aria-invalid={erreur?.champ === "titre" || undefined}
            aria-describedby={erreur?.champ === "titre" ? `${id}-erreur` : undefined}
            className={`min-h-11 w-56 rounded-lg border border-filet-champ bg-white px-3 text-[15px] ${focus}`}
          />
        </div>
        <button type="button" aria-disabled={geste.isPending || undefined} onClick={renommer} className={bouton}>
          Renommer
        </button>
      </div>

      {nbDossiers > 0 && (
        <div className="flex flex-wrap items-end gap-2">
          <ListeCherchable
            etiquette="Couleur des dossiers"
            etiquetteVisible="text-sm font-bold text-encre"
            options={COULEURS.map(([valeur, libelle]) => ({ valeur, libelle }))}
            valeur={couleur}
            onChoisir={setCouleur}
            className="min-w-48"
          />
          <button type="button" aria-disabled={geste.isPending || undefined} onClick={() => lancer("color", { couleur: couleur || null })} className={bouton}>
            Colorer
          </button>
        </div>
      )}

      <div className="flex flex-wrap items-center gap-2">
        {!confirmer && (
          <button type="button" aria-disabled={zip.isPending || undefined} onClick={telecharger} className={bouton}>
            {zip.isPending ? "Préparation de l'archive…" : "Télécharger en zip"}
          </button>
        )}
        {confirmer ? (
          <ConfirmationEnLigne
            texte="Mettre les éléments sélectionnés à la corbeille ?"
            libelle="Mettre à la corbeille"
            danger
            envoi={geste.isPending}
            onConfirmer={() => lancer("trash")}
            onAnnuler={() => {
              rendreLeFocus.current = true;
              setConfirmer(false);
            }}
          />
        ) : (
          <>
            <button type="button" aria-disabled={geste.isPending || undefined} onClick={() => lancer("archive")} className={bouton}>
              Archiver
            </button>
            <button
              ref={boutonCorbeille}
              type="button"
              aria-disabled={geste.isPending || undefined}
              onClick={() => {
                if (vide) {
                  setErreur({ phrase: "Choisis au moins un élément.", champ: null });
                  return;
                }
                setErreur(null);
                setConfirmer(true);
                annoncer("Confirme la mise à la corbeille.");
              }}
              className={bouton}
            >
              Mettre à la corbeille
            </button>
          </>
        )}
      </div>

      {erreur && (
        <p
          id={`${id}-erreur`}
          ref={alerte}
          tabIndex={-1}
          role="alert"
          className="m-0 text-sm font-bold text-alerte focus:outline-none"
        >
          {erreur.phrase}
        </p>
      )}
    </section>
  );
}
