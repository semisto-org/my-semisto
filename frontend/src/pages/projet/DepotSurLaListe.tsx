import { useRef, useState, type ReactNode } from "react";
import { ApiError } from "../../api/client";
import { tailleLisible } from "../../api/envoiDirect";
import { TAILLE_MAX_FICHIER_PROJET as TAILLE_MAX, useDeposerFichiers, type ResultatDepot } from "../../api/projectUpload";

// Glisser-déposer des fichiers sur la liste d'un dossier (v1 `vault-drop`) :
// l'envoi prend le même chemin que « Envoyer des fichiers » (envoi direct
// `project_upload`, jusqu'à 5 Go par fichier, chaque fichier part seul et un
// échec n'empêche pas les autres d'arriver). Rien pour un lecteur : sans
// `actif`, la liste est rendue telle quelle. La zone s'encadre au survol d'un
// fichier ; le glisser d'une ligne (« Rangés à la main ») n'est pas un fichier
// et ne l'allume pas. L'alternative au clavier reste « + Nouveau › Fichiers ».

const TYPE_LIGNE = "application/x-semisto-ligne";

export const porteDesFichiers = (e: { dataTransfer: DataTransfer | null }) =>
  !!e.dataTransfer && Array.from(e.dataTransfer.types ?? []).includes("Files") && !Array.from(e.dataTransfer.types).includes(TYPE_LIGNE);
export { TYPE_LIGNE };

const raison = (code: string) =>
  code === "too_large" ? `plus de ${tailleLisible(TAILLE_MAX)}` : code === "read_only_project" ? "projet en lecture seule" : "envoi interrompu";
const ajoutes = (n: number) => (n === 1 ? "1 fichier ajouté." : `${n} fichiers ajoutés.`);
const rates = (echecs: ResultatDepot["echecs"]) =>
  `${echecs.length === 1 ? "Ce fichier n'a pas pu être ajouté" : `Ces ${echecs.length} fichiers n'ont pas pu être ajoutés`} : ${echecs
    .map((e) => `${e.nom} (${raison(e.code)})`)
    .join(", ")}.`;

export function DepotSurLaListe({
  projetId,
  vaultId,
  hubId,
  actif,
  annoncer,
  children,
}: {
  projetId: number;
  vaultId: number;
  hubId: number;
  actif: boolean;
  annoncer: (phrase: string) => void;
  children: ReactNode;
}) {
  const deposer = useDeposerFichiers(projetId);
  const [survol, setSurvol] = useState(false);
  const [alerte, setAlerte] = useState<string | null>(null);
  const [nAlerte, setNAlerte] = useState(0);
  const [progres, setProgres] = useState<number[]>([]);
  const [noms, setNoms] = useState<string[]>([]);
  // dragenter / dragleave se déclenchent aussi sur les enfants : on compte.
  const profondeur = useRef(0);
  const occupe = deposer.isPending;

  if (!actif) return <>{children}</>;

  const refuser = (phrase: string) => {
    setAlerte(phrase);
    setNAlerte((n) => n + 1);
  };

  const lancer = (fichiers: File[]) => {
    if (occupe || fichiers.length === 0) return;
    const lourds = fichiers.filter((f) => f.size > TAILLE_MAX);
    if (lourds.length > 0) {
      refuser(`${lourds.map((f) => f.name).join(", ")} : plus de ${tailleLisible(TAILLE_MAX)}, c'est le maximum pour un fichier du projet.`);
      return;
    }
    setAlerte(null);
    setNoms(fichiers.map((f) => f.name));
    setProgres(fichiers.map(() => 0));
    annoncer(fichiers.length === 1 ? "Envoi de 1 fichier…" : `Envoi de ${fichiers.length} fichiers…`);
    deposer.mutate(
      { vaultId, hubId, fichiers, caption: "", progres: (i, x) => setProgres((p) => p.map((v, j) => (j === i ? x : v))) },
      {
        onSuccess: (r) => {
          if (r.poses.length > 0) annoncer(r.echecs.length > 0 ? `${ajoutes(r.poses.length)} ${rates(r.echecs)}` : ajoutes(r.poses.length));
          if (r.echecs.length > 0) refuser(rates(r.echecs));
        },
        onError: (e) =>
          refuser(e instanceof ApiError && e.code === "read_only_project" ? "Tu lis ce projet sans pouvoir y écrire." : "Les fichiers n'ont pas pu être envoyés. Réessaie."),
      },
    );
  };

  return (
    <div
      data-testid="depot-liste"
      className={`relative flex flex-col gap-3 rounded-xl ${survol ? "outline-2 outline-dashed outline-offset-4 outline-brand-600" : ""}`}
      onDragEnter={(e) => {
        if (!porteDesFichiers(e)) return;
        profondeur.current += 1;
        setSurvol(true);
      }}
      onDragOver={(e) => {
        if (!porteDesFichiers(e)) return;
        e.preventDefault();
        e.dataTransfer.dropEffect = "copy";
      }}
      onDragLeave={(e) => {
        if (!porteDesFichiers(e)) return;
        profondeur.current = Math.max(0, profondeur.current - 1);
        if (profondeur.current === 0) setSurvol(false);
      }}
      onDrop={(e) => {
        if (!porteDesFichiers(e)) return;
        e.preventDefault();
        profondeur.current = 0;
        setSurvol(false);
        lancer(Array.from(e.dataTransfer.files));
      }}
    >
      {survol && (
        <p aria-hidden="true" className="pointer-events-none absolute inset-0 z-20 m-0 flex items-center justify-center rounded-xl bg-tuile-lavande/90 text-center text-base font-bold text-encre">
          Dépose les fichiers pour les envoyer dans ce dossier
        </p>
      )}
      {children}
      {occupe && (
        <ul aria-label="Envoi en cours" className="m-0 flex list-none flex-col gap-1 p-0 text-sm text-encre-douce">
          {noms.map((nom, i) => (
            <li key={`${nom}-${i}`} className="flex flex-wrap items-center gap-2">
              <span className="min-w-0 [overflow-wrap:anywhere]">{nom}</span>
              <progress aria-label={`Envoi de ${nom}`} max={1} value={progres[i] ?? 0} className="h-2 w-32" />
            </li>
          ))}
        </ul>
      )}
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-alerte">
          {alerte}
        </p>
      )}
    </div>
  );
}
