import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { lienDuDossier, lienDuDossierOuDeLaLentille, useComposeurDocument } from "../../api/projectDocument";
import { useCreerDossier, useDeplacerDossier, useDestinationsDuDossier, useRenommerDossier, type Destinations } from "../../api/projectFolder";
import { useFocusApres } from "../hub/CadreReglages";
import { bouton, carte, Chargement, ChampTitre, Entete, etiquette, focus, Introuvable, lienDiscret, useAlerte } from "./ecriture";

// Les dossiers d'un coffre, d'après la v1 : « Dossier » dans le menu
// « + Nouveau » (vault_folders#create), puis renommer et déplacer un dossier
// (la barre de sélection, `VaultBulk`). Un dossier va dans un dossier voisin
// ou un cran plus haut, comme en v1. La racine d'un coffre est l'outil
// lui-même : elle ne se renomme ni ne se déplace d'ici.

const NOM_MANQUANT = "Donne un nom au dossier.";
const refusDossier = (e: unknown, defaut: string) => {
  if (!(e instanceof ApiError)) return defaut;
  switch (e.code) {
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    case "title_required":
      return NOM_MANQUANT;
    case "invalid_destination":
    case "not_movable":
      return "Ce dossier ne peut pas aller là. Choisis une autre destination.";
    default:
      return defaut;
  }
};

export function NouveauDossier() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const [params] = useSearchParams();
  const requete = useComposeurDocument(projetId, params.get("dossier"));
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const c = requete.data;
  const retour = c ? lienDuDossierOuDeLaLentille(projetId, c.vault.id, params) : `/projets/${projetId}/documents`;
  const refus = requete.error instanceof ApiError ? requete.error : null;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {!valide || (!c && refus && [403, 404].includes(refus.status)) ? (
        <Introuvable
          h1={h1}
          lien={valide ? `/projets/${projetId}/documents` : "/projets"}
          lienLibelle={valide ? "Voir les documents du projet" : "Voir les projets"}
          texte={
            refus?.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas y créer de dossier."
              : "Ce dossier est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : c ? (
        <>
          <Entete retour={retour} retourLibelle={c.vault.title} projet={c.project.name} titre="Nouveau dossier" h1={h1} />
          <FormulaireNouveau projetId={projetId} dossierId={c.vault.id} retour={retour} />
        </>
      ) : (
        <>
          <Entete retour={retour} retourLibelle="Documents" titre="Nouveau dossier" h1={h1} />
          <Chargement texte="Chargement du dossier…" erreur={requete.isError} reessayer={() => void requete.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function FormulaireNouveau({ projetId, dossierId, retour }: { projetId: number; dossierId: number; retour: string }) {
  const ids = useId();
  const navigate = useNavigate();
  const creer = useCreerDossier(projetId);
  const champ = useRef<HTMLInputElement>(null);
  const [nom, setNom] = useState("");
  const [erreur, setErreur] = useState<string | undefined>();
  const [nErreur, setNErreur] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const rendreFocus = useFocusApres();
  const occupe = creer.isPending;

  const refuserNom = (t: string) => {
    setErreur(t);
    setNErreur((n) => n + 1);
    rendreFocus(() => champ.current);
  };

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    setAlerte(null);
    if (!nom.trim()) return refuserNom(NOM_MANQUANT);
    setErreur(undefined);
    creer.mutate(
      { vaultId: dossierId, title: nom.trim() },
      {
        onSuccess: () => navigate(retour, { state: { annonce: "Dossier créé." } }),
        onError: (err) => {
          const t = refusDossier(err, "Le dossier n'a pas pu être créé. Ta saisie est gardée.");
          if (t === NOM_MANQUANT) refuserNom(t);
          else setAlerte(t);
        },
      },
    );
  };

  return (
    <form noValidate onSubmit={envoyer} className={`${carte} flex flex-col gap-5`}>
      <ChampTitre ids={ids} libelle="Nom du dossier" titre={nom} setTitre={setNom} erreur={erreur} cle={nErreur} occupe={occupe} champTitre={champ} />
      <Boutons occupe={occupe} libelle="Créer le dossier" enCours="Création…" retour={retour} alerte={alerte} nAlerte={nAlerte} />
    </form>
  );
}

function Boutons({
  occupe,
  libelle,
  enCours,
  retour,
  alerte,
  nAlerte,
}: {
  occupe: boolean;
  libelle: string;
  enCours: string;
  retour?: string;
  alerte: string | null;
  nAlerte: number;
}) {
  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {occupe ? enCours : libelle}
        </button>
        {retour && (
          <Link to={retour} className={lienDiscret}>
            Annuler
          </Link>
        )}
      </div>
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}
    </div>
  );
}

export function ModifierDossier() {
  const { id, folderId } = useParams();
  const projetId = Number(id);
  const dossierId = Number(folderId);
  const valide = [projetId, dossierId].every((n) => Number.isInteger(n) && n > 0);
  const requete = useDestinationsDuDossier(projetId, dossierId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const d = requete.data;
  const retour = valide ? lienDuDossier(projetId, dossierId) : "/projets";
  const refus = requete.error instanceof ApiError ? requete.error : null;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {!valide || (!d && refus && [403, 404, 422].includes(refus.status)) ? (
        <Introuvable
          h1={h1}
          lien={valide ? retour : "/projets"}
          lienLibelle={valide ? "Revenir au dossier" : "Voir les projets"}
          texte={
            refus?.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas modifier ce dossier."
              : refus?.code === "root_folder"
                ? "Ce dossier est la racine des documents : il ne se renomme ni ne se déplace."
                : "Ce dossier est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : d ? (
        <>
          <Entete retour={retour} retourLibelle={d.folder.title} titre="Modifier le dossier" h1={h1} />
          <Renommer projetId={projetId} donnees={d} retour={retour} />
          <Deplacer projetId={projetId} donnees={d} retour={retour} />
        </>
      ) : (
        <>
          <Entete retour={retour} retourLibelle="Documents" titre="Modifier le dossier" h1={h1} />
          <Chargement texte="Chargement du dossier…" erreur={requete.isError} reessayer={() => void requete.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function Renommer({ projetId, donnees, retour }: { projetId: number; donnees: Destinations; retour: string }) {
  const ids = useId();
  const navigate = useNavigate();
  const renommer = useRenommerDossier(projetId, donnees.folder.id);
  const champ = useRef<HTMLInputElement>(null);
  const [nom, setNom] = useState(donnees.folder.title);
  const [erreur, setErreur] = useState<string | undefined>();
  const [nErreur, setNErreur] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const rendreFocus = useFocusApres();
  const occupe = renommer.isPending;

  const refuserNom = (t: string) => {
    setErreur(t);
    setNErreur((n) => n + 1);
    rendreFocus(() => champ.current);
  };

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    setAlerte(null);
    if (!nom.trim()) return refuserNom(NOM_MANQUANT);
    setErreur(undefined);
    renommer.mutate(nom.trim(), {
      onSuccess: () => navigate(retour, { state: { annonce: "Dossier renommé." } }),
      onError: (err) => {
        const t = refusDossier(err, "Le dossier n'a pas pu être renommé. Ta saisie est gardée.");
        if (t === NOM_MANQUANT) refuserNom(t);
        else setAlerte(t);
      },
    });
  };

  return (
    <section aria-labelledby={`${ids}-t`} className={`${carte} flex flex-col gap-4`}>
      <h2 id={`${ids}-t`} className="m-0 text-lg font-black text-brand-800">
        Renommer
      </h2>
      <form noValidate onSubmit={envoyer} className="flex flex-col gap-4">
        <ChampTitre ids={ids} libelle="Nom du dossier" titre={nom} setTitre={setNom} erreur={erreur} cle={nErreur} occupe={occupe} champTitre={champ} />
        <Boutons occupe={occupe} libelle="Renommer" enCours="Enregistrement…" alerte={alerte} nAlerte={nAlerte} />
      </form>
    </section>
  );
}

function Deplacer({ projetId, donnees, retour }: { projetId: number; donnees: Destinations; retour: string }) {
  const ids = useId();
  const navigate = useNavigate();
  const deplacer = useDeplacerDossier(projetId, donnees.folder.id);
  const groupe = useRef<HTMLFieldSetElement>(null);
  const [choix, setChoix] = useState<number | null>(null);
  const [erreur, setErreur] = useState<string | undefined>();
  const [nErreur, setNErreur] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const rendreFocus = useFocusApres();
  const occupe = deplacer.isPending;
  const { destinations, folder } = donnees;

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    setAlerte(null);
    const cible = destinations.find((x) => x.id === choix);
    if (!cible) {
      setErreur("Choisis où ranger ce dossier.");
      setNErreur((n) => n + 1);
      rendreFocus(() => groupe.current?.querySelector<HTMLInputElement>("input") ?? null);
      return;
    }
    setErreur(undefined);
    deplacer.mutate(cible.id, {
      onSuccess: () => navigate(lienDuDossier(projetId, folder.id), { state: { annonce: `Dossier déplacé dans « ${cible.title} ».` } }),
      onError: (err) => setAlerte(refusDossier(err, "Le dossier n'a pas pu être déplacé.")),
    });
  };

  return (
    <section aria-labelledby={`${ids}-t`} className={`${carte} flex flex-col gap-4`}>
      <h2 id={`${ids}-t`} className="m-0 text-lg font-black text-brand-800">
        Déplacer
      </h2>
      {destinations.length === 0 ? (
        <p className="m-0 text-loam-700">
          Aucun autre dossier où le ranger : il n'a pas de dossier voisin.{" "}
          <Link to={retour} className={`font-bold text-brand-700 underline ${focus}`}>
            Revenir au dossier
          </Link>
        </p>
      ) : (
        <form noValidate onSubmit={envoyer} className="flex flex-col gap-4">
          <fieldset
            ref={groupe}
            aria-invalid={erreur ? true : undefined}
            aria-describedby={erreur ? `${ids}-erreur` : undefined}
            className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0"
          >
            <legend className={`${etiquette} mb-1`}>Déplacer « {folder.title} » dans</legend>
            {destinations.map((x) => (
              <label key={x.id} className="flex min-h-11 items-center gap-2 text-[15px] text-loam-800">
                <input
                  type="radio"
                  name={`${ids}-cible`}
                  checked={choix === x.id}
                  onChange={() => {
                    if (!occupe) setChoix(x.id);
                  }}
                  className="h-5 w-5 flex-none"
                />
                <span className="min-w-0 [overflow-wrap:anywhere]">
                  {x.title}
                  {x.plus_haut && (
                    <>
                      {" "}
                      <span className="text-loam-600">(un cran plus haut)</span>
                    </>
                  )}
                </span>
              </label>
            ))}
            {erreur && (
              <p key={nErreur} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-red-700">
                {erreur}
              </p>
            )}
          </fieldset>
          <Boutons occupe={occupe} libelle="Déplacer" enCours="Déplacement…" alerte={alerte} nAlerte={nAlerte} />
        </form>
      )}
    </section>
  );
}
