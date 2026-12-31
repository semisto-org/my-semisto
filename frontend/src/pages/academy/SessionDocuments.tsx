import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useDepositDocuments,
  useRemoveDocument,
  useRenameDocument,
  useSessionDocuments,
  type DocumentGroup,
  type SessionDocument,
  type SessionDocumentsPage,
} from "../../api/academySessionDocuments";
import { readableSize } from "../../api/directUpload";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { button as buttonClass, createButton as createButtonClass, card as cardClass, focus } from "./AcademyLayout";
import { SessionHeader } from "./SessionHeader";
import { SessionThread } from "./Attendances";

// L'onglet « Documents » d'une session, d'après l'écran v1 `training_documents/index` :
// les documents GÉNÉRAUX d'abord (plan d'accès, liste de matériel), puis une
// section par séance dans l'ordre chronologique ; une séance sans document ne
// fait pas de section. Le dépôt est replié en tête de liste, l'état vide porte
// la même action. Sur une ligne : télécharger, renommer en place, retirer (la
// corbeille du projet, après une confirmation qui nomme le document).

const secondary = `${buttonClass} border border-encre/20 bg-white text-encre`;
const small = `inline-flex min-h-11 items-center justify-center rounded-full px-3 text-sm font-bold ${focus}`;
const field = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`;
const labelClass = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce";
const hint = "m-0 text-xs font-normal text-texte-discret";

const countLabel = (n: number) => (n === 0 ? "Aucun document" : `${n} document${n > 1 ? "s" : ""}`);

// « 3 déc. 2026 », comme `l(date, format: "%-d %b %Y")` de la v1 ; la date ISO
// se lit en jour local, sans passer par minuit UTC.
function shortDate(iso: string): string {
  const [y, m, d] = iso.split("-").map(Number);
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric" }).format(new Date(y!, m! - 1, d!));
}

function apiMessage(e: unknown): string | undefined {
  if (!(e instanceof ApiError)) return undefined;
  return (e.details.error as { message?: string } | undefined)?.message;
}

export function SessionDocuments() {
  const { id } = useParams();
  const page = useSessionDocuments(id);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <SessionThread id={id} name={page.data?.header.session.name} page="Documents" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des documents…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les documents.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader header={page.data.header} active="documents" />
          <Tab d={page.data} />
        </>
      )}
    </div>
  );
}

function Tab({ d }: { d: SessionDocumentsPage }) {
  const countHeading = useRef<HTMLHeadingElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const emptyTrigger = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  // Deux succès identiques (« 1 document déposé. » deux fois) s'annoncent
  // chacun ; deux refus identiques aussi (l'alerte se remonte).
  const [announcement, announce] = useAnnouncer();
  const [error, setError, alertKey] = useAlertText();
  const alert = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error, alertKey]);

  const close = (returnFocus: false | "trigger" | "count") => {
    setOpen(false);
    // Le premier dépôt fait disparaître l'état vide et son bouton : le focus va
    // alors au compte, qui reste en place.
    if (returnFocus) requestAnimationFrame(() => (returnFocus === "count" ? countHeading.current : (trigger.current ?? emptyTrigger.current))?.focus());
  };

  return (
    <section aria-labelledby="session-documents-title" className="flex flex-col gap-5">
      <div className="min-w-0">
        <h2 id="session-documents-title" className="m-0 text-2xl font-extrabold text-encre">
          Documents
        </h2>
        <p className="m-0 mt-1 max-w-2xl text-texte-discret">Les supports de cette formation. Ce qui est déposé ici, les inscrit·e·s le retrouvent dans My Semisto.</p>
      </div>

      <div className="flex flex-wrap items-center justify-between gap-3">
        <h3 ref={countHeading} tabIndex={-1} className="m-0 text-sm font-bold uppercase tracking-wide text-texte-discret outline-none" data-testid="documents-count">
          {countLabel(d.total)}
        </h3>
        {d.can_write && d.total > 0 && (
          <button
            ref={trigger}
            type="button"
            aria-expanded={open}
            aria-controls={open ? "session-document-deposit" : undefined}
            onClick={() => (open ? close(false) : setOpen(true))}
            className={createButtonClass}
            data-testid="new-document"
          >
            <span aria-hidden="true">+</span>Ajouter des documents
          </button>
        )}
      </div>

      <p role="status" className="sr-only" data-testid="documents-announce">
        {announcement}
      </p>
      {error && (
        <p key={alertKey} ref={alert} role="alert" tabIndex={-1} className="m-0 font-bold text-alerte focus:outline-none">
          {error}
        </p>
      )}

      {open && d.can_write && (
        <DepositForm
          d={d}
          onCancel={() => close("trigger")}
          onDone={(count) => {
            setError(null);
            announce(`${count} document${count > 1 ? "s" : ""} déposé${count > 1 ? "s" : ""}.`);
            close(d.total === 0 ? "count" : "trigger");
          }}
        />
      )}

      {d.total === 0 && !open && (
        <div className="flex flex-col items-center gap-3 rounded-xl border border-dashed border-encre/20 px-4 py-8 text-center" data-testid="documents-empty">
          <p className="m-0 font-bold text-encre">Aucun document pour cette formation</p>
          {d.can_write && (
            <>
              <p className="m-0 max-w-xl text-texte-discret">Dépose ici les supports de cours, la liste de matériel, le plan d'accès. Les inscrit·e·s les retrouvent dans My Semisto.</p>
              <button ref={emptyTrigger} type="button" aria-expanded={false} onClick={() => setOpen(true)} className={createButtonClass} data-testid="new-document">
                <span aria-hidden="true">+</span>Ajouter des documents
              </button>
            </>
          )}
        </div>
      )}

      {d.groups.map((g) => (
        <Group
          key={g.key}
          group={g}
          d={d}
          countHeading={countHeading}
          onAnnounce={(text) => {
            setError(null);
            announce(text);
          }}
          onError={setError}
        />
      ))}
    </section>
  );
}

function DepositForm({ d, onCancel, onDone }: { d: SessionDocumentsPage; onCancel: () => void; onDone: (count: number) => void }) {
  const deposit = useDepositDocuments(d.id);
  const input = useRef<HTMLInputElement>(null);
  const [files, setFiles] = useState<File[]>([]);
  const [target, setTarget] = useState("");
  const [name, setName] = useState("");
  const [error, setError, alertKey] = useAlertText();
  const [progress, setProgress] = useState<number | null>(null);
  // La progression se lit à chaque événement, mais ne s'annonce que par
  // paliers : au départ, tous les 25 %, à la fin. Deux paliers ne se suivent
  // jamais à l'identique : le texte se pose tel quel.
  const [progressAnnouncement, announceProgress] = useState("");
  const step = useRef(-1);
  const onProgress = (fraction: number) => {
    setProgress(fraction);
    const reached = Math.floor(Math.min(1, fraction) * 4);
    if (reached > step.current) {
      step.current = reached;
      announceProgress(`Envoi : ${reached * 25} %`);
    }
  };
  const limit = readableSize(d.max_bytes);

  useEffect(() => input.current?.focus(), []);

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (deposit.isPending) return;
    const tooBig = files.find((f) => f.size > d.max_bytes);
    const problem = files.length === 0 ? "Choisis au moins un fichier." : tooBig ? `Le fichier « ${tooBig.name} » dépasse la limite de ${limit}.` : null;
    if (problem) {
      setError(problem);
      input.current?.focus();
      return;
    }
    setError(null);
    step.current = -1;
    onProgress(0);
    deposit.mutate(
      { files, sessionId: target, name, onProgress },
      {
        onSuccess: (r) => onDone(r.count),
        onError: (x) => {
          setProgress(null);
          setError(
            x instanceof ApiError && x.code === "read_only_project"
              ? "Tu ne fais que lire cette session : les documents ne se déposent pas d'ici."
              : (apiMessage(x) ?? "Les documents n'ont pas pu être déposés. Réessaie."),
          );
          input.current?.focus();
        },
      },
    );
  };

  return (
    <section id="session-document-deposit" aria-labelledby="session-document-deposit-title" className={`${cardClass} p-5`}>
      <h3 id="session-document-deposit-title" className="m-0 text-lg font-black text-encre">
        Ajouter des documents
      </h3>
      <form
        noValidate
        onSubmit={submit}
        onKeyDown={(e) => {
          if (e.key === "Escape") {
            e.preventDefault();
            onCancel();
          }
        }}
        className="mt-4 grid gap-4 sm:grid-cols-2"
        data-testid="document-form"
      >
        <label className={`${labelClass} sm:col-span-2`}>
          Fichiers
          <input
            ref={input}
            type="file"
            multiple
            onChange={(e) => {
              setFiles(Array.from(e.target.files ?? []));
              setError(null);
            }}
            aria-invalid={error !== null || undefined}
            aria-describedby={`session-document-files-hint${error ? " session-document-error" : ""}`}
            className={`${field} py-2`}
          />
          <span id="session-document-files-hint" className={hint}>
            Plusieurs fichiers d'un coup, {limit} au maximum par fichier.
          </span>
        </label>
        <label className={labelClass}>
          Rattacher à
          <select value={target} onChange={(e) => setTarget(e.target.value)} className={field}>
            <option value="">Général : toute la formation</option>
            {d.sessions.map((s) => (
              <option key={s.id} value={s.id}>
                {s.label}
              </option>
            ))}
          </select>
        </label>
        <label className={labelClass}>
          Nom
          <input value={name} onChange={(e) => setName(e.target.value)} maxLength={255} autoComplete="off" aria-describedby="session-document-name-hint" className={field} />
          <span id="session-document-name-hint" className={hint}>
            Facultatif : sans nom, celui du fichier est repris.
          </span>
        </label>
        {error && (
          <p id="session-document-error" key={alertKey} role="alert" className="m-0 text-sm text-alerte sm:col-span-2">
            {error}
          </p>
        )}
        {progress !== null && deposit.isPending && (
          <p className="m-0 text-sm text-texte-discret sm:col-span-2" data-testid="document-progress">
            Envoi : {Math.round(progress * 100)} %
          </p>
        )}
        <p role="status" className="sr-only" data-testid="document-progress-announce">
          {deposit.isPending ? progressAnnouncement : ""}
        </p>
        <div className="flex flex-wrap items-end gap-2 sm:col-span-2">
          <button type="submit" aria-disabled={deposit.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            {deposit.isPending ? "Dépôt en cours…" : "Déposer"}
          </button>
          <button type="button" onClick={onCancel} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
            Annuler
          </button>
        </div>
      </form>
    </section>
  );
}

function Group({
  group,
  d,
  countHeading,
  onAnnounce,
  onError,
}: {
  group: DocumentGroup;
  d: SessionDocumentsPage;
  countHeading: RefObject<HTMLHeadingElement | null>;
  onAnnounce: (text: string) => void;
  onError: (text: string) => void;
}) {
  const titleId = `documents-${group.key}`;
  return (
    <section aria-labelledby={titleId} className={`${cardClass} overflow-hidden`} data-testid="documents-group">
      <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1 border-b border-encre/7 px-4 py-3">
        <h3 id={titleId} className="m-0 text-base font-extrabold text-encre">
          {group.title}
        </h3>
        <span className="text-sm text-texte-discret">{countLabel(group.documents.length)}</span>
        {group.dates && <span className="text-sm text-texte-discret">{group.dates}</span>}
      </div>
      <ul className="m-0 list-none p-0">
        {group.documents.map((doc) => (
          <Row key={doc.recording_id} doc={doc} d={d} countHeading={countHeading} onAnnounce={onAnnounce} onError={onError} />
        ))}
      </ul>
    </section>
  );
}

function Row({
  doc,
  d,
  countHeading,
  onAnnounce,
  onError,
}: {
  doc: SessionDocument;
  d: SessionDocumentsPage;
  countHeading: RefObject<HTMLHeadingElement | null>;
  onAnnounce: (text: string) => void;
  onError: (text: string) => void;
}) {
  const rename = useRenameDocument(d.id);
  const remove = useRemoveDocument(d.id);
  const renameButton = useRef<HTMLButtonElement>(null);
  const removeButton = useRef<HTMLButtonElement>(null);
  const [renaming, setRenaming] = useState(false);
  const [confirming, setConfirming] = useState(false);
  const team = doc.origin === "team";
  const meta = [doc.bytes !== null ? readableSize(doc.bytes) : null, doc.uploaded_on ? shortDate(doc.uploaded_on) : null].filter(Boolean);

  const stopRenaming = () => {
    setRenaming(false);
    requestAnimationFrame(() => renameButton.current?.focus());
  };

  return (
    <li className="border-b border-encre/7 px-4 py-3 last:border-0" data-testid="document-item">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <div className="min-w-0 flex-1">
          <span className="block break-words font-bold text-encre" data-testid="document-name">
            {doc.name}
          </span>
          <div className="mt-0.5 flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-texte-discret">
            <span
              className={`inline-flex items-center rounded-full px-2 py-0.5 text-xs font-bold ring-1 ring-inset ${team ? "bg-tuile-lavande text-prune ring-prune/15" : "bg-tuile-ble text-ton-attention ring-ton-attention/20"}`}
              data-testid="document-origin"
            >
              {doc.origin_label}
            </span>
            {meta.length > 0 && <span className="whitespace-nowrap">{meta.join(" · ")}</span>}
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-1">
          {doc.download_url && (
            <a href={doc.download_url} download aria-label={`Télécharger ${doc.name}`} className={`${small} text-prune underline`}>
              Télécharger
            </a>
          )}
          {d.can_write && (
            <>
              <button
                ref={renameButton}
                type="button"
                aria-expanded={renaming}
                aria-label={`Renommer ${doc.name}`}
                // Jusqu'à la relecture du nouveau nom, le champ ne se rouvre pas :
                // il partirait de l'ancien, et son envoi serait ignoré.
                aria-disabled={(rename.isPending && !renaming) || undefined}
                onClick={() => {
                  if (renaming) stopRenaming();
                  else if (!rename.isPending) setRenaming(true);
                }}
                className={`${small} text-encre-douce hover:bg-survol-liste`}
              >
                Renommer
              </button>
              <button
                ref={removeButton}
                type="button"
                aria-label={`Retirer ${doc.name}`}
                onClick={() => setConfirming(true)}
                className={`${small} text-alerte hover:bg-tuile-rose`}
              >
                Retirer
              </button>
            </>
          )}
        </div>
      </div>

      {renaming && (
        <RenameForm
          doc={doc}
          pending={rename.isPending}
          onCancel={stopRenaming}
          onSubmit={(name, fail) =>
            rename.mutate(
              { recordingId: doc.recording_id, name },
              {
                onSuccess: () => {
                  onAnnounce("Document renommé.");
                  stopRenaming();
                },
                onError: (x) =>
                  fail(
                    x instanceof ApiError && x.code === "name_required"
                      ? "Un document a besoin d'un nom."
                      : x instanceof ApiError && x.code === "read_only_project"
                        ? "Tu ne fais que lire cette session : le document ne se renomme pas d'ici."
                        : "Le document n'a pas pu être renommé. Réessaie.",
                  ),
              },
            )
          }
        />
      )}

      {confirming && (
        <div className="mt-3">
          <ConfirmationOnline
            text={`Retirer « ${doc.name} » ? Le document part à la corbeille du projet et disparaît de My Semisto ; tu peux l'y restaurer.`}
            label="Retirer"
            danger
            sending={remove.isPending}
            testId="document-remove-confirm"
            onCancel={() => {
              setConfirming(false);
              requestAnimationFrame(() => removeButton.current?.focus());
            }}
            onConfirm={() =>
              remove.mutate(doc.recording_id, {
                onSuccess: () => {
                  onAnnounce("Document retiré : il est dans la corbeille du projet.");
                  // La ligne s'en va : le focus va au compte, qui reste en place.
                  // Tout de suite, pendant que la ligne existe encore : jamais au BODY.
                  countHeading.current?.focus();
                },
                onError: (x) => {
                  setConfirming(false);
                  onError(
                    x instanceof ApiError && x.code === "read_only_project"
                      ? "Tu ne fais que lire cette session : le document ne se retire pas d'ici."
                      : `« ${doc.name} » n'a pas pu être retiré. Réessaie dans un instant.`,
                  );
                },
              })
            }
          />
        </div>
      )}
    </li>
  );
}

function RenameForm({
  doc,
  pending,
  onCancel,
  onSubmit,
}: {
  doc: SessionDocument;
  pending: boolean;
  onCancel: () => void;
  onSubmit: (name: string, fail: (text: string) => void) => void;
}) {
  const [name, setName] = useState(doc.name);
  const [error, setError, alertKey] = useAlertText();
  const input = useRef<HTMLInputElement>(null);
  const errorId = `document-rename-error-${doc.recording_id}`;
  useEffect(() => {
    input.current?.focus();
    input.current?.select();
  }, []);

  const fail = (text: string) => {
    setError(text);
    input.current?.focus();
  };

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        if (pending) return;
        const value = name.trim();
        if (!value) return fail("Un document a besoin d'un nom.");
        setError(null);
        onSubmit(value, fail);
      }}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onCancel();
        }
      }}
      className="mt-3 flex flex-wrap items-start gap-2"
      data-testid="document-rename-form"
    >
      <label className="flex min-w-0 max-w-sm flex-1 basis-56 flex-col gap-1">
        <span className="sr-only">Nom du document</span>
        <input
          ref={input}
          value={name}
          onChange={(e) => setName(e.target.value)}
          maxLength={255}
          autoComplete="off"
          aria-invalid={error !== null || undefined}
          aria-describedby={error ? errorId : undefined}
          className={field}
        />
      </label>
      <button type="submit" aria-disabled={pending || undefined} className={`${secondary} aria-disabled:cursor-wait aria-disabled:opacity-70`}>
        {pending ? "En cours…" : "Renommer"}
      </button>
      <button type="button" onClick={onCancel} className={`${buttonClass} text-encre-douce`}>
        Annuler
      </button>
      {error && (
        <p id={errorId} key={alertKey} role="alert" className="m-0 w-full text-sm text-alerte">
          {error}
        </p>
      )}
    </form>
  );
}
