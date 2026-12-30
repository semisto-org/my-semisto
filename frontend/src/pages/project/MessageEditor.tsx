import { SearchSelect } from "../../ui/SearchSelect";
import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useMessageComposer,
  useWriteMessage,
  useProjectMessage,
  useEditMessage,
  type ProposedCategory,
  type ModeNotification,
  type NewMessage as Sending,
} from "../../api/projectMessage";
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
  card as cardClass,
  field as fieldClass,
  missingBody,
  datePublication,
  label as labelClass,
  focus,
  subtleLink as subtleLinkClass,
  noteRefusal,
  serverRefusal,
  missingTitle,
  useAlert,
  type Errors,
} from "./editing";

// « Nouveau message » et « Modifier » d'un tableau de messages, d'après la v1
// (messages/new et messages/edit). Le titre, la catégorie choisie dans le
// référentiel du projet, le corps dans l'éditeur riche de l'app, puis, pour un
// nouveau message, « En publiant, prévenir… » (les abonnés du projet, des
// personnes précises ou personne). Publier, enregistrer le brouillon ou
// programmer la publication : les trois gestes de la v1, au même endroit.
// La note vocale du corps (enregistrer, réécouter, retirer) est celle du commentaire ;
// elle part avec « Publier » (un brouillon ne la garde pas, comme en v1). À la correction, les fichiers joints du texte se gardent,
// se joignent (envoi direct) et se retirent ; seul un contenu que l'éditeur ne sait
// pas garder (hors fichiers) renvoie le texte à l'ancienne version, le titre et la
// catégorie se modifiant quand même.

export const NEWS_TITLE = "Une nouvelle pour tous les membres";
export const NEWS_TEXT =
  "Ce message sera affiché sur l'accueil de tous les membres de l'association dans My Semisto, et leur sera envoyé une seule fois par e-mail dès sa publication. Une correction après publication ne renvoie pas d'e-mail.";

// Titre et catégorie, communs aux deux écrans.
export function TitleAndCategory({
  ids,
  titre: title,
  setTitle,
  categorie: category,
  setCategory,
  categories,
  erreur: error,
  cle: key,
  busy,
  titleField,
  searchable = false,
}: {
  ids: string;
  titre: string;
  setTitle: (t: string) => void;
  categorie: string;
  setCategory: (c: string) => void;
  categories: ProposedCategory[];
  erreur?: string;
  // Change à chaque tentative refusée : l'alerte du champ est redite.
  cle: number;
  busy: boolean;
  titleField: React.RefObject<HTMLInputElement | null>;
  // Liste à recherche (SearchSelect) plutôt que le select natif.
  searchable?: boolean;
}) {
  const news = categories.find((c) => String(c.id) === category)?.news;
  return (
    <>
      <TitleField ids={ids} titre={title} setTitle={setTitle} erreur={error} cle={key} busy={busy} titleField={titleField} />
      <div className="flex flex-col gap-1">
{searchable ? (
          <SearchSelect
            etiquette="Catégorie"
            visibleLabel={labelClass}
            inputId={`${ids}-categorie`}
            describedBy={news ? `${ids}-news` : undefined}
            className="sm:max-w-sm"
            valeur={category}
            onChoose={setCategory}
            options={[{ valeur: "", libelle: "Sans catégorie" }, ...categories.map((c) => ({ valeur: String(c.id), libelle: c.label }))]}
          />
        ) : (
          <>
                <label htmlFor={`${ids}-categorie`} className={labelClass}>
          Catégorie
        </label>
        <select
          id={`${ids}-categorie`}
          value={category}
          onChange={(e) => setCategory(e.target.value)}
          disabled={busy}
          aria-describedby={news ? `${ids}-news` : undefined}
          className={`${fieldClass} sm:max-w-sm`}
        >
          <option value="">Sans catégorie</option>
          {categories.map((c) => (
            <option key={c.id} value={c.id}>
              {c.label}
            </option>
          ))}
        </select>
          </>
        )}
        {news && (
          <div id={`${ids}-news`} role="note" className="mt-1 flex gap-3 rounded-xl border border-prune/20 bg-tuile-lavande px-4 py-3 text-sm text-encre-douce">
            <span aria-hidden="true" className="text-lg leading-none">
              📣
            </span>
            <div>
              <p className="m-0 font-bold text-encre">{NEWS_TITLE}</p>
              <p className="m-0 mt-0.5 text-encre-douce">{NEWS_TEXT}</p>
            </div>
          </div>
        )}
      </div>
    </>
  );
}

export function NewMessage() {
  const { id } = useParams();
  const projectId = Number(id);
  const valid = Number.isInteger(projectId) && projectId > 0;
  const [params] = useSearchParams();
  const requestTable = params.get("board");
  // « Continuer la rédaction » : mon brouillon rouvert ici (`?draft=`).
  const requestDraft = params.get("draft");
  const query = useMessageComposer(projectId, requestTable, requestDraft);
  const h1 = useRef<HTMLHeadingElement>(null);
  // Arriver sur l'écran pose le focus sur son titre (navigation dans l'app).
  useEffect(() => h1.current?.focus(), []);
  const c = query.data;
  const back = requestTable ? `/projects/${projectId}/messages?board=${encodeURIComponent(requestTable)}` : `/projects/${projectId}/messages`;

  const refusal = query.error instanceof ApiError ? query.error : null;
  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {!valid || (!c && refusal && [403, 404].includes(refusal.status)) ? (
        <NotFound
          h1={h1}
          lien={valid ? `/projects/${projectId}/messages` : "/projects"}
          labelLink={valid ? "Voir les messages du projet" : "Voir les projets"}
          texte={
            refusal?.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas y publier de message."
              : requestDraft
                ? "Ce brouillon est introuvable : il a peut-être déjà été publié ou supprimé."
                : "Ce tableau de messages est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : c ? (
        <>
          <Header retour={back} labelBack={c.board.title} projet={c.project.name} titre={c.draft ? "Reprendre le brouillon" : "Nouveau message"} h1={h1} />
          <NewForm projetId={projectId} retour={back} composer={c} />
        </>
      ) : (
        <>
          <Header retour={back} labelBack="Messages" titre="Nouveau message" h1={h1} />
          <Loading texte="Chargement du composeur…" erreur={query.isError} retry={() => void query.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function NewForm({
  projetId: projectId,
  retour: back,
  composer,
}: {
  projetId: number;
  retour: string;
  composer: NonNullable<ReturnType<typeof useMessageComposer>["data"]>;
}) {
  const ids = useId();
  const navigate = useNavigate();
  const write = useWriteMessage(projectId);
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const dateField = useRef<HTMLInputElement>(null);
  // Un brouillon rouvert remplit le formulaire avec ce qu'il a retenu.
  const b = composer.draft;
  const [title, setTitle] = useState(b?.title ?? "");
  const [category, setCategory] = useState(b?.message_category_id ? String(b.message_category_id) : "");
  const [body, setBody] = useState(b?.body ?? "");
  const [mode, setMode] = useState<ModeNotification>(b?.notify_mode ?? "subscribers");
  const [chosen, setChosen] = useState<number[]>(b?.notify_user_ids ?? []);
  const [date, setDate] = useState(b?.publish_at ? hourDateField(b.publish_at, b.time_zone) : "");
  const [errors, setErrors] = useState<Errors>({});
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const [inProgress, setInProgress] = useState<Sending["action"] | null>(null);
  const voiceNote = useBodyNote(composer.project.hub_id, "message");
  const busy = write.isPending;

  const send = (action: Sending["action"]) => {
    if (busy) return;
    const html = editor.current?.html() ?? body;
    const empty = !textOf(html);
    const e: Errors = {};
    if (action === "publish" && !title.trim()) e.titre = missingTitle("message");
    if (action !== "publish" && empty) e.corps = missingBody("message");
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
      return setAlert("Une note vocale ne se garde pas dans un brouillon : publie le message, ou retire la note.");
    }

    setInProgress(action);
    write.mutate(
      {
        boardId: composer.board.id,
        title: title.trim(),
        body: empty ? "" : html,
        categoryId: category ? Number(category) : null,
        notify: mode,
        notifyUserIds: chosen,
        action,
        publishAt: date,
        draftId: b?.id,
        noteVocale: voiceNote.signedId,
      },
      {
        onSuccess: (r) => {
          if (action === "publish" && r.message) {
            navigate(`/projects/${projectId}/messages/${r.message.id}`, { state: { annonce: "Message publié." } });
          } else {
            navigate(back, {
              state: { annonce: action === "schedule" ? `Publication programmée pour le ${datePublication(date)}.` : "Brouillon enregistré." },
            });
          }
        },
        onError: (err) => {
          setInProgress(null);
          const defaultValue =
            action === "publish" ? "Le message n'a pas pu être publié. Ton texte est gardé." : "Le brouillon n'a pas pu être enregistré. Ton texte est gardé.";
          // Une date passée est l'erreur d'un champ : elle se dit sur lui.
          if (err instanceof ApiError && err.code === "publish_at_past") {
            setErrors({ date: serverRefusal(err, defaultValue, "message") });
            setNErrors((n) => n + 1);
            dateField.current?.focus();
            return;
          }
          if (noteRefusal(err)) return voiceNote.setRefusal(serverRefusal(err, defaultValue, "message"));
          setAlert(serverRefusal(err, defaultValue, "message"));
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
      <TitleAndCategory
        ids={ids}
        titre={title}
        setTitle={setTitle}
        categorie={category}
        setCategory={setCategory}
        categories={composer.categories}
        erreur={errors.titre}
        cle={nErrors}
        busy={busy}
        titleField={titleField}
      />
      <Body
        ids={ids}
        editor={editor}
        initial={b?.body ?? ""}
        erreur={errors.corps}
        cle={nErrors}
        onChange={setBody}
        upload={(f) => sendFile(f, { hubId: composer.project.hub_id })}
      />
      <VoiceNoteField etat={voiceNote} genre="message" publicationSingle />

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
          <button
            type="button"
            onClick={() => send("draft")}
            aria-disabled={busy || undefined}
            className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`}
          >
            {inProgress === "draft" ? "Enregistrement…" : "Enregistrer le brouillon"}
          </button>
          <Link to={back} className={subtleLinkClass}>
            Annuler
          </Link>
        </div>
        <SchedulingField
          ids={ids}
          genre="message"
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

export function EditMessage() {
  const { id, messageId } = useParams();
  const projectId = Number(id);
  const msgId = Number(messageId);
  const valid = [projectId, msgId].every((n) => Number.isInteger(n) && n > 0);
  const query = useProjectMessage(projectId, msgId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const d = query.data;
  const messagePage = `/projects/${projectId}/messages/${msgId}`;

  const notFound = !valid || (!d && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {notFound ? (
        <NotFound
          h1={h1}
          lien={valid ? `/projects/${projectId}/messages` : "/projects"}
          labelLink={valid ? "Voir les messages du projet" : "Voir les projets"}
          texte="Ce message est introuvable, ou tu n'y as pas accès."
        />
      ) : d ? (
        <>
          <Header retour={messagePage} labelBack={d.message.title} projet={d.projet.name} titre="Modifier le message" h1={h1} />
          {d.edit ? (
            <EditForm projetId={projectId} messageId={msgId} data={d} edit={d.edit} />
          ) : (
            <p className="m-0 text-encre-douce">
              {d.projet.writable ? "Seul·e l'auteur·rice du message, ou un·e admin du hub, peut le modifier." : "Tu lis ce projet sans pouvoir y écrire."}{" "}
              <Link to={messagePage} className={`font-bold text-prune underline ${focus}`}>
                Revenir au message
              </Link>
            </p>
          )}
        </>
      ) : (
        <>
          <Header retour={messagePage} labelBack="Le message" titre="Modifier le message" h1={h1} />
          <Loading texte="Chargement du message…" erreur={query.isError} retry={() => void query.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

type MessageData = NonNullable<ReturnType<typeof useProjectMessage>["data"]>;

function EditForm({
  projetId: projectId,
  messageId,
  data,
  edit,
}: {
  projetId: number;
  messageId: number;
  data: MessageData;
  edit: NonNullable<MessageData["edit"]>;
}) {
  const ids = useId();
  const navigate = useNavigate();
  const applyEdit = useEditMessage(projectId, messageId);
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  // Le formulaire part des valeurs du message tel qu'il était à l'ouverture :
  // un rechargement en arrière-plan n'écrase pas la saisie.
  const [title, setTitle] = useState(data.message.title);
  const [category, setCategory] = useState(data.message.category ? String(data.message.category.id) : "");
  const [initial] = useState(edit.body_source_html ?? "");
  const [errors, setErrors] = useState<Errors>({});
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const voiceNote = useBodyNote(data.projet.hub_id, "message");
  const busy = applyEdit.isPending;
  const messagePage = `/projects/${projectId}/messages/${messageId}`;

  const save = (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    if (!title.trim()) {
      setErrors({ titre: missingTitle("message") });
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
      {
        title: title.trim(),
        categoryId: category ? Number(category) : null,
        body: html === undefined ? undefined : emptyBody(html) ? "" : html,
        noteVocale: voiceNote.signedId,
        retirerNote: voiceNote.retirer,
      },
      {
        onSuccess: () => navigate(messagePage, { state: { annonce: "Message mis à jour." } }),
        onError: (err) =>
          noteRefusal(err) ? voiceNote.setRefusal(serverRefusal(err, "Le message n'a pas pu être enregistré. Ton texte est gardé.", "message")) : setAlert(serverRefusal(err, "Le message n'a pas pu être enregistré. Ton texte est gardé.", "message")),
      },
    );
  };

  return (
    <form noValidate onSubmit={save} className={`${cardClass} flex flex-col gap-5`}>
      <TitleAndCategory
        ids={ids}
        titre={title}
        setTitle={setTitle}
        categorie={category}
        setCategory={setCategory}
        categories={edit.categories}
        erreur={errors.titre}
        cle={nErrors}
        busy={busy}
        titleField={titleField}
      />
      {edit.body_editable ? (
        <Body ids={ids} editor={editor} initial={initial} upload={(f) => sendFile(f, { hubId: data.projet.hub_id })} />
      ) : (
        <div className="flex flex-col gap-1 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">
          <p className="m-0">Ce message porte un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : son texte reste tel quel, le titre se modifie quand même.</p>
        </div>
      )}
      <VoiceNoteField etat={voiceNote} existing={data.message.note_vocale} genre="message" />
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {busy ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={messagePage} className={subtleLinkClass}>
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
