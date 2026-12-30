import { useRef, useState, type ReactNode } from "react";
import { ApiError } from "../../api/client";
import { readableSize } from "../../api/directUpload";
import { PROJECT_FILE_MAX_SIZE as MAX_SIZE, useDropFiles, type UploadResult } from "../../api/projectUpload";

// Glisser-déposer des fichiers sur la liste d'un dossier (v1 `vault-drop`) :
// l'envoi prend le même chemin que « Envoyer des fichiers » (envoi direct
// `project_upload`, jusqu'à 5 Go par fichier, chaque fichier part seul et un
// échec n'empêche pas les autres d'arriver). Rien pour un lecteur : sans
// `actif`, la liste est rendue telle quelle. La zone s'encadre au survol d'un
// fichier ; le glisser d'une ligne (« Rangés à la main ») n'est pas un fichier
// et ne l'allume pas. L'alternative au clavier reste « + Nouveau › Fichiers ».

const ROW_TYPE = "application/x-semisto-ligne";

export const fileGate = (e: { dataTransfer: DataTransfer | null }) =>
  !!e.dataTransfer && Array.from(e.dataTransfer.types ?? []).includes("Files") && !Array.from(e.dataTransfer.types).includes(ROW_TYPE);
export { ROW_TYPE };

const reason = (code: string) =>
  code === "too_large" ? `plus de ${readableSize(MAX_SIZE)}` : code === "read_only_project" ? "projet en lecture seule" : "envoi interrompu";
const added = (n: number) => (n === 1 ? "1 fichier ajouté." : `${n} fichiers ajoutés.`);
const rates = (failures: UploadResult["echecs"]) =>
  `${failures.length === 1 ? "Ce fichier n'a pas pu être ajouté" : `Ces ${failures.length} fichiers n'ont pas pu être ajoutés`} : ${failures
    .map((e) => `${e.nom} (${reason(e.code)})`)
    .join(", ")}.`;

export function UploadOnList({
  projetId: projectId,
  vaultId,
  hubId,
  actif: active,
  announce,
  children,
}: {
  projetId: number;
  vaultId: number;
  hubId: number;
  actif: boolean;
  announce: (sentence: string) => void;
  children: ReactNode;
}) {
  const drop = useDropFiles(projectId);
  const [hover, setHover] = useState(false);
  const [alert, setAlert] = useState<string | null>(null);
  const [nAlert, setNAlert] = useState(0);
  const [progress, setProgress] = useState<number[]>([]);
  const [names, setNames] = useState<string[]>([]);
  // dragenter / dragleave se déclenchent aussi sur les enfants : on compte.
  const depth = useRef(0);
  const busy = drop.isPending;

  if (!active) return <>{children}</>;

  const refuse = (sentence: string) => {
    setAlert(sentence);
    setNAlert((n) => n + 1);
  };

  const launch = (files: File[]) => {
    if (busy || files.length === 0) return;
    const heavy = files.filter((f) => f.size > MAX_SIZE);
    if (heavy.length > 0) {
      refuse(`${heavy.map((f) => f.name).join(", ")} : plus de ${readableSize(MAX_SIZE)}, c'est le maximum pour un fichier du projet.`);
      return;
    }
    setAlert(null);
    setNames(files.map((f) => f.name));
    setProgress(files.map(() => 0));
    announce(files.length === 1 ? "Envoi de 1 fichier…" : `Envoi de ${files.length} fichiers…`);
    drop.mutate(
      { vaultId, hubId, fichiers: files, caption: "", progres: (i, x) => setProgress((p) => p.map((v, j) => (j === i ? x : v))) },
      {
        onSuccess: (r) => {
          if (r.poses.length > 0) announce(r.echecs.length > 0 ? `${added(r.poses.length)} ${rates(r.echecs)}` : added(r.poses.length));
          if (r.echecs.length > 0) refuse(rates(r.echecs));
        },
        onError: (e) =>
          refuse(e instanceof ApiError && e.code === "read_only_project" ? "Tu lis ce projet sans pouvoir y écrire." : "Les fichiers n'ont pas pu être envoyés. Réessaie."),
      },
    );
  };

  return (
    <div
      data-testid="depot-liste"
      className={`relative flex flex-col gap-3 rounded-xl ${hover ? "outline-2 outline-dashed outline-offset-4 outline-prune" : ""}`}
      onDragEnter={(e) => {
        if (!fileGate(e)) return;
        depth.current += 1;
        setHover(true);
      }}
      onDragOver={(e) => {
        if (!fileGate(e)) return;
        e.preventDefault();
        e.dataTransfer.dropEffect = "copy";
      }}
      onDragLeave={(e) => {
        if (!fileGate(e)) return;
        depth.current = Math.max(0, depth.current - 1);
        if (depth.current === 0) setHover(false);
      }}
      onDrop={(e) => {
        if (!fileGate(e)) return;
        e.preventDefault();
        depth.current = 0;
        setHover(false);
        launch(Array.from(e.dataTransfer.files));
      }}
    >
      {hover && (
        <p aria-hidden="true" className="pointer-events-none absolute inset-0 z-20 m-0 flex items-center justify-center rounded-xl bg-tuile-lavande/90 text-center text-base font-bold text-encre">
          Dépose les fichiers pour les envoyer dans ce dossier
        </p>
      )}
      {children}
      {busy && (
        <ul aria-label="Envoi en cours" className="m-0 flex list-none flex-col gap-1 p-0 text-sm text-encre-douce">
          {names.map((name, i) => (
            <li key={`${name}-${i}`} className="flex flex-wrap items-center gap-2">
              <span className="min-w-0 [overflow-wrap:anywhere]">{name}</span>
              <progress aria-label={`Envoi de ${name}`} max={1} value={progress[i] ?? 0} className="h-2 w-32" />
            </li>
          ))}
        </ul>
      )}
      {alert && (
        <p key={nAlert} role="alert" className="m-0 text-sm font-bold text-alerte">
          {alert}
        </p>
      )}
    </div>
  );
}
