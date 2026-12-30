import { useEffect, useRef, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useExportDownloadLink,
  useHubEmails,
  useHubExports,
  useHubTrash,
  useRestoreFromTrash,
  useStartExport,
  type EmailRow,
  type ExportStatus,
  type HubEmails,
  type HubExport,
  type HubExports,
  type HubTrash,
} from "../../api/hubData";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, focus, subtleLink as subtleLinkClass, useHubAdmin } from "./SettingsLayout";

// Réglages du hub › Données (C9), d'après les écrans v1 `/hub_settings/exports`,
// `/hub_settings/trash` et `/hub_settings/email_deliveries` : exporter tout le
// hub, retrouver et restaurer ce qui est à la corbeille, et relire les e-mails
// envoyés aux personnes du hub. Admins du hub.

const dateTime = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", hour: "2-digit", minute: "2-digit" }).format(new Date(iso));
const dateOnly = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(iso));

const primaryButton = `${buttonClass} bg-encre text-white aria-disabled:opacity-60`;
const secondaryButton = `${buttonClass} border border-encre/20 text-encre aria-disabled:opacity-60`;
const sectionTitle = "m-0 text-lg font-bold text-encre focus:outline-none";
const list = `${cardClass} m-0 flex list-none flex-col divide-y divide-encre/10 p-0`;

// Le même message deux fois de suite se relit (espace insécable alterné).
function useAnnouncement() {
  const [message, setMessage] = useState("");
  const announce = (text: string) => setMessage((previous) => (text && previous === text ? `${text}\u00a0` : text));
  return [message, announce] as const;
}

// Une alerte qui prend le focus ; la même deux fois de suite se relit.
function useAlert() {
  const [error, setError] = useState<{ text: string; n: number } | null>(null);
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (error) ref.current?.focus();
  }, [error]);
  const show = (text: string | null) => setError((previous) => (text ? { text, n: (previous?.n ?? 0) + 1 } : null));
  const node = error ? (
    <p key={error.n} ref={ref} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
      {error.text}
    </p>
  ) : null;
  return [node, show] as const;
}

function Announcement({ text }: { text: string }) {
  return (
    <p role="status" className="m-0 font-bold text-encre empty:sr-only">
      {text}
    </p>
  );
}

// ── Exports ───────────────────────────────────────────────────────────────────

const EXPORT_TINT: Record<ExportStatus, string> = {
  pending: "bg-tuile-lavande text-encre",
  running: "bg-tuile-lavande text-encre",
  ready: "bg-tuile-pousse text-ton-succes",
  failed: "bg-tuile-lavande text-encre",
};

const ALREADY_RUNNING = "Un export est déjà en cours : attends qu'il se termine.";

export function Exports() {
  const admin = useHubAdmin();
  const query = useHubExports(admin === true);
  const start = useStartExport();
  const [message, announce] = useAnnouncement();
  const [alert, showError] = useAlert();
  const listTitle = useRef<HTMLHeadingElement>(null);

  const startExport = (running: boolean) => {
    if (start.isPending) return;
    if (running) {
      showError(ALREADY_RUNNING);
      return;
    }
    showError(null);
    start.mutate(undefined, {
      onSuccess: () => {
        announce("Export lancé. Il se prépare en arrière-plan ; cette page se met à jour toute seule.");
        listTitle.current?.focus();
      },
      onError: (x) => showError(x instanceof ApiError && x.code === "already_running" ? ALREADY_RUNNING : "L'export n'a pas pu être lancé. Réessaie."),
    });
  };

  return (
    <SettingsFrame<HubExports> titre="Exports" screen="exports" admin={admin} query={query}>
      {(data) => (
        <>
          <section className={`${cardClass} flex flex-col gap-3 p-5 sm:p-6`} aria-labelledby="export-new-title">
            <h2 id="export-new-title" className={sectionTitle}>
              Exporter les données du hub
            </h2>
            <p className="m-0 max-w-2xl text-encre-douce">
              Une archive ZIP de tout le contenu du hub (messages, documents, tâches, cartes, événements), en pages HTML qu'on ouvre dans un navigateur sans
              rien installer, avec les fichiers joints à côté.
            </p>
            <p className="m-0 max-w-2xl text-sm text-texte-discret">
              Projets actifs et archivés ; la corbeille est exclue. L'archive reste téléchargeable {data.retention_days} jours, puis son lien se ferme. Elle
              contient des données personnelles : ne la partage qu'avec qui doit la lire.
            </p>
            <div className="flex flex-col gap-1">
              <div>
                <button
                  type="button"
                  onClick={() => startExport(data.running)}
                  aria-disabled={start.isPending || data.running || undefined}
                  aria-describedby={data.running ? "export-running" : undefined}
                  className={primaryButton}
                  data-testid="export-start"
                >
                  {start.isPending ? "Lancement…" : "Lancer un export"}
                </button>
              </div>
              {data.running && (
                <p id="export-running" className="m-0 text-sm text-texte-discret">
                  Un export est en cours : un seul à la fois.
                </p>
              )}
            </div>
            {alert}
          </section>
          <Announcement text={message} />
          <section aria-labelledby="exports-title" className="flex flex-col gap-3">
            <h2 id="exports-title" ref={listTitle} tabIndex={-1} className={sectionTitle}>
              Derniers exports
            </h2>
            {data.exports.length === 0 ? (
              <p className="m-0 text-encre-douce">Aucun export lancé pour l'instant.</p>
            ) : (
              <ul className={list} data-testid="exports">
                {data.exports.map((e) => (
                  <ExportRow key={e.id} hubExport={e} announce={announce} />
                ))}
              </ul>
            )}
          </section>
        </>
      )}
    </SettingsFrame>
  );
}

function ExportRow({ hubExport: e, announce }: { hubExport: HubExport; announce: (text: string) => void }) {
  const link = useExportDownloadLink();
  const [alert, showError] = useAlert();

  // Le lien signé vit 5 minutes : on le demande au clic, puis le navigateur
  // télécharge le fichier sans quitter la page.
  const download = () => {
    if (link.isPending) return;
    showError(null);
    link.mutate(e.id, {
      onSuccess: (r) => {
        // Une réponse « attachment » : le navigateur télécharge et la page reste.
        window.open(r.url, "_self");
        announce("Le téléchargement de l'archive commence.");
      },
      onError: () => showError("L'archive n'a pas pu être téléchargée : elle a peut-être expiré. Recharge la page ou relance un export."),
    });
  };

  return (
    <li className="flex flex-col gap-2 px-4 py-3" data-testid="export">
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2">
        <div className="flex min-w-0 flex-col gap-0.5">
          <p className="m-0 flex flex-wrap items-center gap-2">
            <span className={`rounded-full px-2.5 py-0.5 text-sm font-bold ${EXPORT_TINT[e.status]}`} data-testid="export-status">
              {e.label}
            </span>
            <time dateTime={e.created_at} className="text-sm text-encre-douce">
              {dateTime(e.created_at)}
            </time>
          </p>
          <p className="m-0 text-sm text-texte-discret [overflow-wrap:anywhere]">
            {e.requested_by && <>Lancé par {e.requested_by}</>}
            {e.recordings !== null && (
              <>
                {" "}
                · {e.recordings} éléments · {e.files ?? 0} fichiers
              </>
            )}
          </p>
          {e.expired ? (
            <p className="m-0 text-sm font-bold text-ton-attention">Lien expiré : relance un export pour une archive à jour.</p>
          ) : e.downloadable && e.expires_at ? (
            <p className="m-0 text-sm text-texte-discret">
              Téléchargeable jusqu'au <time dateTime={e.expires_at}>{dateOnly(e.expires_at)}</time>.
            </p>
          ) : e.status === "failed" ? (
            <p className="m-0 text-sm text-encre">L'export a échoué. Relance-le ; si l'échec revient, préviens l'équipe technique.</p>
          ) : null}
        </div>
        {e.downloadable && (
          <button
            type="button"
            onClick={download}
            aria-disabled={link.isPending || undefined}
            aria-label={`Télécharger l'archive du ${dateTime(e.created_at)}`}
            className={secondaryButton}
            data-testid="export-download"
          >
            {link.isPending ? "Préparation…" : "Télécharger l'archive"}
          </button>
        )}
      </div>
      {alert}
    </li>
  );
}

// ── Corbeille ─────────────────────────────────────────────────────────────────

export function Trash() {
  const admin = useHubAdmin();
  const query = useHubTrash(admin === true);
  const restore = useRestoreFromTrash();
  const [message, announce] = useAnnouncement();
  const [alert, showError] = useAlert();
  const projectsTitle = useRef<HTMLHeadingElement>(null);
  const itemsTitle = useRef<HTMLHeadingElement>(null);
  // Focus moves once the REFRESHED trash is on screen (keyed on the data the
  // click saw): restoring the last project unmounts « Projets entiers », so the
  // target is read from the new data, never from a heading about to go away.
  const [focusRequest, setFocusRequest] = useState<{ kind: "project" | "item"; seen: HubTrash | undefined } | null>(null);
  const trash = query.data;
  useEffect(() => {
    if (!focusRequest || !trash || trash === focusRequest.seen) return;
    const target = focusRequest.kind === "project" && trash.projects.length > 0 ? projectsTitle : itemsTitle;
    target.current?.focus();
    setFocusRequest(null);
  }, [focusRequest, trash]);

  const restoreOne = (kind: "project" | "item", id: number, name: string) => {
    if (restore.isPending) return;
    showError(null);
    const seen = trash;
    restore.mutate(
      { kind, id },
      {
        onSuccess: () => {
          announce(kind === "project" ? `Projet « ${name} » restauré.` : `« ${name} » restauré dans son projet.`);
          setFocusRequest({ kind, seen });
        },
        onError: () => showError(`« ${name} » n'a pas pu être restauré. Réessaie.`),
      },
    );
  };

  return (
    <SettingsFrame titre="Corbeille" screen="trash" admin={admin} query={query}>
      {(data) => (
        <>
          <p className="m-0 max-w-2xl text-encre-douce">
            Tout ce qui est à la corbeille dans les projets du hub, du plus récemment jeté au plus ancien. Rien n'est supprimé tout de suite : tout se restaure.
          </p>
          <Announcement text={message} />
          {alert}
          {data.projects.length > 0 && (
            <section aria-labelledby="trash-projects-title" className="flex flex-col gap-3">
              <h2 id="trash-projects-title" ref={projectsTitle} tabIndex={-1} className={sectionTitle}>
                Projets entiers <span className="font-normal text-texte-discret">({data.projects.length})</span>
              </h2>
              <ul className={list}>
                {data.projects.map((p) => (
                  <li key={p.id} className="flex items-center justify-between gap-x-3 px-4 py-3" data-testid="trash-project">
                    <div className="flex min-w-0 flex-1 flex-col">
                      <span className="font-bold text-encre [overflow-wrap:anywhere]">{p.name}</span>
                      <span className="text-sm text-texte-discret">
                        Projet entier
                        {p.trashed_at && (
                          <>
                            , jeté le <time dateTime={p.trashed_at}>{dateOnly(p.trashed_at)}</time>
                          </>
                        )}
                      </span>
                      {p.kept && <span className="text-sm font-bold text-ton-attention">Gardé : la purge ne le prendra pas (comptabilité, paiements ou présences).</span>}
                    </div>
                    <button
                      type="button"
                      onClick={() => restoreOne("project", p.id, p.name)}
                      aria-disabled={restore.isPending || undefined}
                      aria-label={`Restaurer le projet ${p.name}`}
                      className={`${secondaryButton} shrink-0`}
                    >
                      Restaurer
                    </button>
                  </li>
                ))}
              </ul>
            </section>
          )}
          <section aria-labelledby="trash-items-title" className="flex flex-col gap-3">
            <h2 id="trash-items-title" ref={itemsTitle} tabIndex={-1} className={sectionTitle}>
              Éléments <span className="font-normal text-texte-discret">({data.items.length})</span>
            </h2>
            {data.items.length === 0 ? (
              <div className={`${cardClass} p-5`}>
                <p className="m-0 text-encre-douce">{data.projects.length > 0 ? "Aucun élément à la corbeille." : "La corbeille est vide."}</p>
                <p className="m-0 mt-1 text-sm text-texte-discret">Ce qu'on met à la corbeille depuis un projet apparaît ici.</p>
              </div>
            ) : (
              <ul className={list}>
                {data.items.map((r) => (
                  <li key={r.id} className="flex items-center justify-between gap-x-3 px-4 py-3" data-testid="trash-item">
                    <div className="flex min-w-0 flex-1 flex-col">
                      <span className="font-bold text-encre [overflow-wrap:anywhere]">{r.title}</span>
                      <span className="text-sm text-texte-discret [overflow-wrap:anywhere]">
                        {r.type}
                        {r.project && <> · {r.project.name}</>}
                        {r.trashed_at && (
                          <>
                            {" "}
                            · jeté le <time dateTime={r.trashed_at}>{dateOnly(r.trashed_at)}</time>
                          </>
                        )}
                      </span>
                      {r.kept && <span className="text-sm font-bold text-ton-attention">{r.kept}</span>}
                    </div>
                    <button
                      type="button"
                      onClick={() => restoreOne("item", r.id, r.title)}
                      aria-disabled={restore.isPending || undefined}
                      aria-label={`Restaurer ${r.title}`}
                      className={`${secondaryButton} shrink-0`}
                    >
                      Restaurer
                    </button>
                  </li>
                ))}
              </ul>
            )}
            {data.truncated && (
              <p className="m-0 text-sm text-texte-discret">
                Les {data.limit} éléments les plus récemment jetés. Les plus anciens se retrouvent depuis la corbeille de leur projet.
              </p>
            )}
          </section>
        </>
      )}
    </SettingsFrame>
  );
}

// ── Journal des e-mails ───────────────────────────────────────────────────────

const EMAIL_TINT: Record<EmailRow["status"], string> = {
  sent: "bg-tuile-pousse text-ton-succes",
  failed: "bg-tuile-lavande text-encre",
  skipped: "bg-tuile-ble text-ton-attention",
};

export function Emails() {
  const admin = useHubAdmin();
  const [params, setParams] = useSearchParams();
  const query = useHubEmails(params, admin === true);
  const listTitle = useRef<HTMLHeadingElement>(null);
  const [q, setQ] = useState(params.get("q") ?? "");
  const [kind, setKind] = useState(params.get("kind") ?? "");
  const [status, setStatus] = useState(params.get("status") ?? "");
  const filtered = Boolean(params.get("q") || params.get("kind") || params.get("status"));

  const apply = (values: Record<string, string>) => {
    const next = new URLSearchParams();
    Object.entries(values).forEach(([k, v]) => v && next.set(k, v));
    setParams(next, { replace: true });
    listTitle.current?.focus();
  };

  const submit = (e: FormEvent) => {
    e.preventDefault();
    apply({ q: q.trim(), kind, status });
  };

  const goToPage = (n: number) =>
    apply({ q: params.get("q") ?? "", kind: params.get("kind") ?? "", status: params.get("status") ?? "", page: n > 1 ? String(n) : "" });

  return (
    <SettingsFrame<HubEmails> titre="E-mails envoyés" screen="emails" admin={admin} query={query}>
      {(data) => (
        <>
          <p className="m-0 max-w-2xl text-encre-douce">
            Les e-mails que My Semisto a envoyés aux personnes du hub : à qui, quoi, quand, et si le serveur d'envoi les a acceptés. Le contenu n'est jamais
            gardé. Le journal couvre les {data.retention_days} derniers jours.
          </p>
          <form onSubmit={submit} role="search" aria-label="Filtrer les e-mails" className={`${cardClass} flex flex-wrap items-end gap-3 p-4`}>
            <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
              <label htmlFor="emails-q" className={labelClass}>
                Adresse e-mail
              </label>
              <input id="emails-q" type="search" value={q} onChange={(e) => setQ(e.target.value)} className={fieldClass} autoComplete="off" />
            </div>
            <div className="flex min-w-0 basis-40 flex-col gap-1">
              <label htmlFor="emails-kind" className={labelClass}>
                Type
              </label>
              <select id="emails-kind" value={kind} onChange={(e) => setKind(e.target.value)} className={fieldClass}>
                <option value="">Tous les types</option>
                <option value="sign_in">Connexion</option>
              </select>
            </div>
            <div className="flex min-w-0 basis-40 flex-col gap-1">
              <label htmlFor="emails-status" className={labelClass}>
                Statut
              </label>
              <select id="emails-status" value={status} onChange={(e) => setStatus(e.target.value)} className={fieldClass}>
                <option value="">Tous les statuts</option>
                {data.statuses.map((s) => (
                  <option key={s.key} value={s.key}>
                    {s.label}
                  </option>
                ))}
              </select>
            </div>
            <div className="flex flex-wrap items-center gap-2">
              <button type="submit" className={primaryButton}>
                Filtrer
              </button>
              {filtered && (
                <button
                  type="button"
                  onClick={() => {
                    setQ("");
                    setKind("");
                    setStatus("");
                    apply({});
                  }}
                  className={subtleLinkClass}
                >
                  Effacer les filtres
                </button>
              )}
            </div>
          </form>

          <section aria-labelledby="emails-title" className="flex flex-col gap-3">
            <h2 id="emails-title" ref={listTitle} tabIndex={-1} className={sectionTitle}>
              {data.page > 1 ? `E-mails, page ${data.page}` : "E-mails, du plus récent au plus ancien"}
            </h2>
            <p role="status" className="sr-only">
              {query.isFetching ? "" : `${data.emails.length}${data.more ? " et plus" : ""} e-mails affichés.`}
            </p>
            {data.emails.length === 0 ? (
              <p className="m-0 text-encre-douce">{filtered ? "Aucun e-mail ne correspond à ces filtres." : "Aucun e-mail envoyé pour l'instant."}</p>
            ) : (
              <ul className={list} data-testid="emails">
                {data.emails.map((row) => (
                  <li key={row.id} className="flex flex-col gap-1 px-4 py-3" data-testid="email">
                    <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
                      <span className={`rounded-full px-2.5 py-0.5 text-sm font-bold ${EMAIL_TINT[row.status]}`}>{row.status_label}</span>
                      <time dateTime={row.sent_at} className="text-sm text-encre-douce">
                        {dateTime(row.sent_at)}
                      </time>
                      {row.sign_in && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs text-encre-douce">Connexion</span>}
                    </div>
                    <button
                      type="button"
                      onClick={() => {
                        setQ(row.recipient);
                        setKind("");
                        setStatus("");
                        apply({ q: row.recipient });
                      }}
                      aria-label={`Voir tous les e-mails envoyés à ${row.recipient}`}
                      className={`inline-flex min-h-11 items-center self-start text-left font-bold text-encre underline-offset-2 hover:underline ${focus} break-all`}
                    >
                      {row.recipient}
                    </button>
                    <p className="m-0 text-sm text-encre-douce">{row.kind}</p>
                    {row.reason && <p className="m-0 text-sm text-texte-discret">{row.reason}</p>}
                    {row.error && <p className="m-0 text-sm text-encre [overflow-wrap:anywhere]">{row.error}</p>}
                  </li>
                ))}
              </ul>
            )}
            {(data.page > 1 || data.more) && (
              <nav aria-label="Pages du journal" className="flex flex-wrap gap-2">
                {data.page > 1 && (
                  <button type="button" onClick={() => goToPage(data.page - 1)} className={secondaryButton}>
                    Plus récents
                  </button>
                )}
                {data.more && (
                  <button type="button" onClick={() => goToPage(data.page + 1)} className={secondaryButton} data-testid="emails-older">
                    Plus anciens
                  </button>
                )}
              </nav>
            )}
          </section>
        </>
      )}
    </SettingsFrame>
  );
}
