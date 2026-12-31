import { createContext, useContext, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { ApiError } from "../../api/client";
import { readableSize } from "../../api/directUpload";
import { useAlbumSession, useDropDocuments, useRemoveDocument, type TrainerTools } from "../../api/memberActivities";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";

// Les gestes du formateur sur une activité (v1 `academy/_document_upload`,
// `_document_item`, `_session_album`, ISC-267/269) : déposer des documents
// destinés aux participant·es, en retirer un, poser l'album photo d'une
// session. Ils servent la fiche (un formateur qui la lit sans y être inscrit)
// et l'Espace formateur ; `cle` est la requête relue après chaque geste.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const labelClass = "block text-xs font-semibold uppercase tracking-wide text-texte-discret";
const fieldClass = `mt-1.5 block min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 py-2 text-sm text-encre ${focus}`;
const helpClass = "m-0 mt-1 text-xs text-texte-discret";
const primaryClass = `inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-semibold text-white hover:bg-encre-douce ${focus}`;
const secondaryClass = `inline-flex min-h-11 items-center rounded-lg px-3 text-sm font-medium text-texte-discret hover:text-encre ${focus}`;
const UPLOAD_TITLE = "activite-depot-titre";

type Context = { activityId: number; tools: TrainerTools; key: readonly unknown[]; announce: (m: string) => void };
const ContextActions = createContext<Context | null>(null);

function messageOf(err: unknown, fallback: string) {
  const message = err instanceof ApiError ? (err.details.error as { message?: unknown } | undefined)?.message : null;
  return typeof message === "string" ? message : fallback;
}

// Le fournisseur : sans `outils` (pas formateur, ou prise d'identité), aucun geste ne s'affiche.
export function TrainerActions({
  activityId,
  tools: tools,
  itemKey: key,
  children,
}: {
  activityId: number;
  tools: TrainerTools | null;
  itemKey: readonly unknown[];
  children: ReactNode;
}) {
  const [announcement, announce] = useAnnouncer();
  if (!tools) return <>{children}</>;
  return (
    <ContextActions.Provider value={{ activityId, tools: tools, key: key, announce }}>
      {children}
      <p role="status" className="sr-only" data-testid="formateur-annonce">
        {announcement}
      </p>
    </ContextActions.Provider>
  );
}

// « Ajouter un document » : plusieurs fichiers, une cible (général ou une session), un nom facultatif.
export function DocumentUpload() {
  const g = useContext(ContextActions);
  if (!g) return null;
  return <UploadForm g={g} />;
}

function UploadForm({ g }: { g: Context }) {
  const id = useId();
  const fileField = useRef<HTMLInputElement>(null);
  const form = useRef<HTMLFormElement>(null);
  const [files, setFiles] = useState<File[]>([]);
  const [target, setTarget] = useState("");
  const [name, setName] = useState("");
  const [progress, setProgress] = useState<number | null>(null);
  const [error, setError, nError] = useAlertText();
  const drop = useDropDocuments(g.activityId, g.key);
  const limited = readableSize(g.tools.max_bytes);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (drop.isPending) return;
    const tooHeavy = files.find((f) => f.size > g.tools.max_bytes);
    const problem =
      files.length === 0 ? "Choisis au moins un fichier." : tooHeavy ? `Le fichier « ${tooHeavy.name} » dépasse la limite de ${limited}.` : null;
    if (problem) {
      setError(problem);
      fileField.current?.focus();
      return;
    }
    setError(null);
    setProgress(0);
    drop.mutate(
      { files: files, session_id: target, name: name, onProgress: setProgress },
      {
        onSuccess: ({ notice }) => {
          setProgress(null);
          form.current?.reset();
          setFiles([]);
          setName("");
          g.announce(notice);
        },
        onError: (err) => {
          setProgress(null);
          setError(messageOf(err, "Les documents n'ont pas pu être déposés. Réessaie dans un instant."));
          fileField.current?.focus();
        },
      },
    );
  };

  return (
    <section aria-labelledby={UPLOAD_TITLE} className="rounded-2xl border border-encre/10 bg-white p-5" data-testid="formateur-depot">
      <h3 id={UPLOAD_TITLE} tabIndex={-1} className="m-0 text-lg font-[family-name:var(--font-display)] font-medium text-encre focus:outline-none">
        Ajouter un document
      </h3>
      <form ref={form} noValidate onSubmit={send} className="mt-4 flex flex-col gap-4">
        <div>
          <label htmlFor={`${id}-fichiers`} className={labelClass}>
            Fichier(s)
          </label>
          <input
            ref={fileField}
            id={`${id}-fichiers`}
            type="file"
            multiple
            onChange={(e) => {
              setFiles(Array.from(e.target.files ?? []));
              setError(null);
            }}
            aria-invalid={error ? true : undefined}
            aria-describedby={error ? `${id}-aide ${id}-erreur` : `${id}-aide`}
            className={`${fieldClass} py-2`}
          />
          <p id={`${id}-aide`} className={helpClass}>
            Plusieurs fichiers d'un coup, {limited} au maximum par fichier.
          </p>
        </div>
        <div>
          <label htmlFor={`${id}-cible`} className={labelClass}>
            Rattacher à
          </label>
          <select id={`${id}-cible`} value={target} onChange={(e) => setTarget(e.target.value)} className={fieldClass}>
            <option value="">Général (non lié à une session)</option>
            {g.tools.sessions.map((s) => (
              <option key={s.id} value={s.id}>
                {s.label}
              </option>
            ))}
          </select>
        </div>
        <div>
          <label htmlFor={`${id}-nom`} className={labelClass}>
            Nom
          </label>
          <input
            id={`${id}-nom`}
            type="text"
            maxLength={255}
            autoComplete="off"
            value={name}
            onChange={(e) => setName(e.target.value)}
            aria-describedby={`${id}-nom-aide`}
            className={fieldClass}
          />
          <p id={`${id}-nom-aide`} className={helpClass}>
            Facultatif : sans nom, celui du fichier est repris.
          </p>
        </div>
        {error && (
          <p key={nError} id={`${id}-erreur`} role="alert" className="m-0 text-sm font-medium text-[#B01A19]" data-testid="formateur-depot-erreur">
            {error}
          </p>
        )}
        {progress !== null && drop.isPending && (
          <p className="m-0 text-sm text-texte-discret" data-testid="formateur-depot-progres">
            Envoi : {Math.round(progress * 100)} %
          </p>
        )}
        <div>
          <button type="submit" aria-disabled={drop.isPending || undefined} className={primaryClass}>
            {drop.isPending ? "Envoi en cours…" : "Envoyer"}
          </button>
        </div>
      </form>
    </section>
  );
}

// « Supprimer » sur un document : une confirmation dans la page, puis la corbeille.
export function DocumentRemoval({ documentId, name: name }: { documentId: number; name: string }) {
  const g = useContext(ContextActions);
  if (!g) return null;
  return <Removal g={g} documentId={documentId} name={name} />;
}

function Removal({ g, documentId, name: name }: { g: Context; documentId: number; name: string }) {
  const button = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  const [error, setError, nError] = useAlertText();
  const remove = useRemoveDocument(g.activityId, g.key);
  return (
    <span className={`flex flex-col items-end gap-2 ${open ? "basis-full" : "flex-none"}`}>
      {!open && (
        <button
          ref={button}
          type="button"
          aria-label={`Supprimer ${name}`}
          onClick={() => setOpen(true)}
          className={`inline-flex min-h-11 flex-none items-center rounded-lg px-2 text-sm font-semibold text-[#B01A19] underline ${focus}`}
        >
          Supprimer
        </button>
      )}
      {open && (
        <ConfirmationOnline
          text={`Supprimer « ${name} » ?`}
          label="Supprimer"
          danger
          sending={remove.isPending}
          testId="formateur-retrait"
          onConfirm={() =>
            // `mutateAsync` : la ligne s'en va avec la relecture, la suite doit courir quand même.
            remove.mutateAsync(documentId).then(
              ({ notice }) => {
                g.announce(notice);
                document.getElementById(UPLOAD_TITLE)?.focus();
              },
              (err) => setError(messageOf(err, "Le document n'a pas pu être supprimé. Réessaie dans un instant.")),
            )
          }
          onCancel={() => {
            setOpen(false);
            setError(null);
            requestAnimationFrame(() => button.current?.focus());
          }}
        />
      )}
      {error && (
        <span key={nError} role="alert" className="text-sm font-medium text-[#B01A19]">
          {error}
        </span>
      )}
    </span>
  );
}

// L'album photo d'une session : ajouter, modifier ou retirer (vide) le lien.
export function TrainerAlbum({ sessionId, value: value }: { sessionId: number; value: string | null }) {
  const g = useContext(ContextActions);
  if (!g || value === null) return null;
  return <Album g={g} sessionId={sessionId} value={value} />;
}

function Album({ g, sessionId, value: value }: { g: Context; sessionId: number; value: string }) {
  const id = useId();
  const button = useRef<HTMLButtonElement>(null);
  const linkField = useRef<HTMLInputElement>(null);
  const [open, setOpen] = useState(false);
  const [link, setLink] = useState(value);
  const [error, setError, nError] = useAlertText();
  const save = useAlbumSession(g.activityId, g.key);
  const close = () => {
    setOpen(false);
    setError(null);
    requestAnimationFrame(() => button.current?.focus());
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    setError(null);
    save.mutate(
      { sessionId, url: link },
      {
        onSuccess: ({ notice }) => {
          close();
          g.announce(notice);
        },
        onError: (err) => {
          setError(messageOf(err, "L'album n'a pas pu être enregistré. Réessaie dans un instant."));
          linkField.current?.focus();
        },
      },
    );
  };

  return (
    <div className="mt-2" data-testid="formateur-album">
      <button
        ref={button}
        type="button"
        aria-expanded={open}
        aria-controls={`${id}-form`}
        onClick={() => {
          setLink(value);
          setOpen((o) => !o);
        }}
        className={`inline-flex min-h-11 items-center text-sm font-semibold text-[#2D6A4F] underline ${focus}`}
      >
        {value ? "Modifier l'album photo" : "Ajouter l'album photo"}
      </button>
      {open && (
        <form
          id={`${id}-form`}
          noValidate
          onSubmit={send}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              close();
            }
          }}
          aria-label="Album photo de la session"
          className="mt-2 flex flex-col gap-2"
        >
          <label htmlFor={`${id}-lien`} className={labelClass}>
            Lien de l'album
          </label>
          <input
            ref={linkField}
            id={`${id}-lien`}
            type="url"
            inputMode="url"
            value={link}
            onChange={(e) => setLink(e.target.value)}
            placeholder="https://photos.app.goo.gl/…"
            aria-invalid={error ? true : undefined}
            aria-describedby={error ? `${id}-aide ${id}-erreur` : `${id}-aide`}
            className={fieldClass}
          />
          <p id={`${id}-aide`} className={helpClass}>
            Laisse vide pour retirer le lien.
          </p>
          {error && (
            <p key={nError} id={`${id}-erreur`} role="alert" className="m-0 text-sm font-medium text-[#B01A19]" data-testid="formateur-album-erreur">
              {error}
            </p>
          )}
          <div className="flex flex-wrap items-center gap-2">
            <button type="submit" aria-disabled={save.isPending || undefined} className={primaryClass}>
              {save.isPending ? "Enregistrement…" : "Valider"}
            </button>
            <button type="button" onClick={close} className={secondaryClass}>
              Annuler
            </button>
          </div>
        </form>
      )}
    </div>
  );
}
