import { useCallback, useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { projectCloudLinkKey, useProjectCloudLink, useEditCloudLink, type ProjectCloudLink } from "../../api/projectCloudLink";
import { folderLink, DOCUMENTS_LISTS, useMarkReadDocument } from "../../api/projectDocument";
import { useArchiveRecording, useRecordingTrash } from "../../api/recordingThread";
import { sendFile } from "../../api/directUpload";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { type EditorHandle } from "../messaging/RichEditor";
import { useFocusAfter } from "../hub/SettingsLayout";
import { useArrivalAnnouncement } from "./arrivalAnnouncement";
import { button as buttonClass, secondaryButton as secondaryButtonClass, focus, subtleLink as subtleLinkClass, useAlert } from "./editing";
import { ItemActions } from "./ItemActions";
import { Subscribers, Comments, richBody as richBodyClass, dateAndHour, type Announce, type Target } from "./RecordingThread";
import { MISSING_ADDRESS, LinkFields, notesOf, linkRefusal, type LinkValues } from "./CloudLinkEditor";

// La page d'un lien cloud d'un coffre « Docs & fichiers », d'après la v1
// (cloud_links/show, ISC-152) : le titre, l'auteur et la date, « Ouvrir le
// lien » (le fichier vit dans le service externe), le service, l'adresse, les
// notes, « Modifier ce lien » (#817), les abonnés et le fil. Une
// adresse qui n'est pas web s'écrit sans lien. Déplacer, copier
// et l'historique viennent de `ItemActions`.

export function CloudLink() {
  const { id, linkId } = useParams();
  const projectId = Number(id);
  const currentLinkId = Number(linkId);
  const valid = [projectId, currentLinkId].every((n) => Number.isInteger(n) && n > 0);
  const query = useProjectCloudLink(projectId, currentLinkId);
  const title = useRef<HTMLHeadingElement>(null);
  const data = query.data;
  const [announcement, setAnnouncement] = useState("");
  const [text, setText] = useState("");

  const timer = useRef<number | undefined>(undefined);
  const announce: Announce = useCallback((t) => {
    setAnnouncement("");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setAnnouncement(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  useArrivalAnnouncement(Boolean(data), title, announce);

  const markRead = useMarkReadDocument();
  const mark = useRef<number | null>(null);
  useEffect(() => {
    if (!data || mark.current === data.lien.id) return;
    mark.current = data.lien.id;
    markRead.mutate({ id: data.lien.id, hubId: data.projet.hub_id });
  }, [data, markRead]);

  const notFound = !valid || (!data && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  // Arriver sur le lien pose le focus sur son titre dès qu'il est là, une fois.
  const ready = Boolean(data) || notFound || query.isError;
  const focusSet = useRef(false);
  useEffect(() => {
    if (!ready || focusSet.current) return;
    focusSet.current = true;
    title.current?.focus();
  }, [ready]);
  const back = data ? folderLink(projectId, data.dossier.id) : `/projects/${projectId}/documents`;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm print:hidden">
        <Link to={back} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          <span className="[overflow-wrap:anywhere]">{data ? data.dossier.title : "Documents"}</span>
        </Link>
        {data && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{data.projet.name}</span>}
      </nav>

      <p role="status" className="sr-only">
        {announcement}
      </p>

      {notFound ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Lien introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Ce lien est introuvable, ou tu n'y as pas accès.{" "}
            <Link to={valid ? `/projects/${projectId}/documents` : "/projects"} className={`font-bold text-prune underline ${focus}`}>
              {valid ? "Voir les documents du projet" : "Voir les projets"}
            </Link>
          </p>
        </>
      ) : data ? (
        <Page data={data} titre={title} announce={announce} texte={text} setText={setText} />
      ) : query.isError ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Lien cloud
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le lien.</p>
            <button type="button" onClick={() => void query.refetch().finally(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement du lien…
        </p>
      )}
    </div>
  );
}

type PropsPage = {
  data: ProjectCloudLink;
  titre: React.RefObject<HTMLHeadingElement | null>;
  announce: Announce;
  texte: string;
  setText: (t: string) => void;
};

function Page({ data, titre: title, announce, texte: text, setText }: PropsPage) {
  const { lien: link, projet: project } = data;
  const author = link.auteur?.name ?? "Quelqu'un";
  const target: Target = { ...data, genre: "lien", recordingId: link.id, cles: [projectCloudLinkKey(project.id, link.id), ...DOCUMENTS_LISTS] };
  return (
    <>
      <article className="rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
        <p className="m-0 mb-2 flex flex-wrap gap-2">
          <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune">Lien cloud</span>
          {link.status === "archived" && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Archivé</span>}
        </p>
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0 flex-1 basis-60">
            <h1
              ref={title}
              tabIndex={-1}
              className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none"
            >
              {link.title}
            </h1>
            <p className="m-0 mt-2 flex flex-wrap items-center gap-2 text-sm text-texte-discret">
              <span aria-hidden="true">
                <Avatar name={author} size={28} />
              </span>
              <span className="[overflow-wrap:anywhere]">
                Ajouté par <span className="font-bold text-encre">{author}</span> · <time dateTime={link.created_at}>{dateAndHour(link.created_at)}</time>
              </span>
            </p>
          </div>
          {link.url_sure && (
            <a href={link.url_sure} target="_blank" rel="noopener noreferrer" className={`${buttonClass} bg-encre text-white`}>
              Ouvrir le lien <span className="sr-only">(nouvel onglet)</span>
            </a>
          )}
        </div>

        <dl className="m-0 mt-4 grid grid-cols-1 text-sm">
          {link.service_libelle && (
            <div className="flex justify-between gap-2 border-b border-encre/7 py-2">
              <dt className="text-texte-discret">Service</dt>
              <dd className="m-0 font-bold text-encre">{link.service_libelle}</dd>
            </div>
          )}
          <div className="flex flex-wrap justify-between gap-2 border-b border-encre/7 py-2">
            <dt className="text-texte-discret">Adresse</dt>
            <dd className="m-0 min-w-0 font-bold text-prune [overflow-wrap:anywhere]">
              {link.url_sure ? (
                <a href={link.url_sure} target="_blank" rel="noopener noreferrer" className={`underline ${focus}`}>
                  {link.url} <span className="sr-only">(nouvel onglet)</span>
                </a>
              ) : (
                <span className="text-encre">{link.url}</span>
              )}
            </dd>
          </div>
        </dl>

        {link.notes_html && <div className={`${richBodyClass} mt-4`} dangerouslySetInnerHTML={{ __html: link.notes_html }} />}

        <Subscribers cible={target} announce={announce} />
      </article>

      {project.writable && <Actions data={data} titre={title} announce={announce} />}

      {project.writable && data.edit && <Edit data={data} edit={data.edit} announce={announce} />}

      <ItemActions recordingId={link.id} hubId={project.hub_id} announce={announce} nom="ce lien" />

      <Comments cible={target} announce={announce} texte={text} setText={setText} />
    </>
  );
}

// « Modifier ce lien » : l'adresse, le titre, le service et les notes (fichiers joints compris), en place.
// Le formulaire se replie ; il s'ouvre au bouton, focus sur l'adresse, et le
// focus revient au bouton après l'enregistrement.
function Edit({ data, edit, announce }: { data: ProjectCloudLink; edit: NonNullable<ProjectCloudLink["edit"]>; announce: Announce }) {
  const ids = useId();
  const { projet: project, lien: link } = data;
  const applyEdit = useEditCloudLink(project.id, link.id);
  const [isOpen, setOpen] = useState(false);
  const departure = (): LinkValues => ({ url: link.url, title: link.title, service: link.service ?? "" });
  const [values, setValues] = useState<LinkValues>(departure);
  const [initial, setInitial] = useState(edit.notes_source_html ?? "");
  const [error, setError] = useState<string | undefined>();
  const [nError, setNError] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const editor = useRef<EditorHandle>(null);
  const addressField = useRef<HTMLInputElement>(null);
  const toggle = useRef<HTMLButtonElement>(null);
  const renderFocus = useFocusAfter();
  const busy = applyEdit.isPending;

  const open = () => {
    setValues(departure());
    setInitial(edit.notes_source_html ?? "");
    setError(undefined);
    setAlert(null);
    setOpen(true);
    renderFocus(() => addressField.current);
  };
  const close = () => {
    setOpen(false);
    renderFocus(() => toggle.current);
  };
  const refuseAddress = (t: string) => {
    setError(t);
    setNError((n) => n + 1);
    renderFocus(() => addressField.current);
  };

  const save = (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    setAlert(null);
    if (!values.url.trim()) return refuseAddress(MISSING_ADDRESS);
    if (edit.notes_editable && editor.current?.inProgress()) {
      setAlert("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
      return;
    }
    setError(undefined);
    applyEdit.mutate(
      {
        url: values.url.trim(),
        title: values.title.trim(),
        service: values.service,
        notes: edit.notes_editable ? notesOf(editor, initial) : undefined,
      },
      {
        onSuccess: () => {
          announce("Lien mis à jour.");
          close();
        },
        onError: (err) => {
          const r = linkRefusal(err, "Le lien n'a pas pu être enregistré. Ta saisie est gardée.");
          if (r.champ) refuseAddress(r.champ);
          else setAlert(r.alerte ?? null);
        },
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-t`} className="flex flex-col gap-3 print:hidden">
      <h2 id={`${ids}-t`} className="sr-only">
        Modifier ce lien
      </h2>
      {!isOpen ? (
        <p className="m-0">
          <button ref={toggle} type="button" aria-expanded={false} onClick={open} className={secondaryButtonClass}>
            Modifier ce lien
          </button>
        </p>
      ) : (
        <form noValidate onSubmit={save} className="flex flex-col gap-4 rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
          <LinkFields
            ids={ids}
            valeurs={values}
            change={(v) => setValues((x) => ({ ...x, ...v }))}
            addressError={error}
            cle={nError}
            busy={busy}
            addressField={addressField}
            services={edit.services}
            notes={edit.notes_editable ? { editor, initial } : null}
            upload={(f) => sendFile(f, { hubId: project.hub_id })}
          />
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
              {busy ? "Enregistrement…" : "Enregistrer"}
            </button>
            <button type="button" onClick={close} className={subtleLinkClass}>
              Annuler
            </button>
          </div>
          {alert && (
            <p key={nAlert} role="alert" className="m-0 text-sm font-bold text-alerte">
              {alert}
            </p>
          )}
        </form>
      )}
    </section>
  );
}

// Archiver ou restaurer, et la corbeille (après confirmation), par l'API des
// recordings, dans le hub du projet. La corbeille ramène au dossier.
function Actions({ data, titre: title, announce }: { data: ProjectCloudLink; titre: React.RefObject<HTMLHeadingElement | null>; announce: Announce }) {
  const { projet: project, lien: link, dossier: folder } = data;
  const navigate = useNavigate();
  const keys = [projectCloudLinkKey(project.id, link.id), ...DOCUMENTS_LISTS];
  const archiveIt = useArchiveRecording(link.id, keys);
  const trash = useRecordingTrash(link.id, projectCloudLinkKey(project.id, link.id), DOCUMENTS_LISTS);
  const [confirm, setConfirm] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const trigger = useRef<HTMLButtonElement>(null);
  const renderFocus = useFocusAfter();
  const busy = archiveIt.isPending || trash.isPending;
  const archive = link.status === "archived";

  const failure = (e: unknown, defaultValue: string) => {
    if (e instanceof ApiError && e.code === "read_only_project") {
      announce("Tu lis ce projet sans pouvoir y écrire.");
      renderFocus(() => title.current);
      return;
    }
    setError(defaultValue);
    setNError((n) => n + 1);
  };

  return (
    <div className="flex flex-col gap-2">
      <ul aria-label="Gestes sur le lien" className="print:hidden m-0 flex list-none flex-wrap items-center gap-2 p-0">
        <li>
          <button
            type="button"
            aria-disabled={busy || undefined}
            onClick={() => {
              if (busy) return;
              archiveIt.mutate(
                { hubId: project.hub_id, archiver: !archive },
                {
                  onSuccess: () => {
                    setError(null);
                    announce(archive ? "Lien restauré." : "Lien archivé.");
                  },
                  onError: (e) => failure(e, archive ? "Le lien n'a pas pu être restauré." : "Le lien n'a pas pu être archivé."),
                },
              );
            }}
            className={secondaryButtonClass}
          >
            {archive ? "Restaurer" : "Archiver"}
          </button>
        </li>
        <li>
          <button
            ref={trigger}
            type="button"
            aria-expanded={confirm}
            onClick={() => setConfirm(true)}
            className={`${buttonClass} bg-white text-alerte ring-2 ring-inset ring-alerte`}
          >
            Mettre à la corbeille
          </button>
        </li>
      </ul>
      {confirm && (
        <ConfirmationOnline
          texte="Mettre ce lien à la corbeille ?"
          libelle="Mettre à la corbeille"
          namedByQuestion
          danger
          envoi={trash.isPending}
          onConfirm={() =>
            trash.mutate(project.hub_id, {
              onSuccess: () => navigate(folderLink(project.id, folder.id), { state: { annonce: "Lien mis à la corbeille." } }),
              onError: (e) => {
                setConfirm(false);
                failure(e, "Le lien n'a pas pu être mis à la corbeille.");
                renderFocus(() => trigger.current);
              },
            })
          }
          onCancel={() => {
            setConfirm(false);
            renderFocus(() => trigger.current);
          }}
        />
      )}
      {error && (
        <p key={nError} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}
