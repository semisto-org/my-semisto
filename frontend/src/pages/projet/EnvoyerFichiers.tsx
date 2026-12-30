import { useCallback, useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { tailleLisible } from "../../api/envoiDirect";
import { lienDuDossierOuDeLaLentille, useComposeurDocument, type ComposeurDocument } from "../../api/projectDocument";
import { TAILLE_MAX_FICHIER_PROJET as TAILLE_MAX, useDeposerFichiers, type ResultatDepot } from "../../api/projectUpload";
import { BarreEnvoi } from "./BarreEnvoi";
import { aide, bouton, carte, champ, Chargement, Entete, etiquette, focus, Introuvable, lienDiscret, useAlerte } from "./ecriture";

// « Envoyer des fichiers » dans un dossier d'un coffre, d'après la v1
// (uploads#create, #815) : plusieurs fichiers d'un coup, une légende commune.
// Chaque fichier part seul par l'envoi direct, dans le hub du projet ; un
// fichier qui échoue n'empêche pas les autres d'arriver, et l'écran nomme
// ceux qui ne sont pas passés. Les gros fichiers (jusqu'à 5 Go, le plafond de la
// v1) partent aussi par l'envoi direct, avec leur progression et un bouton pour
// annuler. Le glisser-déposer sur la liste du dossier (`DepotSurLaListe`) prend le même chemin d'envoi.

const raison = (code: string) =>
  code === "too_large" ? `plus de ${tailleLisible(TAILLE_MAX)}` : code === "read_only_project" ? "projet en lecture seule" : "envoi interrompu";

const ajoutes = (n: number) => (n === 1 ? "1 fichier ajouté." : `${n} fichiers ajoutés.`);
const rates = (echecs: ResultatDepot["echecs"]) =>
  `${echecs.length === 1 ? "Ce fichier n'a pas pu être ajouté" : `Ces ${echecs.length} fichiers n'ont pas pu être ajoutés`} : ${echecs
    .map((e) => `${e.nom} (${raison(e.code)})`)
    .join(", ")}.`;

export function EnvoyerFichiers() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const [params] = useSearchParams();
  const requete = useComposeurDocument(projetId, params.get("dossier"));
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const c = requete.data;
  const retour = c ? lienDuDossierOuDeLaLentille(projetId, c.vault.id, params) : `/projects/${projetId}/documents`;
  const refus = requete.error instanceof ApiError ? requete.error : null;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {!valide || (!c && refus && [403, 404].includes(refus.status)) ? (
        <Introuvable
          h1={h1}
          lien={valide ? `/projects/${projetId}/documents` : "/projects"}
          lienLibelle={valide ? "Voir les documents du projet" : "Voir les projets"}
          texte={
            refus?.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas y envoyer de fichier."
              : "Ce dossier est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : c ? (
        <>
          <Entete retour={retour} retourLibelle={c.vault.title} projet={c.project.name} titre="Envoyer des fichiers" h1={h1} />
          <Formulaire projetId={projetId} retour={retour} composeur={c} />
        </>
      ) : (
        <>
          <Entete retour={retour} retourLibelle="Documents" titre="Envoyer des fichiers" h1={h1} />
          <Chargement texte="Chargement du dossier…" erreur={requete.isError} reessayer={() => void requete.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function Formulaire({ projetId, retour, composeur }: { projetId: number; retour: string; composeur: ComposeurDocument }) {
  const ids = useId();
  const navigate = useNavigate();
  const deposer = useDeposerFichiers(projetId);
  const champFichiers = useRef<HTMLInputElement>(null);
  const [fichiers, setFichiers] = useState<File[]>([]);
  const [legende, setLegende] = useState("");
  const [progres, setProgres] = useState<number[]>([]);
  const [preparation, setPreparation] = useState<boolean[]>([]);
  const [annonce, setAnnonce] = useState("");
  const arret = useRef<AbortController | null>(null);
  const minuteur = useRef<number | undefined>(undefined);
  const annoncer = useCallback((t: string) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const occupe = deposer.isPending;
  const tropLourds = fichiers.filter((f) => f.size > TAILLE_MAX);

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    const refus =
      fichiers.length === 0
        ? "Choisis au moins un fichier."
        : tropLourds.length > 0
          ? `Retire ${tropLourds.length === 1 ? "le fichier" : "les fichiers"} de plus de ${tailleLisible(TAILLE_MAX)} : c'est le maximum pour un fichier du projet.`
          : null;
    setAlerte(null);
    if (refus) {
      setErreur(refus);
      setNErreur((n) => n + 1);
      champFichiers.current?.focus();
      return;
    }
    setErreur(null);
    setProgres(fichiers.map(() => 0));
    setPreparation(fichiers.map(() => true));
    const controle = new AbortController();
    arret.current = controle;
    deposer.mutate(
      {
        vaultId: composeur.vault.id,
        hubId: composeur.project.hub_id,
        fichiers,
        caption: legende.trim(),
        signal: controle.signal,
        progres: (i, x) => setProgres((p) => p.map((v, j) => (j === i ? x : v))),
        etape: (i, t) => setPreparation((p) => p.map((v, j) => (j === i ? t === "empreinte" : v))),
      },
      {
        onSuccess: (r) => {
          if (r.poses.length > 0) {
            navigate(retour, { state: { annonce: r.echecs.length > 0 ? `${ajoutes(r.poses.length)} ${rates(r.echecs)}` : ajoutes(r.poses.length) } });
            return;
          }
          setAlerte(rates(r.echecs));
        },
        onError: (err) => {
          if (controle.signal.aborted) {
            annoncer("Envoi annulé. Aucun fichier n'a été ajouté.");
            champFichiers.current?.focus();
            return;
          }
          setAlerte(
            err instanceof ApiError && err.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire."
              : "Les fichiers n'ont pas pu être envoyés. Réessaie.",
          );
        },
      },
    );
  };

  return (
    <form noValidate onSubmit={envoyer} className={`${carte} flex flex-col gap-5`}>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-fichiers`} className={etiquette}>
          Fichiers
        </label>
        <input
          ref={champFichiers}
          id={`${ids}-fichiers`}
          type="file"
          multiple
          // aria-disabled plutôt que disabled : le champ reste focalisable et
          // lu pendant l'envoi ; la garde empêche d'ouvrir le sélecteur.
          aria-disabled={occupe || undefined}
          onClick={(e) => {
            if (occupe) e.preventDefault();
          }}
          onDrop={(e) => {
            if (occupe) e.preventDefault();
          }}
          onChange={(e) => {
            if (occupe) return;
            setFichiers(Array.from(e.target.files ?? []));
            setErreur(null);
          }}
          aria-invalid={erreur ? true : undefined}
          aria-describedby={erreur ? `${ids}-erreur ${ids}-aide` : `${ids}-aide`}
          className={`min-h-11 max-w-full text-sm ${focus}`}
        />
        <p id={`${ids}-aide`} className={aide}>
          Plusieurs fichiers d'un coup, {tailleLisible(TAILLE_MAX)} au plus chacun.
        </p>
        {erreur && (
          <p key={nErreur} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {erreur}
          </p>
        )}
      </div>

      {fichiers.length > 0 && (
        <ul aria-label="Fichiers choisis" className="m-0 flex list-none flex-col gap-2 p-0">
          {fichiers.map((f, i) => (
            <li key={`${f.name}-${i}`} className="flex flex-col gap-1 rounded-xl border border-encre/10 bg-fond-vide px-3 py-2 text-sm">
              <span className="flex flex-wrap justify-between gap-x-3">
                <span className="min-w-0 font-bold text-encre [overflow-wrap:anywhere]">{f.name}</span>
                <span className={f.size > TAILLE_MAX ? "font-bold text-alerte" : "text-texte-discret"}>
                  {tailleLisible(f.size)}
                  {f.size > TAILLE_MAX && ` : plus de ${tailleLisible(TAILLE_MAX)}`}
                </span>
              </span>
              {occupe && <BarreEnvoi nom={f.name} fraction={progres[i] ?? 0} preparation={preparation[i] ?? false} annoncer={annoncer} />}
            </li>
          ))}
        </ul>
      )}

      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-legende`} className={etiquette}>
          Légende <span className="font-normal text-texte-discret">(facultative, pour tous ces fichiers)</span>
        </label>
        <input id={`${ids}-legende`} type="text" value={legende} onChange={(e) => setLegende(e.target.value)} readOnly={occupe} className={champ} />
      </div>

      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            {occupe ? "Envoi…" : "Envoyer"}
          </button>
          {occupe ? (
            <button type="button" onClick={() => arret.current?.abort()} className={`${bouton} border border-encre/20 bg-white text-encre`}>
              Annuler l'envoi
            </button>
          ) : (
            <Link to={retour} className={lienDiscret}>
              Annuler
            </Link>
          )}
        </div>
        {alerte && (
          <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-alerte">
            {alerte}
          </p>
        )}
      </div>
    </form>
  );
}
