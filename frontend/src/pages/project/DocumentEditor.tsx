import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  linkOfDocument,
  folderLinkOrLens,
  useDocumentComposer,
  useProjectDocument,
  useWriteDocument,
  useEditDocument,
  type DocumentComposer,
  type ProjectDocument,
  type NewDocument as Sending,
} from "../../api/projectDocument";
import { hourDateField } from "../../lib/dates";
import { type EditorHandle } from "../messaging/RichEditor";
import { emptyBody, textOf } from "../messaging/rich";
import { sendFile } from "../../api/directUpload";
import { VoiceNoteField, useBodyNote } from "./BodyVoiceNote";
import {
  SchedulingField,
  TitleField,
  Loading,
  NotificationChoice,
  Body,
  MISSING_DATE,
  Header,
  NotFound,
  button as buttonClass,
  secondaryButton as secondaryButtonClass,
  card as cardClass,
  missingBody,
  datePublication,
  focus,
  subtleLink as subtleLinkClass,
  noteRefusal,
  serverRefusal,
  missingTitle,
  useAlert,
  type Errors,
  type ModeNotification,
} from "./editing";

// « Nouveau document » et « Modifier » d'un coffre « Docs & fichiers », d'après
// la v1 (documents/new et documents/edit) : le titre, le corps dans l'éditeur
// riche de l'app, puis, pour un nouveau document, « En publiant, prévenir… ».
// Publier, enregistrer le brouillon ou programmer la publication, comme en v1.
// La note vocale du corps (enregistrer, réécouter, retirer) part avec « Publier » (un
// brouillon ne la garde pas, comme en v1). Les fichiers se joignent dans l'éditeur ; un document dont le corps porte une pièce
// d'une autre nature garde son corps hors de l'éditeur (le titre se modifie quand même, le texte dans l'ancienne version).
// La v1 redirige ici (`RedirectionReact`), sauf pour une session Academy ; sa page « Modifier » reste servie pour une
// note vocale ou une pièce que l'éditeur ne garde pas. Chaque modification garde la version d'avant dans l'historique du document.

export function NewDocument() {
  const { id } = useParams();
  const projectId = Number(id);
  const valid = Number.isInteger(projectId) && projectId > 0;
  const [params] = useSearchParams();
  const requestFolder = params.get("folder");
  // « Continuer la rédaction » : mon brouillon rouvert ici (`?draft=`).
  const requestDraft = params.get("draft");
  const query = useDocumentComposer(projectId, requestFolder, requestDraft);
  const h1 = useRef<HTMLHeadingElement>(null);
  // Arriver sur l'écran pose le focus sur son titre (navigation dans l'app).
  useEffect(() => h1.current?.focus(), []);
  const c = query.data;
  const back = c ? folderLinkOrLens(projectId, c.vault.id, params) : `/projects/${projectId}/documents`;

  const refusal = query.error instanceof ApiError ? query.error : null;
  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {!valid || (!c && refusal && [403, 404].includes(refusal.status)) ? (
        <NotFound
          h1={h1}
          lien={valid ? `/projects/${projectId}/documents` : "/projects"}
          labelLink={valid ? "Voir les documents du projet" : "Voir les projets"}
          texte={
            refusal?.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas y publier de document."
              : requestDraft
                ? "Ce brouillon est introuvable : il a peut-être déjà été publié ou supprimé."
                : "Ce dossier est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : c ? (
        <>
          <Header retour={back} labelBack={c.vault.title} projet={c.project.name} titre={c.draft ? "Reprendre le brouillon" : "Nouveau document"} h1={h1} />
          <NewForm projetId={projectId} retour={back} composer={c} />
        </>
      ) : (
        <>
          <Header retour={back} labelBack="Documents" titre="Nouveau document" h1={h1} />
          <Loading texte="Chargement du composeur…" erreur={query.isError} retry={() => void query.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function NewForm({ projetId: projectId, retour: back, composer }: { projetId: number; retour: string; composer: DocumentComposer }) {
  const ids = useId();
  const navigate = useNavigate();
  const write = useWriteDocument(projectId);
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const dateField = useRef<HTMLInputElement>(null);
  // Un brouillon rouvert remplit le formulaire avec ce qu'il a retenu.
  const b = composer.draft;
  const [title, setTitle] = useState(b?.title ?? "");
  const [body, setBody] = useState(b?.body ?? "");
  const [mode, setMode] = useState<ModeNotification>(b?.notify_mode ?? "subscribers");
  const [chosen, setChosen] = useState<number[]>(b?.notify_user_ids ?? []);
  const [date, setDate] = useState(b?.publish_at ? hourDateField(b.publish_at, b.time_zone) : "");
  const [errors, setErrors] = useState<Errors>({});
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const [inProgress, setInProgress] = useState<Sending["action"] | null>(null);
  const voiceNote = useBodyNote(composer.project.hub_id, "document");
  const busy = write.isPending;

  const send = (action: Sending["action"]) => {
    if (busy) return;
    const html = editor.current?.html() ?? body;
    const empty = !textOf(html);
    const e: Errors = {};
    if (action === "publish" && !title.trim()) e.titre = missingTitle("document");
    if (action !== "publish" && empty) e.corps = missingBody("document");
    if (action === "schedule" && !date) e.date = MISSING_DATE;
    // Les erreurs d'une tentative précédente partent dès que les contrôles
    // passent : un refus du serveur ne redit jamais un titre déjà corrigé.
    setErrors(e);
    if (Object.keys(e).length > 0) setNErrors((n) => n + 1);
    setAlert(null);
    voiceNote.setRefusal(null);
    if (e.titre) return titleField.current?.focus();
    if (e.corps) return editor.current?.focus();
    if (e.date) return dateField.current?.focus();
    if (editor.current?.inProgress()) return setAlert("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    if (voiceNote.attente) return setAlert(voiceNote.attente);
    if (action !== "publish" && voiceNote.signedId) {
      return setAlert("Une note vocale ne se garde pas dans un brouillon : publie le document, ou retire la note.");
    }

    setInProgress(action);
    write.mutate(
      {
        vaultId: composer.vault.id,
        title: title.trim(),
        body: empty ? "" : html,
        notify: mode,
        notifyUserIds: chosen,
        action,
        publishAt: date,
        draftId: b?.id,
        noteVocale: voiceNote.signedId,
      },
      {
        onSuccess: (r) => {
          if (action === "publish" && r.document) {
            navigate(linkOfDocument(projectId, r.document.id), { state: { annonce: "Document publié." } });
          } else {
            navigate(back, {
              state: { annonce: action === "schedule" ? `Publication programmée pour le ${datePublication(date)}.` : "Brouillon enregistré." },
            });
          }
        },
        onError: (err) => {
          setInProgress(null);
          const defaultValue =
            action === "publish" ? "Le document n'a pas pu être publié. Ton texte est gardé." : "Le brouillon n'a pas pu être enregistré. Ton texte est gardé.";
          // Une date passée est l'erreur d'un champ : elle se dit sur lui.
          if (err instanceof ApiError && err.code === "publish_at_past") {
            setErrors({ date: serverRefusal(err, defaultValue, "document") });
            setNErrors((n) => n + 1);
            dateField.current?.focus();
            return;
          }
          if (noteRefusal(err)) return voiceNote.setRefusal(serverRefusal(err, defaultValue, "document"));
          setAlert(serverRefusal(err, defaultValue, "document"));
        },
      },
    );
  };

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        send("publish");
      }}
      className={`${cardClass} flex flex-col gap-5`}
    >
      <TitleField ids={ids} titre={title} setTitle={setTitle} erreur={errors.titre} cle={nErrors} busy={busy} titleField={titleField} />
      <Body
        ids={ids}
        editor={editor}
        initial={b?.body ?? ""}
        libelle="Document"
        erreur={errors.corps}
        cle={nErrors}
        onChange={setBody}
        upload={(f) => sendFile(f, { hubId: composer.project.hub_id })}
      />
      <VoiceNoteField etat={voiceNote} genre="document" publicationSingle />

      <NotificationChoice
        ids={ids}
        abonnes={composer.subscribers}
        personnes={composer.people}
        mode={mode}
        setMode={setMode}
        chosen={chosen}
        setChosen={setChosen}
      />

      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {inProgress === "publish" ? "Publication…" : "Publier"}
          </button>
          <button type="button" onClick={() => send("draft")} aria-disabled={busy || undefined} className={secondaryButtonClass}>
            {inProgress === "draft" ? "Enregistrement…" : "Enregistrer le brouillon"}
          </button>
          <Link to={back} className={subtleLinkClass}>
            Annuler
          </Link>
        </div>
        <SchedulingField
          ids={ids}
          genre="document"
          date={date}
          setDate={setDate}
          erreur={errors.date}
          cle={nErrors}
          busy={busy}
          inProgress={inProgress === "schedule"}
          dateField={dateField}
          schedule={() => send("schedule")}
        />
        {alert && (
          <p key={nAlert} role="alert" className="m-0 text-sm font-bold text-alerte">
            {alert}
          </p>
        )}
      </div>
    </form>
  );
}

export function EditDocument() {
  const { id, documentId } = useParams();
  const projectId = Number(id);
  const docId = Number(documentId);
  const valid = [projectId, docId].every((n) => Number.isInteger(n) && n > 0);
  const query = useProjectDocument(projectId, docId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const d = query.data;
  const documentPage = linkOfDocument(projectId, docId);

  const notFound = !valid || (!d && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {notFound ? (
        <NotFound
          h1={h1}
          lien={valid ? `/projects/${projectId}/documents` : "/projects"}
          labelLink={valid ? "Voir les documents du projet" : "Voir les projets"}
          texte="Ce document est introuvable, ou tu n'y as pas accès."
        />
      ) : d ? (
        <>
          <Header retour={documentPage} labelBack={d.document.title} projet={d.projet.name} titre="Modifier le document" h1={h1} />
          {d.edit ? (
            <EditForm projetId={projectId} documentId={docId} data={d} edit={d.edit} />
          ) : (
            <p className="m-0 text-encre-douce">
              Tu lis ce projet sans pouvoir y écrire.{" "}
              <Link to={documentPage} className={`font-bold text-prune underline ${focus}`}>
                Revenir au document
              </Link>
            </p>
          )}
        </>
      ) : (
        <>
          <Header retour={documentPage} labelBack="Le document" titre="Modifier le document" h1={h1} />
          <Loading texte="Chargement du document…" erreur={query.isError} retry={() => void query.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function EditForm({
  projetId: projectId,
  documentId,
  data,
  edit,
}: {
  projetId: number;
  documentId: number;
  data: ProjectDocument;
  edit: NonNullable<ProjectDocument["edit"]>;
}) {
  const ids = useId();
  const navigate = useNavigate();
  const applyEdit = useEditDocument(projectId, documentId);
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  // Le formulaire part du document tel qu'il était à l'ouverture : un
  // rechargement en arrière-plan n'écrase pas la saisie.
  const [title, setTitle] = useState(data.document.title);
  const [initial] = useState(edit.body_source_html ?? "");
  const [errors, setErrors] = useState<Errors>({});
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const voiceNote = useBodyNote(data.projet.hub_id, "document");
  const busy = applyEdit.isPending;
  const documentPage = linkOfDocument(projectId, documentId);

  const save = (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    if (!title.trim()) {
      setErrors({ titre: missingTitle("document") });
      setNErrors((n) => n + 1);
      setAlert(null);
      voiceNote.setRefusal(null);
      titleField.current?.focus();
      return;
    }
    setErrors({});
    setAlert(null);
    voiceNote.setRefusal(null);
    if (editor.current?.inProgress()) {
      setAlert("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
      return;
    }
    if (voiceNote.attente) {
      setAlert(voiceNote.attente);
      return;
    }
    const html = edit.body_editable ? (editor.current?.html() ?? initial) : undefined;
    applyEdit.mutate(
      { title: title.trim(), body: html === undefined ? undefined : emptyBody(html) ? "" : html, noteVocale: voiceNote.signedId, retirerNote: voiceNote.retirer },
      {
        onSuccess: () => navigate(documentPage, { state: { annonce: "Document mis à jour." } }),
        onError: (err) =>
          noteRefusal(err) ? voiceNote.setRefusal(serverRefusal(err, "Le document n'a pas pu être enregistré. Ton texte est gardé.", "document")) : setAlert(serverRefusal(err, "Le document n'a pas pu être enregistré. Ton texte est gardé.", "document")),
      },
    );
  };

  return (
    <form noValidate onSubmit={save} className={`${cardClass} flex flex-col gap-5`}>
      <TitleField ids={ids} titre={title} setTitle={setTitle} erreur={errors.titre} cle={nErrors} busy={busy} titleField={titleField} />
      {edit.body_editable ? (
        <Body ids={ids} editor={editor} initial={initial} libelle="Document" upload={(f) => sendFile(f, { hubId: data.projet.hub_id })} />
      ) : (
        <div className="flex flex-col gap-1 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">
          <p className="m-0">Ce document porte un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : son texte reste tel quel, le titre se modifie quand même.</p>
        </div>
      )}
      <VoiceNoteField etat={voiceNote} existing={data.document.note_vocale} genre="document" />
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {busy ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={documentPage} className={subtleLinkClass}>
          Annuler
        </Link>
      </div>
      {alert && (
        <p key={nAlert} role="alert" className="m-0 text-sm font-bold text-alerte">
          {alert}
        </p>
      )}
    </form>
  );
}
