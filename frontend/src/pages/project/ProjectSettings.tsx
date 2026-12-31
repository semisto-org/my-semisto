import { useEffect, useId, useRef, useState } from "react";
import { Breadcrumb } from "../../ui/Navigation";
import { Link, useLocation, useNavigate, useParams } from "react-router";
import { sendFile } from "../../api/directUpload";
import { ApiError } from "../../api/client";
import {
  useProjectImage,
  useDiscardProject,
  useEditProject,
  useProjectSettings,
  type ProjectFields,
  type ProjectSettings as Data,
} from "../../api/projectSettings";
import { useAnnouncer } from "../../lib/announce";
import { Tabs } from "./TabSettings";
import { SearchableList } from "../../ui/SearchableList";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { type EditorHandle } from "../messaging/RichEditor";
import { emptyBody } from "../messaging/rich";
import { RichText } from "../../components/RichText";
import { help as helpClass, button as buttonClass, secondaryButton as secondaryButtonClass, card as cardClass, field as fieldClass, Body, label as labelClass, focus, subtleLink as subtleLinkClass, useAlert } from "./editing";

// « Réglages du projet », d'après la v1 : l'écran `projects/edit` (le nom et la
// description dans l'éditeur riche, l'affichage des onglets) et les bascules du
// menu ··· (l'accès, archiver ou désarchiver, la corbeille). Réservé aux admins
// du projet et du hub (`Project#manageable_by?`) ; la corbeille aux seuls
// admins du hub, jamais pour le QG. L'ordre et le nom des onglets, l'ajout d'un
// outil, la veille de Nova, le pôle, les dates et l'image du projet sont ici ;
// les réglages propres à chaque outil ont leur écran (`ToolSettings`). Le dossier
// du projet se choisit avec le pôle (le select « Dossier » du menu v1).

const fieldErrorClass = "m-0 text-sm font-bold text-alerte";
const cardTitleClass = "m-0 text-lg font-black text-encre";

// Un refus du serveur, dit dans la langue de l'écran.
const refusal = (e: unknown, defaultValue: string) => {
  if (!(e instanceof ApiError)) return defaultValue;
  switch (e.code) {
    case "project_admins_only":
      return "Seuls les admins du projet, ou du hub, changent ses réglages.";
    case "forbidden":
      return "Seuls les admins du hub mettent un projet à la corbeille.";
    case "hq_protected":
      return "Le quartier général ne s'archive pas et ne se jette pas.";
    case "hq_access_fixed":
      return "Le quartier général reste ouvert à tout le hub.";
    case "invalid_signed_id":
    case "upload_incomplete":
      return "Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau.";
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    default: {
      const messages = (e.details as { error?: { messages?: string[] } }).error?.messages;
      return messages?.length ? `${defaultValue} ${messages.join(" ")}` : defaultValue;
    }
  }
};

export function ProjectSettings() {
  const { id } = useParams();
  const projectId = Number(id);
  const valid = Number.isInteger(projectId) && projectId > 0;
  const query = useProjectSettings(projectId);
  const h1 = useRef<HTMLHeadingElement>(null);
  // Arriver sur l'écran pose le focus sur son titre (navigation dans l'app).
  useEffect(() => h1.current?.focus(), []);
  const r = query.data;
  const error = query.error instanceof ApiError ? query.error : null;
  const closed = !valid || (error && [403, 404].includes(error.status));

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <Breadcrumb
        items={[
          { label: "Projets", to: "/projects" },
          ...(valid ? [{ label: r?.project.name ?? "Le projet", to: `/projects/${projectId}` }] : []),
          { label: "Réglages" },
        ]}
      />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre focus:outline-none">
        Réglages du projet
      </h1>
      {closed ? (
        <p className="m-0 text-encre-douce">
          {error?.code === "project_admins_only"
            ? "Seuls les admins du projet, ou du hub, ouvrent ses réglages."
            : "Ce projet est introuvable, ou tu n'y as pas accès."}{" "}
          <Link to={valid && error?.status === 403 ? `/projects/${projectId}` : "/projects"} className={`font-bold text-prune underline ${focus}`}>
            {valid && error?.status === 403 ? "Revenir au projet" : "Voir les projets"}
          </Link>
        </p>
      ) : r ? (
        <Settings r={r} />
      ) : query.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les réglages.</p>
          <button type="button" onClick={() => void query.refetch().finally(() => h1.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement des réglages…
        </p>
      )}
    </div>
  );
}

function Settings({ r }: { r: Data }) {
  // Une seule zone d'annonce pour les gestes de l'écran : chaque succès est redit.
  const [announcement, announce] = useAnnouncer();
  // Le retrait d'un outil (écran « Réglages de l'outil ») laisse son annonce ici.
  const location = useLocation();
  const navigate = useNavigate();
  const arrival = (location.state as { announcement?: unknown } | null)?.announcement;
  useEffect(() => {
    if (typeof arrival !== "string" || !arrival) return;
    announce(arrival);
    navigate(`${location.pathname}${location.search}`, { replace: true, state: null, preventScrollReset: true });
  }, [arrival, announce, navigate, location.pathname, location.search]);
  return (
    <>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <NameAndDescription r={r} announce={announce} />
      <ProjectImage r={r} announce={announce} />
      <Access r={r} announce={announce} />
      <Tabs r={r} announce={announce} />
      {(r.can_archive || r.can_trash) && <EndOfLife r={r} announce={announce} />}
    </>
  );
}

type Section = { r: Data; announce: (t: string) => void };

const TYPES_IMAGE = ["image/png", "image/jpeg", "image/webp", "image/gif"];
const IMAGE_MAX = 5 * 1024 * 1024;

// L'image du projet (v1 `projects/edit`, ISC-596) : la pastille d'initiale
// reste le défaut ; on pose, remplace ou retire une image (PNG, JPEG, WebP ou
// GIF, 5 Mo au plus). Le fichier part en envoi direct, puis se pose par PATCH.
function ProjectImage({ r, announce }: Section) {
  const ids = useId();
  const image = useProjectImage(r.project.id, r.project.hub_id);
  const file = useRef<HTMLInputElement>(null);
  const choose = useRef<HTMLButtonElement>(null);
  const [sending, setSending] = useState(false);
  const [alert, setAlert, nAlert] = useAlert();
  const [broken, setBroken] = useState(false);
  const busy = sending || image.isPending;
  const withIt = Boolean(r.project.image_url) && !broken;
  useEffect(() => setBroken(false), [r.project.image_url]);

  const returnFocus = () => window.setTimeout(() => choose.current?.focus());

  const chooseFile = async (f: File | undefined) => {
    if (file.current) file.current.value = "";
    if (!f || busy) return;
    setAlert(null);
    if (!TYPES_IMAGE.includes(f.type)) {
      setAlert("Image inchangée : choisis une image PNG, JPEG, WebP ou GIF.");
      return returnFocus();
    }
    if (f.size > IMAGE_MAX) {
      setAlert("Image inchangée : elle dépasse 5 Mo.");
      return returnFocus();
    }
    setSending(true);
    try {
      const signedId = await sendFile(f, { hubId: r.project.hub_id });
      await image.mutateAsync({ signedId });
      announce("Image du projet enregistrée.");
    } catch (e) {
      setAlert(refusal(e, "Image inchangée : elle n'a pas pu être envoyée. Réessaie."));
    } finally {
      setSending(false);
      returnFocus();
    }
  };

  const remove = () => {
    if (busy) return;
    setAlert(null);
    image.mutate(
      { remove: true },
      {
        onSuccess: () => {
          announce("Image du projet retirée.");
          returnFocus();
        },
        onError: (e) => setAlert(refusal(e, "L'image n'a pas pu être retirée. Réessaie.")),
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-titre`} data-testid="project-icon-setting" className={`${cardClass} flex flex-col gap-3`}>
      <h2 id={`${ids}-titre`} className={cardTitleClass}>
        Image du projet
      </h2>
      <div className="flex flex-wrap items-center gap-4">
        {withIt ? (
          <img src={r.project.image_url ?? undefined} alt="" onError={() => setBroken(true)} className="h-16 w-16 flex-none rounded-xl object-cover" data-testid="project-icon-image" />
        ) : (
          <span aria-hidden="true" className="inline-flex h-16 w-16 flex-none items-center justify-center rounded-xl bg-encre text-2xl font-bold text-white" data-testid="project-icon-fallback">
            {r.project.name.trim().charAt(0).toUpperCase()}
          </span>
        )}
        <div className="flex flex-wrap items-center gap-2">
          <input
            ref={file}
            id={`${ids}-fichier`}
            type="file"
            accept={TYPES_IMAGE.join(",")}
            className="sr-only"
            tabIndex={-1}
            aria-label="Fichier de l'image du projet"
            onChange={(e) => void chooseFile(e.target.files?.[0])}
          />
          <button ref={choose} type="button" aria-disabled={busy || undefined} onClick={() => !busy && file.current?.click()} className={secondaryButtonClass}>
            {sending || image.isPending ? "Envoi…" : r.project.image_url ? "Remplacer l'image" : "Choisir une image"}
          </button>
          {r.project.image_url && (
            <button type="button" aria-disabled={busy || undefined} onClick={remove} className={`${buttonClass} text-alerte underline`}>
              Retirer l'image
            </button>
          )}
        </div>
      </div>
      <p className={helpClass}>Sans image, la pastille d'initiale reste. PNG, JPEG, WebP ou GIF, 5 Mo au plus.</p>
      {alert && (
        <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
          {alert}
        </p>
      )}
    </section>
  );
}

function NameAndDescription({ r, announce }: Section) {
  const ids = useId();
  const edit = useEditProject(r.project.id, r.project.hub_id);
  const editor = useRef<EditorHandle>(null);
  const nameField = useRef<HTMLInputElement>(null);
  // La description ne part que si on l'a touchée : la renvoyer telle quelle la
  // ferait passer par l'assainisseur de l'éditeur, qui perdrait ce qu'il ne sait
  // pas relire (un simple renommage ne doit rien abîmer).
  const descriptionTouched = useRef(false);
  const [name, setName] = useState(r.project.name);
  const [start, setStart] = useState(r.project.starts_on ?? "");
  const [end, setEnd] = useState(r.project.ends_on ?? "");
  const [pole, setPole] = useState(r.project.pole_id ? String(r.project.pole_id) : "");
  const [folder, setFolder] = useState(r.project.folder_id ? String(r.project.folder_id) : "");
  const [eve, setEve] = useState(r.project.nova_watch);
  const [endError, setEndError] = useState<string | null>(null);
  const endField = useRef<HTMLInputElement>(null);
  const [nameError, setNameError] = useState<string | null>(null);
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const busy = edit.isPending;

  // Le focus va au champ refusé, une fois par tentative.
  useEffect(() => {
    if (nErrors > 0) (nameError ? nameField : endField).current?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [nErrors]);

  const send = () => {
    if (busy) return;
    setAlert(null);
    if (!name.trim()) {
      setNameError("Donne un nom au projet.");
      setNErrors((n) => n + 1);
      return;
    }
    setNameError(null);
    // Comme un message : un fichier encore en route n'est pas joint, enregistrer
    // maintenant le perdrait.
    if (r.project.description_editable && editor.current?.inProgress()) {
      setAlert("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
      return;
    }
    if (start && end && end < start) {
      setEndError("La fin du projet ne peut pas précéder son début.");
      setNErrors((n) => n + 1);
      return;
    }
    setEndError(null);
    const fields: ProjectFields = { name: name.trim() };
    // Seuls les réglages touchés partent ; une date vidée efface la date.
    if (start !== (r.project.starts_on ?? "")) fields.starts_on = start;
    if (end !== (r.project.ends_on ?? "")) fields.ends_on = end;
    if (pole !== (r.project.pole_id ? String(r.project.pole_id) : "")) fields.pole_id = pole ? Number(pole) : null;
    if (folder !== (r.project.folder_id ? String(r.project.folder_id) : "")) fields.folder_id = folder ? Number(folder) : null;
    if (eve !== r.project.nova_watch) fields.nova_watch = eve;
    const withDescription = r.project.description_editable && descriptionTouched.current;
    if (withDescription) {
      const html = editor.current?.html() ?? "";
      fields.description = emptyBody(html) ? "" : html;
    }
    edit.mutate(fields, {
      onSuccess: () => {
        if (withDescription) descriptionTouched.current = false;
        announce(withDescription ? "Réglages et description enregistrés." : "Réglages enregistrés.");
      },
      onError: (e) => setAlert(refusal(e, "Les changements n'ont pas pu être enregistrés. Ta saisie est gardée.")),
    });
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${cardClass} flex flex-col gap-5`}>
      <h2 id={`${ids}-titre`} className={cardTitleClass}>
        Nom, description et dates
      </h2>
      <form
        noValidate
        onSubmit={(e) => {
          e.preventDefault();
          send();
        }}
        className="flex flex-col gap-5"
      >
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-nom`} className={labelClass}>
            Nom
          </label>
          <input
            ref={nameField}
            id={`${ids}-nom`}
            type="text"
            value={name}
            onChange={(e) => setName(e.target.value)}
            readOnly={busy}
            aria-invalid={nameError ? true : undefined}
            aria-describedby={nameError ? `${ids}-nom-erreur` : undefined}
            className={fieldClass}
          />
          {nameError && (
            <p key={nErrors} id={`${ids}-nom-erreur`} role="alert" className={fieldErrorClass}>
              {nameError}
            </p>
          )}
        </div>
        {r.project.description_editable ? (
          <Body
            ids={ids}
            editor={editor}
            initial={r.project.description_source_html ?? r.project.description_html ?? ""}
            label="Description"
            upload={(f) => sendFile(f, { hubId: r.project.hub_id })}
            onChange={() => {
              descriptionTouched.current = true;
            }}
          />
        ) : (
          <div className="flex flex-col gap-1">
            <p className="m-0 text-sm text-encre-douce">La description porte un élément que cet écran ne sait pas garder (une image dont l'adresse n'est pas sûre, par exemple) : elle reste telle quelle.</p>
            {r.project.description_html && <RichText html={r.project.description_html} data-testid="description-lecture" />}
          </div>
        )}
        {r.poles.length > 0 && (
          <SearchableList
            label="Pôle"
            visibleLabel={labelClass}
            options={[{ value: "", label: "Aucun pôle" }, ...r.poles.map((p) => ({ value: String(p.id), label: p.label }))]}
            value={pole}
            onChoose={setPole}
          />
        )}
        {r.folders.length > 0 && (
          <SearchableList
            label="Dossier"
            visibleLabel={labelClass}
            options={[{ value: "", label: "Aucun dossier" }, ...r.folders.map((f) => ({ value: String(f.id), label: f.name }))]}
            value={folder}
            onChoose={setFolder}
          />
        )}
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <div className="flex flex-col gap-1">
            <label htmlFor={`${ids}-debut`} className={labelClass}>
              Début du projet
            </label>
            <input id={`${ids}-debut`} type="date" value={start} onChange={(e) => setStart(e.target.value)} className={fieldClass} />
          </div>
          <div className="flex flex-col gap-1">
            <label htmlFor={`${ids}-fin`} className={labelClass}>
              Fin du projet
            </label>
            <input
              ref={endField}
              id={`${ids}-fin`}
              type="date"
              value={end}
              onChange={(e) => setEnd(e.target.value)}
              aria-invalid={endError ? true : undefined}
              aria-describedby={`${ids}-fin-aide${endError ? ` ${ids}-fin-erreur` : ""}`}
              className={fieldClass}
            />
            <p id={`${ids}-fin-aide`} className={helpClass}>
              La fin du projet devient un jalon du calendrier. Vide le champ pour retirer une date.
            </p>
            {endError && (
              <p key={nErrors} id={`${ids}-fin-erreur`} role="alert" className={fieldErrorClass}>
                {endError}
              </p>
            )}
          </div>
        </div>
        <label className="flex min-h-11 cursor-pointer items-start gap-3 rounded-lg border border-encre/14 px-3 py-2 text-[15px] text-encre">
          <input type="checkbox" checked={eve} onChange={(e) => setEve(e.target.checked)} className="mt-1 h-5 w-5 flex-none accent-prune" />
          <span>
            <strong>Veille de Nova</strong>
            <span className="block text-sm text-encre-douce">Chaque lundi, Nova relit le projet et ne parle que si quelque chose coince. Elle reste en lecture seule.</span>
          </span>
        </label>
        {alert && (
          <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
            {alert}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {busy ? "Enregistrement…" : "Enregistrer"}
          </button>
          <Link to={`/projects/${r.project.id}`} className={subtleLinkClass}>
            Revenir au projet
          </Link>
        </div>
      </form>
    </section>
  );
}

function Access({ r, announce }: Section) {
  const ids = useId();
  const edit = useEditProject(r.project.id, r.project.hub_id);
  const [alert, setAlert, nAlert] = useAlert();
  const open = r.project.access === "all_access";

  const toggle = () => {
    if (edit.isPending) return;
    setAlert(null);
    edit.mutate(
      { access: open ? "invite_only" : "all_access" },
      {
        onSuccess: () => announce(open ? "Le projet est maintenant sur invitation." : "Le projet est maintenant accessible à tout le hub."),
        onError: (e) => setAlert(refusal(e, "L'accès n'a pas pu être changé.")),
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${cardClass} flex flex-col gap-3`}>
      <h2 id={`${ids}-titre`} className={cardTitleClass}>
        Accès
      </h2>
      <p className="m-0 text-[15px] text-encre">
        Ce projet est <strong>{open ? "accessible à tout le hub" : "sur invitation"}</strong>.{" "}
        {open ? "Tous les membres du hub y ont accès." : "Seules les personnes du projet y ont accès."}
      </p>
      {r.project.hq ? (
        <p className={helpClass}>L'Agenda et le fil du hub y vivent : son accès ne se change pas.</p>
      ) : (
        <div className="flex flex-wrap items-center gap-3">
          {/* Un seul bouton dont le libellé suit l'état : il garde le focus. */}
          <button type="button" aria-disabled={edit.isPending || undefined} onClick={toggle} className={secondaryButtonClass}>
            {edit.isPending ? "Changement…" : open ? "Passer sur invitation" : "Passer en accès à tout le hub"}
          </button>
        </div>
      )}
      {alert && (
        <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
          {alert}
        </p>
      )}
    </section>
  );
}

function EndOfLife({ r, announce }: Section) {
  const ids = useId();
  const navigate = useNavigate();
  const edit = useEditProject(r.project.id, r.project.hub_id);
  const discard = useDiscardProject(r.project.id, r.project.hub_id);
  const [confirm, setConfirm] = useState<"archiver" | "jeter" | null>(null);
  const [alert, setAlert, nAlert] = useAlert();
  // Le focus suit le geste, dans un effet à compteur : une confirmation
  // refermée le rend au bouton qui l'a ouverte ; archiver le pose sur
  // « Désarchiver », désarchiver sur « Archiver ».
  const [target, setTarget] = useState<{ button: "archiver" | "desarchiver" | "jeter"; n: number } | null>(null);
  const aim = (button: "archiver" | "desarchiver" | "jeter") => setTarget((x) => ({ button: button, n: (x?.n ?? 0) + 1 }));
  const archiveButton = useRef<HTMLButtonElement>(null);
  const unarchiveButton = useRef<HTMLButtonElement>(null);
  const discardButton = useRef<HTMLButtonElement>(null);
  const archive = r.project.archived;
  useEffect(() => {
    if (!target) return;
    const refs = { archiver: archiveButton, desarchiver: unarchiveButton, jeter: discardButton };
    refs[target.button].current?.focus();
  }, [target, archive]);

  const close = (action: "archiver" | "jeter") => {
    setConfirm(null);
    aim(action);
  };

  const changeStatus = (status: "active" | "archived") => {
    if (edit.isPending) return;
    setAlert(null);
    edit.mutate(
      { status },
      {
        onSuccess: () => {
          setConfirm(null);
          aim(status === "archived" ? "desarchiver" : "archiver");
          announce(status === "archived" ? "Projet archivé." : "Projet désarchivé.");
        },
        onError: (e) => setAlert(refusal(e, status === "archived" ? "Le projet n'a pas pu être archivé." : "Le projet n'a pas pu être désarchivé.")),
      },
    );
  };

  const putToTrash = () => {
    if (discard.isPending) return;
    setAlert(null);
    discard.mutate(undefined, {
      onSuccess: () => navigate("/projects", { state: { announcement: `« ${r.project.name} » est à la corbeille.` } }),
      onError: (e) => setAlert(refusal(e, "Le projet n'a pas pu être mis à la corbeille.")),
    });
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${cardClass} flex flex-col gap-4`}>
      <h2 id={`${ids}-titre`} className={cardTitleClass}>
        Archiver ou jeter
      </h2>
      {r.can_archive && (
        <div className="flex flex-col gap-2">
          <p className="m-0 text-sm text-encre-douce">
            {r.project.archived
              ? "Ce projet est archivé : il sort des listes du quotidien et reste lisible."
              : "Un projet archivé sort des listes du quotidien. Il reste lisible et se désarchive à tout moment."}
          </p>
          {r.project.archived ? (
            <div>
              <button
                ref={unarchiveButton}
                type="button"
                aria-disabled={edit.isPending || undefined}
                onClick={() => changeStatus("active")}
                className={secondaryButtonClass}
              >
                {edit.isPending ? "Désarchivage…" : "Désarchiver"}
              </button>
            </div>
          ) : confirm === "archiver" ? (
            <ConfirmationOnline
              text="Archiver ce projet ?"
              label="Archiver"
              sending={edit.isPending}
              onConfirm={() => changeStatus("archived")}
              onCancel={() => close("archiver")}
              namedByQuestion
            />
          ) : (
            <div>
              <button ref={archiveButton} type="button" onClick={() => setConfirm("archiver")} className={secondaryButtonClass}>
                Archiver
              </button>
            </div>
          )}
        </div>
      )}
      {r.can_trash && (
        <div className="flex flex-col gap-2 border-t border-encre/10 pt-4">
          {confirm === "jeter" ? (
            <ConfirmationOnline
              text={`Tout ce que contient ce projet quitte l'application pour toute l'équipe. Un admin pourra le restaurer depuis l'Adminland pendant ${r.trash_days} jours ; après quoi il sera supprimé pour de bon.`}
              label="Mettre à la corbeille"
              danger
              sending={discard.isPending}
              onConfirm={putToTrash}
              onCancel={() => close("jeter")}
              namedByQuestion
            />
          ) : (
            <div>
              <button ref={discardButton} type="button" onClick={() => setConfirm("jeter")} className={`${buttonClass} bg-white text-alerte ring-2 ring-inset ring-alerte`}>
                Mettre le projet à la corbeille
              </button>
            </div>
          )}
        </div>
      )}
      {alert && (
        <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
          {alert}
        </p>
      )}
    </section>
  );
}
