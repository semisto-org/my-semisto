import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { folderLink, folderLinkOrLens, useDocumentComposer } from "../../api/projectDocument";
import { useCreateFolder, useMoveFolder, useFolderDestinations, useRenameFolder, type Destinations } from "../../api/projectFolder";
import { useFocusAfter } from "../hub/SettingsLayout";
import { button as buttonClass, card as cardClass, Loading, TitleField, Header, label as labelClass, focus, NotFound, subtleLink as subtleLinkClass, useAlert } from "./editing";

// Les dossiers d'un coffre, d'après la v1 : « Dossier » dans le menu
// « + Nouveau » (vault_folders#create), puis renommer et déplacer un dossier
// (la barre de sélection, `VaultBulk`). Un dossier va dans un dossier voisin
// ou un cran plus haut, comme en v1. La racine d'un coffre est l'outil
// lui-même : elle ne se renomme ni ne se déplace d'ici.

const MISSING_NAME = "Donne un nom au dossier.";
const folderRefusal = (e: unknown, defaultValue: string) => {
  if (!(e instanceof ApiError)) return defaultValue;
  switch (e.code) {
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    case "title_required":
      return MISSING_NAME;
    case "invalid_destination":
    case "not_movable":
      return "Ce dossier ne peut pas aller là. Choisis une autre destination.";
    default:
      return defaultValue;
  }
};

export function NewFolder() {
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
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas y créer de dossier."
              : "Ce dossier est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : c ? (
        <>
          <Header return_to={back} labelBack={c.vault.title} project={c.project.name} title="Nouveau dossier" h1={h1} />
          <NewForm projectId={projectId} folderId={c.vault.id} return_to={back} />
        </>
      ) : (
        <>
          <Header return_to={back} labelBack="Documents" title="Nouveau dossier" h1={h1} />
          <Loading text="Chargement du dossier…" error={query.isError} retry={() => void query.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function NewForm({ projectId, folderId: currentFolderId, return_to: back }: { projectId: number; folderId: number; return_to: string }) {
  const ids = useId();
  const navigate = useNavigate();
  const create = useCreateFolder(projectId);
  const field = useRef<HTMLInputElement>(null);
  const [name, setName] = useState("");
  const [error, setError] = useState<string | undefined>();
  const [nError, setNError] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const returnFocus = useFocusAfter();
  const busy = create.isPending;

  const refuseName = (t: string) => {
    setError(t);
    setNError((n) => n + 1);
    returnFocus(() => field.current);
  };

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    setAlert(null);
    if (!name.trim()) return refuseName(MISSING_NAME);
    setError(undefined);
    create.mutate(
      { vaultId: currentFolderId, title: name.trim() },
      {
        onSuccess: () => navigate(back, { state: { announcement: "Dossier créé." } }),
        onError: (err) => {
          const t = folderRefusal(err, "Le dossier n'a pas pu être créé. Ta saisie est gardée.");
          if (t === MISSING_NAME) refuseName(t);
          else setAlert(t);
        },
      },
    );
  };

  return (
    <form noValidate onSubmit={send} className={`${cardClass} flex flex-col gap-5`}>
      <TitleField ids={ids} label="Nom du dossier" title={name} setTitle={setName} error={error} itemKey={nError} busy={busy} titleField={field} />
      <Buttons busy={busy} label="Créer le dossier" inProgress="Création…" return_to={back} alert={alert} nAlert={nAlert} />
    </form>
  );
}

function Buttons({
  busy,
  label,
  inProgress,
  return_to: back,
  alert,
  nAlert,
}: {
  busy: boolean;
  label: string;
  inProgress: string;
  return_to?: string;
  alert: string | null;
  nAlert: number;
}) {
  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {busy ? inProgress : label}
        </button>
        {back && (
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
  );
}

export function EditFolder() {
  const { id, folderId } = useParams();
  const projectId = Number(id);
  const currentFolderId = Number(folderId);
  const valid = [projectId, currentFolderId].every((n) => Number.isInteger(n) && n > 0);
  const query = useFolderDestinations(projectId, currentFolderId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const d = query.data;
  const back = valid ? folderLink(projectId, currentFolderId) : "/projects";
  const refusal = query.error instanceof ApiError ? query.error : null;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {!valid || (!d && refusal && [403, 404, 422].includes(refusal.status)) ? (
        <NotFound
          h1={h1}
          link={valid ? back : "/projects"}
          labelLink={valid ? "Revenir au dossier" : "Voir les projets"}
          text={
            refusal?.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas modifier ce dossier."
              : refusal?.code === "root_folder"
                ? "Ce dossier est la racine des documents : il ne se renomme ni ne se déplace."
                : "Ce dossier est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : d ? (
        <>
          <Header return_to={back} labelBack={d.folder.title} title="Modifier le dossier" h1={h1} />
          <Rename projectId={projectId} data={d} return_to={back} />
          <Move projectId={projectId} data={d} return_to={back} />
        </>
      ) : (
        <>
          <Header return_to={back} labelBack="Documents" title="Modifier le dossier" h1={h1} />
          <Loading text="Chargement du dossier…" error={query.isError} retry={() => void query.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function Rename({ projectId, data, return_to: back }: { projectId: number; data: Destinations; return_to: string }) {
  const ids = useId();
  const navigate = useNavigate();
  const rename = useRenameFolder(projectId, data.folder.id);
  const field = useRef<HTMLInputElement>(null);
  const [name, setName] = useState(data.folder.title);
  const [error, setError] = useState<string | undefined>();
  const [nError, setNError] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const returnFocus = useFocusAfter();
  const busy = rename.isPending;

  const refuseName = (t: string) => {
    setError(t);
    setNError((n) => n + 1);
    returnFocus(() => field.current);
  };

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    setAlert(null);
    if (!name.trim()) return refuseName(MISSING_NAME);
    setError(undefined);
    rename.mutate(name.trim(), {
      onSuccess: () => navigate(back, { state: { announcement: "Dossier renommé." } }),
      onError: (err) => {
        const t = folderRefusal(err, "Le dossier n'a pas pu être renommé. Ta saisie est gardée.");
        if (t === MISSING_NAME) refuseName(t);
        else setAlert(t);
      },
    });
  };

  return (
    <section aria-labelledby={`${ids}-t`} className={`${cardClass} flex flex-col gap-4`}>
      <h2 id={`${ids}-t`} className="m-0 text-lg font-black text-encre">
        Renommer
      </h2>
      <form noValidate onSubmit={send} className="flex flex-col gap-4">
        <TitleField ids={ids} label="Nom du dossier" title={name} setTitle={setName} error={error} itemKey={nError} busy={busy} titleField={field} />
        <Buttons busy={busy} label="Renommer" inProgress="Enregistrement…" alert={alert} nAlert={nAlert} />
      </form>
    </section>
  );
}

function Move({ projectId, data, return_to: back }: { projectId: number; data: Destinations; return_to: string }) {
  const ids = useId();
  const navigate = useNavigate();
  const move = useMoveFolder(projectId, data.folder.id);
  const group = useRef<HTMLFieldSetElement>(null);
  const [choice, setChoice] = useState<number | null>(null);
  const [error, setError] = useState<string | undefined>();
  const [nError, setNError] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const returnFocus = useFocusAfter();
  const busy = move.isPending;
  const { destinations, folder } = data;

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    setAlert(null);
    const target = destinations.find((x) => x.id === choice);
    if (!target) {
      setError("Choisis où ranger ce dossier.");
      setNError((n) => n + 1);
      returnFocus(() => group.current?.querySelector<HTMLInputElement>("input") ?? null);
      return;
    }
    setError(undefined);
    move.mutate(target.id, {
      onSuccess: () => navigate(folderLink(projectId, folder.id), { state: { announcement: `Dossier déplacé dans « ${target.title} ».` } }),
      onError: (err) => setAlert(folderRefusal(err, "Le dossier n'a pas pu être déplacé.")),
    });
  };

  return (
    <section aria-labelledby={`${ids}-t`} className={`${cardClass} flex flex-col gap-4`}>
      <h2 id={`${ids}-t`} className="m-0 text-lg font-black text-encre">
        Déplacer
      </h2>
      {destinations.length === 0 ? (
        <p className="m-0 text-encre-douce">
          Aucun autre dossier où le ranger : il n'a pas de dossier voisin.{" "}
          <Link to={back} className={`font-bold text-prune underline ${focus}`}>
            Revenir au dossier
          </Link>
        </p>
      ) : (
        <form noValidate onSubmit={send} className="flex flex-col gap-4">
          <fieldset
            ref={group}
            aria-invalid={error ? true : undefined}
            aria-describedby={error ? `${ids}-erreur` : undefined}
            className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0"
          >
            <legend className={`${labelClass} mb-1`}>Déplacer « {folder.title} » dans</legend>
            {destinations.map((x) => (
              <label key={x.id} className="flex min-h-11 items-center gap-2 text-[15px] text-encre">
                <input
                  type="radio"
                  name={`${ids}-cible`}
                  checked={choice === x.id}
                  onChange={() => {
                    if (!busy) setChoice(x.id);
                  }}
                  className="h-5 w-5 flex-none"
                />
                <span className="min-w-0 [overflow-wrap:anywhere]">
                  {x.title}
                  {x.higher && (
                    <>
                      {" "}
                      <span className="text-texte-discret">(un cran plus haut)</span>
                    </>
                  )}
                </span>
              </label>
            ))}
            {error && (
              <p key={nError} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
                {error}
              </p>
            )}
          </fieldset>
          <Buttons busy={busy} label="Déplacer" inProgress="Déplacement…" alert={alert} nAlert={nAlert} />
        </form>
      )}
    </section>
  );
}
