import { useCallback, useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { readableSize } from "../../api/directUpload";
import { folderLinkOrLens, useDocumentComposer, type DocumentComposer } from "../../api/projectDocument";
import { PROJECT_FILE_MAX_SIZE as MAX_SIZE, useDropFiles, type UploadResult } from "../../api/projectUpload";
import { SendingBar } from "./SendingBar";
import { help as helpClass, button as buttonClass, card as cardClass, field as fieldClass, Loading, Header, label as labelClass, focus, NotFound, subtleLink as subtleLinkClass, useAlert } from "./editing";

// « Envoyer des fichiers » dans un dossier d'un coffre, d'après la v1
// (uploads#create, #815) : plusieurs fichiers d'un coup, une légende commune.
// Chaque fichier part seul par l'envoi direct, dans le hub du projet ; un
// fichier qui échoue n'empêche pas les autres d'arriver, et l'écran nomme
// ceux qui ne sont pas passés. Les gros fichiers (jusqu'à 5 Go, le plafond de la
// v1) partent aussi par l'envoi direct, avec leur progression et un bouton pour
// annuler. Le glisser-déposer sur la liste du dossier (`UploadOnList`) prend le même chemin d'envoi.

const reason = (code: string) =>
  code === "too_large" ? `plus de ${readableSize(MAX_SIZE)}` : code === "read_only_project" ? "projet en lecture seule" : "envoi interrompu";

const added = (n: number) => (n === 1 ? "1 fichier ajouté." : `${n} fichiers ajoutés.`);
const rates = (failures: UploadResult["failures"]) =>
  `${failures.length === 1 ? "Ce fichier n'a pas pu être ajouté" : `Ces ${failures.length} fichiers n'ont pas pu être ajoutés`} : ${failures
    .map((e) => `${e.name} (${reason(e.code)})`)
    .join(", ")}.`;

export function SendFiles() {
  const { id } = useParams();
  const projectId = Number(id);
  const valid = Number.isInteger(projectId) && projectId > 0;
  const [params] = useSearchParams();
  const query = useDocumentComposer(projectId, params.get("folder"));
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const c = query.data;
  const back = c ? folderLinkOrLens(projectId, c.vault.id, params) : `/projects/${projectId}/documents`;
  const refusal = query.error instanceof ApiError ? query.error : null;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {!valid || (!c && refusal && [403, 404].includes(refusal.status)) ? (
        <NotFound
          h1={h1}
          link={valid ? `/projects/${projectId}/documents` : "/projects"}
          labelLink={valid ? "Voir les documents du projet" : "Voir les projets"}
          text={
            refusal?.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas y envoyer de fichier."
              : "Ce dossier est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : c ? (
        <>
          <Header return_to={back} labelBack={c.vault.title} project={c.project.name} title="Envoyer des fichiers" h1={h1} />
          <Form projectId={projectId} return_to={back} composer={c} />
        </>
      ) : (
        <>
          <Header return_to={back} labelBack="Documents" title="Envoyer des fichiers" h1={h1} />
          <Loading text="Chargement du dossier…" error={query.isError} retry={() => void query.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function Form({ projectId, return_to: back, composer }: { projectId: number; return_to: string; composer: DocumentComposer }) {
  const ids = useId();
  const navigate = useNavigate();
  const drop = useDropFiles(projectId);
  const fileField = useRef<HTMLInputElement>(null);
  const [files, setFiles] = useState<File[]>([]);
  const [caption, setCaption] = useState("");
  const [progress, setProgress] = useState<number[]>([]);
  const [preparation, setPreparation] = useState<boolean[]>([]);
  const [announcement, setAnnouncement] = useState("");
  const stop = useRef<AbortController | null>(null);
  const timer = useRef<number | undefined>(undefined);
  const announce = useCallback((t: string) => {
    setAnnouncement("");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setAnnouncement(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const busy = drop.isPending;
  const tooHeavy = files.filter((f) => f.size > MAX_SIZE);

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    const refusal =
      files.length === 0
        ? "Choisis au moins un fichier."
        : tooHeavy.length > 0
          ? `Retire ${tooHeavy.length === 1 ? "le fichier" : "les fichiers"} de plus de ${readableSize(MAX_SIZE)} : c'est le maximum pour un fichier du projet.`
          : null;
    setAlert(null);
    if (refusal) {
      setError(refusal);
      setNError((n) => n + 1);
      fileField.current?.focus();
      return;
    }
    setError(null);
    setProgress(files.map(() => 0));
    setPreparation(files.map(() => true));
    const check = new AbortController();
    stop.current = check;
    drop.mutate(
      {
        vaultId: composer.vault.id,
        hubId: composer.project.hub_id,
        files: files,
        caption: caption.trim(),
        signal: check.signal,
        progress: (i, x) => setProgress((p) => p.map((v, j) => (j === i ? x : v))),
        step: (i, t) => setPreparation((p) => p.map((v, j) => (j === i ? t === "empreinte" : v))),
      },
      {
        onSuccess: (r) => {
          if (r.placed.length > 0) {
            navigate(back, { state: { announcement: r.failures.length > 0 ? `${added(r.placed.length)} ${rates(r.failures)}` : added(r.placed.length) } });
            return;
          }
          setAlert(rates(r.failures));
        },
        onError: (err) => {
          if (check.signal.aborted) {
            announce("Envoi annulé. Aucun fichier n'a été ajouté.");
            fileField.current?.focus();
            return;
          }
          setAlert(
            err instanceof ApiError && err.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire."
              : "Les fichiers n'ont pas pu être envoyés. Réessaie.",
          );
        },
      },
    );
  };

  return (
    <form noValidate onSubmit={send} className={`${cardClass} flex flex-col gap-5`}>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-fichiers`} className={labelClass}>
          Fichiers
        </label>
        <input
          ref={fileField}
          id={`${ids}-fichiers`}
          type="file"
          multiple
          // aria-disabled plutôt que disabled : le champ reste focalisable et
          // lu pendant l'envoi ; la garde empêche d'ouvrir le sélecteur.
          aria-disabled={busy || undefined}
          onClick={(e) => {
            if (busy) e.preventDefault();
          }}
          onDrop={(e) => {
            if (busy) e.preventDefault();
          }}
          onChange={(e) => {
            if (busy) return;
            setFiles(Array.from(e.target.files ?? []));
            setError(null);
          }}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${ids}-erreur ${ids}-aide` : `${ids}-aide`}
          className={`min-h-11 max-w-full text-sm ${focus}`}
        />
        <p id={`${ids}-aide`} className={helpClass}>
          Plusieurs fichiers d'un coup, {readableSize(MAX_SIZE)} au plus chacun.
        </p>
        {error && (
          <p key={nError} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
      </div>

      {files.length > 0 && (
        <ul aria-label="Fichiers choisis" className="m-0 flex list-none flex-col gap-2 p-0">
          {files.map((f, i) => (
            <li key={`${f.name}-${i}`} className="flex flex-col gap-1 rounded-xl border border-encre/10 bg-fond-vide px-3 py-2 text-sm">
              <span className="flex flex-wrap justify-between gap-x-3">
                <span className="min-w-0 font-bold text-encre [overflow-wrap:anywhere]">{f.name}</span>
                <span className={f.size > MAX_SIZE ? "font-bold text-alerte" : "text-texte-discret"}>
                  {readableSize(f.size)}
                  {f.size > MAX_SIZE && ` : plus de ${readableSize(MAX_SIZE)}`}
                </span>
              </span>
              {busy && <SendingBar name={f.name} fraction={progress[i] ?? 0} preparation={preparation[i] ?? false} announce={announce} />}
            </li>
          ))}
        </ul>
      )}

      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-legende`} className={labelClass}>
          Légende <span className="font-normal text-texte-discret">(facultative, pour tous ces fichiers)</span>
        </label>
        <input id={`${ids}-legende`} type="text" value={caption} onChange={(e) => setCaption(e.target.value)} readOnly={busy} className={fieldClass} />
      </div>

      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {busy ? "Envoi…" : "Envoyer"}
          </button>
          {busy ? (
            <button type="button" onClick={() => stop.current?.abort()} className={`${buttonClass} border border-encre/20 bg-white text-encre`}>
              Annuler l'envoi
            </button>
          ) : (
            <Link to={back} className={subtleLinkClass}>
              Annuler
            </Link>
          )}
        </div>
        {alert && (
          <p key={nAlert} role="alert" className="m-0 text-sm font-bold text-alerte">
            {alert}
          </p>
        )}
      </div>
    </form>
  );
}
