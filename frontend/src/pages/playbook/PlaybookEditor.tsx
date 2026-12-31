import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useAddCoauthor,
  useTrash,
  useCreateChapter,
  useCreatePage,
  useMoveChapter,
  useChapterEditing,
  usePageEditing,
  useEditChapter,
  useEditPage,
  useNewPage,
  usePlaybook,
  useRestore,
  useRemoveCoauthor,
  useDeleteChapter,
  useDeletePage,
  type ChapterEditing,
  type Member,
  type PageToWrite,
  type Direction,
  type PossibleStatus,
} from "../../api/playbook";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { sendFile } from "../../api/directUpload";
import type { EditorHandle } from "../messaging/RichEditor";
import { textOf } from "../messaging/rich";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { help as helpClass, button as buttonClass, secondaryButton as secondaryButtonClass, card as cardClass, field as fieldClass, TitleField, Body, label as labelClass, focus, subtleLink as subtleLinkClass } from "../project/editing";
import { Waiting, Frame, number, eyebrow as eyebrowClass, h1Title as h1TitleClass } from "./Playbook";

// Écrire le Playbook, d'après la v1 : créer un chapitre (playbook_chapters/new),
// le modifier avec ses co-auteurs, son rang et sa corbeille
// (playbook_chapters/edit), écrire ou modifier une page (playbook_pages/_form,
// edit) et la corbeille des admins (playbook/corbeille). Les droits sont ceux
// du serveur ; les pièces jointes d'un texte (images, vidéos liées, documents) se
// gardent et se joignent dans l'éditeur ; seul un texte avec une vidéo brute ou un
// cadre intégré reste en lecture.

const fieldErrorClass = "m-0 text-sm font-bold text-alerte";
const ADMINS = "Seuls les admins du hub gèrent les chapitres du Playbook.";

const message = (e: unknown) => (e instanceof ApiError ? (e.details as { error?: { message?: string; field?: string } }).error : undefined);

// Une alerte qui prend le focus à chaque refus (effet sur le compteur).
function Alert({ texte: text, n }: { texte: string | null; n: number }) {
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (n > 0 && text) ref.current?.focus();
  }, [n, text]);
  if (!text) return null;
  return (
    <p key={n} ref={ref} tabIndex={-1} role="alert" className="m-0 text-sm font-bold text-alerte focus:outline-none">
      {text}
    </p>
  );
}

function Header({ retour: back, labelBack, titre: title, h1, sur: on }: { retour: string; labelBack: string; titre: string; h1: React.RefObject<HTMLHeadingElement | null>; sur?: string }) {
  return (
    <>
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={back} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span> <span className="[overflow-wrap:anywhere]">{labelBack}</span>
        </Link>
      </nav>
      <header className="flex flex-col gap-1">
        {on && <p className={eyebrowClass}>{on}</p>}
        <h1 ref={h1} tabIndex={-1} className={h1TitleClass}>
          {title}
        </h1>
      </header>
    </>
  );
}

// Le texte riche : dans l'éditeur (pièces jointes comprises), ou, s'il porte un
// élément que l'éditeur ne sait pas garder, en lecture.
function RichText({ ids, editor, editable, initial, libelle: label, textHelp }: { ids: string; editor: React.RefObject<EditorHandle | null>; editable: boolean; initial: string; libelle: string; textHelp?: string }) {
  if (!editable)
    return (
      <div className="flex flex-col gap-1 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">
        <p className="m-0 font-bold text-encre">{label}</p>
        <p className="m-0">Ce texte porte un élément que l'éditeur ne sait pas garder (une vidéo brute ou un cadre intégré) : il reste tel quel.</p>
      </div>
    );
  return (
    <div className="flex flex-col gap-1">
      <Body ids={ids} editor={editor} initial={initial} libelle={label} upload={(f) => sendFile(f, { hubId: null })} />
      {textHelp && <p className={helpClass}>{textHelp}</p>}
    </div>
  );
}

const htmlOf = (editor: React.RefObject<EditorHandle | null>, initial: string) => {
  const html = editor.current?.html() ?? initial;
  return textOf(html) ? html : "";
};

// Nouveau chapitre (admins du hub)

export function PlaybookChapterNew() {
  const home = usePlaybook();
  const h1 = useRef<HTMLHeadingElement>(null);
  const ids = useId();
  const navigate = useNavigate();
  const create = useCreateChapter();
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const [title, setTitle] = useState("");
  const [titleError, setTitleError] = useState<string>();
  const [nTitle, setNTitle] = useState(0);
  const [alert, setAlert, nAlert] = useAlertText();
  useFocusToArrival(home.data ? "nouveau-chapitre" : null, h1);

  if (!home.data)
    return (
      <Frame courant="/app/playbook/chapters/new">
        <Waiting query={home} quoi="le Playbook" titre="Nouveau chapitre" notFound="Ce hub n'a pas de Playbook, ou tu n'y as pas accès." h1={h1} />
      </Frame>
    );

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    setAlert(null);
    if (!title.trim()) {
      setTitleError("Donne un titre.");
      setNTitle((n) => n + 1);
      titleField.current?.focus();
      return;
    }
    setTitleError(undefined);
    create.mutate(
      { title: title.trim(), description: htmlOf(editor, "") },
      {
        onSuccess: (r) => navigate(`/playbook/chapters/${r.playbook_chapter.id}`, { state: { annonce: r.notice } }),
        onError: (err) => setAlert(message(err)?.message ?? "Le chapitre n'a pas pu être créé. Ton texte est gardé."),
      },
    );
  };

  return (
    <Frame courant="/app/playbook/chapters/new">
      <Header retour="/playbook" labelBack="Playbook" titre="Nouveau chapitre" h1={h1} />
      {!home.data.gestion ? (
        <p className="m-0 text-encre-douce">{ADMINS}</p>
      ) : (
        <form noValidate onSubmit={send} className={`${cardClass} flex flex-col gap-5`}>
          <TitleField ids={ids} titre={title} setTitle={setTitle} erreur={titleError} cle={nTitle} busy={create.isPending} titleField={titleField} />
          <RichText ids={ids} editor={editor} editable initial="" libelle="Présentation du chapitre" />
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={create.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
              {create.isPending ? "Création…" : "Créer le chapitre"}
            </button>
            <Link to="/playbook" className={subtleLinkClass}>
              Annuler
            </Link>
          </div>
          <Alert texte={alert} n={nAlert} />
        </form>
      )}
    </Frame>
  );
}

// Modifier un chapitre (admins du hub)

export function PlaybookChapterEdit() {
  const id = number(useParams().id);
  const query = useChapterEditing(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const [announcement, announce] = useAnnouncer();
  const forbidden = !d && query.error instanceof ApiError && query.error.status === 403;
  useFocusToArrival(d ? `modifier-chapitre-${d.id}` : forbidden ? "interdit" : null, h1);
  const current = `/app/playbook/chapters/${id}`;

  if (forbidden)
    return (
      <Frame courant={current}>
        <Header retour={`/playbook/chapters/${id}`} labelBack="Le chapitre" titre="Modifier le chapitre" h1={h1} />
        <p className="m-0 text-encre-douce">{ADMINS}</p>
      </Frame>
    );
  if (!id || !d)
    return (
      <Frame courant={current}>
        <Waiting
          query={id ? query : { ...query, data: undefined, error: new ApiError(404, "not_found") }}
          quoi="le chapitre"
          titre="Chapitre introuvable"
          notFound="Ce chapitre est introuvable, ou tu n'y as pas accès."
          h1={h1}
        />
      </Frame>
    );
  return (
    <Frame courant={current}>
      <Header retour={`/playbook/chapters/${d.id}`} labelBack={d.titre} titre="Modifier le chapitre" h1={h1} />
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <ChapterForm d={d} />
      <Coauthors d={d} announce={announce} />
      <OrderAndTrash d={d} announce={announce} />
    </Frame>
  );
}

function ChapterForm({ d }: { d: ChapterEditing }) {
  const ids = useId();
  const navigate = useNavigate();
  const edit = useEditChapter(d.id);
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  // Le formulaire part du chapitre tel qu'il était à l'ouverture.
  const [title, setTitle] = useState(d.titre);
  const [initial] = useState(d.description.source_html ?? "");
  const [titleError, setTitleError] = useState<string>();
  const [nTitle, setNTitle] = useState(0);
  const [alert, setAlert, nAlert] = useAlertText();

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    if (edit.isPending) return;
    setAlert(null);
    if (!title.trim()) {
      setTitleError("Donne un titre.");
      setNTitle((n) => n + 1);
      titleField.current?.focus();
      return;
    }
    setTitleError(undefined);
    edit.mutate(
      { title: title.trim(), ...(d.description.editable ? { description: htmlOf(editor, initial) } : {}) },
      {
        onSuccess: (r) => navigate(`/playbook/chapters/${d.id}`, { state: { annonce: r.notice } }),
        onError: (err) => setAlert(message(err)?.message ?? "Le chapitre n'a pas pu être enregistré. Ton texte est gardé."),
      },
    );
  };
  return (
    <form noValidate onSubmit={send} className={`${cardClass} flex flex-col gap-5`}>
      <TitleField ids={ids} titre={title} setTitle={setTitle} erreur={titleError} cle={nTitle} busy={edit.isPending} titleField={titleField} />
      <RichText ids={ids} editor={editor} editable={d.description.editable} initial={initial} libelle="Présentation du chapitre" />
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={edit.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {edit.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={`/playbook/chapters/${d.id}`} className={subtleLinkClass}>
          Annuler
        </Link>
      </div>
      <Alert texte={alert} n={nAlert} />
    </form>
  );
}

// Les co-auteurs (v1 `playbook_chapters/edit`) : la liste, « Retirer » après
// confirmation, et l'ajout parmi l'équipe du hub. Après un geste, le focus va
// au titre de la section (la ligne retirée n'existe plus).
function Coauthors({ d, announce }: { d: ChapterEditing; announce: (t: string) => void }) {
  const ids = useId();
  const add = useAddCoauthor(d.id);
  const remove = useRemoveCoauthor(d.id);
  const [choice, setChoice] = useState("");
  const [toRemove, setToRemove] = useState<Member | null>(null);
  const [alert, setAlert, nAlert] = useAlertText();
  const title = useRef<HTMLHeadingElement>(null);
  const [after, setAfter] = useState(0);
  useEffect(() => {
    if (after > 0) title.current?.focus();
  }, [after]);
  const busy = add.isPending || remove.isPending;
  const successful = (notice: string) => {
    announce(notice);
    setAfter((n) => n + 1);
  };
  const failure = (err: unknown) => setAlert(message(err)?.message ?? "Le changement n'a pas pu être enregistré. Réessaie.");

  return (
    <section aria-labelledby={`${ids}-t`} className={`${cardClass} flex flex-col gap-3`} data-testid="playbook-coauteurs">
      <h2 ref={title} id={`${ids}-t`} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
        Co-auteurs
      </h2>
      <p className="m-0 text-sm text-encre-douce">Un co-auteur peut ajouter, modifier et supprimer les pages de ce chapitre.</p>
      {d.coauthors.length > 0 && (
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
          {d.coauthors.map((c) => (
            <li key={c.id} className="flex flex-col gap-2 py-1">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <span className="font-bold text-encre [overflow-wrap:anywhere]">{c.nom}</span>
                <button
                  type="button"
                  aria-label={`Retirer ${c.nom}`}
                  aria-expanded={toRemove?.id === c.id}
                  onClick={() => setToRemove(c)}
                  className={`inline-flex min-h-11 items-center rounded-lg px-3 text-sm text-encre-douce underline hover:text-alerte ${focus}`}
                >
                  Retirer
                </button>
              </div>
              {toRemove?.id === c.id && (
                <ConfirmationOnline
                  texte={`Retirer ${c.nom} des co-auteurs de ce chapitre ?`}
                  libelle="Retirer"
                  namedByQuestion
                  danger
                  envoi={remove.isPending}
                  onConfirm={() =>
                    remove.mutate(c.id, {
                      onSuccess: (r) => {
                        setToRemove(null);
                        setAlert(null);
                        successful(r.notice);
                      },
                      onError: (err) => {
                        setToRemove(null);
                        failure(err);
                      },
                    })
                  }
                  onCancel={() => {
                    setToRemove(null);
                    window.setTimeout(() => document.querySelector<HTMLElement>(`[aria-label="Retirer ${CSS.escape(c.nom)}"]`)?.focus());
                  }}
                />
              )}
            </li>
          ))}
        </ul>
      )}
      {d.candidates.length > 0 && (
        <form
          className="flex flex-wrap items-end gap-2"
          onSubmit={(e) => {
            e.preventDefault();
            if (busy) return;
            // « Ajouter » sans personne choisie : le dire, plutôt qu'un bouton muet.
            if (!choice) return setAlert("Choisis d'abord la personne à ajouter.");
            setAlert(null);
            add.mutate(Number(choice), {
              onSuccess: (r) => {
                setChoice("");
                successful(r.notice);
              },
              onError: failure,
            });
          }}
        >
          <div className="flex min-w-0 flex-1 flex-col gap-1">
            <label htmlFor={`${ids}-choix`} className={labelClass}>
              Ajouter un co-auteur
            </label>
            <select id={`${ids}-choix`} value={choice} onChange={(e) => setChoice(e.target.value)} className={fieldClass}>
              <option value="">Choisir une personne</option>
              {d.candidates.map((m) => (
                <option key={m.id} value={m.id}>
                  {m.nom}
                </option>
              ))}
            </select>
          </div>
          <button type="submit" aria-disabled={busy || !choice || undefined} className={secondaryButtonClass}>
            Ajouter
          </button>
        </form>
      )}
      <Alert texte={alert} n={nAlert} />
    </section>
  );
}

// Monter, descendre, supprimer le chapitre.
function OrderAndTrash({ d, announce }: { d: ChapterEditing; announce: (t: string) => void }) {
  const ids = useId();
  const navigate = useNavigate();
  const move = useMoveChapter(d.id);
  const remove = useDeleteChapter(d.id);
  const [confirm, setConfirm] = useState(false);
  const [alert, setAlert, nAlert] = useAlertText();
  const top = useRef<HTMLButtonElement>(null);
  const bottom = useRef<HTMLButtonElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const [after, setAfter] = useState<{ direction: Direction; n: number } | null>(null);
  const { position, total } = d.rang;
  useEffect(() => {
    if (!after) return;
    const wanted = after.direction === "up" ? top.current : bottom.current;
    (wanted ?? (after.direction === "up" ? bottom.current : top.current))?.focus();
  }, [after, position]);

  const shift = (direction: Direction) => {
    if (move.isPending) return;
    setAlert(null);
    move.mutate(direction, {
      onSuccess: (r) => {
        announce(`${r.notice} Position ${r.playbook_chapter_edit.rang.position} sur ${r.playbook_chapter_edit.rang.total}.`);
        setAfter((a) => ({ direction: direction, n: (a?.n ?? 0) + 1 }));
      },
      onError: (err) => setAlert(message(err)?.message ?? "L'ordre n'a pas pu être enregistré. Réessaie."),
    });
  };

  return (
    <section aria-labelledby={`${ids}-t`} className="flex flex-col gap-3 border-t border-encre/10 pt-5">
      <h2 id={`${ids}-t`} className="m-0 text-lg font-black text-encre">
        Place dans le Playbook
      </h2>
      <p className="m-0 text-sm text-encre-douce">
        Chapitre {position} sur {total}.
      </p>
      {total > 1 && (
        <p className="m-0 flex flex-wrap gap-2">
          {position > 1 && (
            <button ref={top} type="button" onClick={() => shift("up")} aria-disabled={move.isPending || undefined} className={secondaryButtonClass}>
              Monter
            </button>
          )}
          {position < total && (
            <button ref={bottom} type="button" onClick={() => shift("down")} aria-disabled={move.isPending || undefined} className={secondaryButtonClass}>
              Descendre
            </button>
          )}
        </p>
      )}
      <div className="flex flex-col gap-2">
        <div>
          <button
            ref={trigger}
            type="button"
            aria-expanded={confirm}
            onClick={() => setConfirm(true)}
            className={`${buttonClass} bg-white text-alerte ring-2 ring-inset ring-alerte`}
          >
            Supprimer le chapitre
          </button>
        </div>
        {confirm && (
          <ConfirmationOnline
            texte="Supprimer ce chapitre et ses pages ? Un admin pourra le récupérer depuis la corbeille du Playbook."
            libelle="Supprimer le chapitre"
            namedByQuestion
            danger
            envoi={remove.isPending}
            onConfirm={() =>
              remove.mutate(undefined, {
                onSuccess: (r) => navigate(r.lien.replace(/^\/app/, ""), { state: { annonce: r.notice } }),
                onError: (err) => {
                  setConfirm(false);
                  setAlert(message(err)?.message ?? "Le chapitre n'a pas pu être supprimé.");
                },
              })
            }
            onCancel={() => {
              setConfirm(false);
              window.setTimeout(() => trigger.current?.focus());
            }}
          />
        )}
      </div>
      <Alert texte={alert} n={nAlert} />
    </section>
  );
}

// Une page : nouvelle (admins et co-auteurs du chapitre) ou à modifier

export function PlaybookPageNew() {
  const chapterId = number(useParams().id);
  const query = useNewPage(chapterId);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const create = useCreatePage(chapterId);
  useFocusToArrival(d ? `nouvelle-page-${chapterId}` : null, h1);
  const current = `/app/playbook/chapters/${chapterId}`;
  if (!chapterId || !d)
    return (
      <Frame courant={current}>
        <Waiting
          query={chapterId ? query : { ...query, data: undefined, error: new ApiError(404, "not_found") }}
          quoi="le formulaire"
          titre="Écriture impossible"
          notFound="Ce chapitre est introuvable, ou tu n'y écris pas : un admin du hub peut te nommer co-auteur."
          h1={h1}
        />
      </Frame>
    );
  return (
    <Frame courant={current}>
      <Header retour={`/playbook/chapters/${d.chapitre.id}`} labelBack={d.chapitre.titre} titre="Nouvelle page" h1={h1} sur={d.chapitre.titre} />
      <PageForm
        departure={{ title: "", status: "draft", key_page: false, review_on: null, author_ids: d.authors }}
        corps={{ editable: true, source_html: "" }}
        statuses={d.statuses}
        membres={d.membres}
        cancel={`/playbook/chapters/${d.chapitre.id}`}
        envoi={create.isPending}
        send_out={(p, done) => create.mutate(p, done)}
      />
    </Frame>
  );
}

export function PlaybookPageEdit() {
  const id = number(useParams().id);
  const query = usePageEditing(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const edit = useEditPage(id);
  const forbidden = !d && query.error instanceof ApiError && query.error.status === 403;
  useFocusToArrival(d ? `modifier-page-${d.id}` : forbidden ? "interdit" : null, h1);
  const current = `/app/playbook/pages/${id}`;
  if (forbidden)
    return (
      <Frame courant={current}>
        <Header retour={`/playbook/pages/${id}`} labelBack="La page" titre="Modifier la page" h1={h1} />
        <p className="m-0 text-encre-douce">Seuls les admins du hub et les co-auteurs du chapitre modifient ses pages.</p>
      </Frame>
    );
  if (!id || !d)
    return (
      <Frame courant={current}>
        <Waiting
          query={id ? query : { ...query, data: undefined, error: new ApiError(404, "not_found") }}
          quoi="la page"
          titre="Page introuvable"
          notFound="Cette page est introuvable, ou tu n'y as pas accès."
          h1={h1}
        />
      </Frame>
    );
  return (
    <Frame courant={current}>
      <Header retour={`/playbook/pages/${d.id}`} labelBack={d.titre} titre="Modifier la page" h1={h1} sur={d.chapitre.titre} />
      <PageForm
        departure={{ title: d.titre, status: d.statut, key_page: d.page_key, review_on: d.reviewed_on, author_ids: d.authors }}
        corps={d.corps}
        statuses={d.statuses}
        membres={d.membres}
        cancel={`/playbook/pages/${d.id}`}
        envoi={edit.isPending}
        send_out={(p, done) => edit.mutate(p, done)}
      />
      <DeletePage id={d.id} />
    </Frame>
  );
}

type Done = { onSuccess: (r: { lien: string; notice: string }) => void; onError: (e: unknown) => void };

// Le formulaire de la v1 (`playbook_pages/_form`) : titre, contenu, puis les
// réglages (statut, date de révision, auteurs, page clé).
function PageForm({
  departure: departure,
  corps: body,
  statuses: statuses,
  membres: members,
  cancel,
  envoi: sending,
  send_out: send,
}: {
  departure: PageToWrite;
  corps: { editable: boolean; source_html: string | null };
  statuses: PossibleStatus[];
  membres: Member[];
  cancel: string;
  envoi: boolean;
  send_out: (p: PageToWrite, done: Done) => void;
}) {
  const ids = useId();
  const navigate = useNavigate();
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const dateField = useRef<HTMLInputElement>(null);
  const [title, setTitle] = useState(departure.title);
  const [initial] = useState(body.source_html ?? "");
  const [status, setStatus] = useState(departure.status);
  const [key, setKey] = useState(departure.key_page);
  const [revision, setRevision] = useState(departure.review_on ?? "");
  const [authors, setAuthors] = useState<number[]>(departure.author_ids);
  const [errors, setErrors] = useState<{ titre?: string; date?: string }>({});
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlertText();

  const refuse = (field: "titre" | "date", text: string) => {
    setErrors({ [field]: text });
    setNErrors((n) => n + 1);
    (field === "titre" ? titleField : dateField).current?.focus();
  };

  const submit = (e: React.FormEvent) => {
    e.preventDefault();
    if (sending) return;
    setAlert(null);
    if (!title.trim()) return refuse("titre", "Donne un titre.");
    setErrors({});
    send(
      {
        title: title.trim(),
        ...(body.editable ? { body: htmlOf(editor, initial) } : {}),
        status: status,
        key_page: key,
        review_on: revision || null,
        author_ids: authors,
      },
      {
        onSuccess: (r) => navigate(r.lien.replace(/^\/app/, ""), { state: { annonce: r.notice } }),
        onError: (err) => {
          const refusal = message(err);
          if (refusal?.field === "title") return refuse("titre", refusal.message ?? "Donne un titre.");
          if (refusal?.field === "review_on") return refuse("date", refusal.message ?? "Donne une date valide.");
          setAlert(refusal?.message ?? "La page n'a pas pu être enregistrée. Ton texte est gardé.");
        },
      },
    );
  };

  const toggle = (id: number) => setAuthors((a) => (a.includes(id) ? a.filter((x) => x !== id) : [...a, id]));

  return (
    <form noValidate onSubmit={submit} className={`${cardClass} flex flex-col gap-5`} data-testid="playbook-page-form">
      <TitleField ids={ids} titre={title} setTitle={setTitle} erreur={errors.titre} cle={nErrors} busy={sending} titleField={titleField} />
      <RichText
        ids={ids}
        editor={editor}
        editable={body.editable}
        initial={initial}
        libelle="Contenu"
        textHelp="Un lien YouTube ou Vimeo seul sur sa ligne devient la vidéo. Une image ou un document se joint avec le bouton « Joindre un fichier » de la barre d'outils."
      />

      <fieldset className="m-0 flex flex-col gap-4 rounded-xl border border-encre/10 p-4">
        <legend className="px-1 text-sm font-black text-encre">Réglages de la page</legend>
        <div className="grid gap-4 md:grid-cols-2">
          <Field ids={ids} nom="statut" libelle="Statut" textHelp="Seule une page publiée est visible par toute l'équipe.">
            {(props) => (
              <select {...props} value={status} onChange={(e) => setStatus(e.target.value as PageToWrite["status"])} className={fieldClass}>
                {statuses.map((s) => (
                  <option key={s.cle} value={s.cle}>
                    {s.libelle}
                  </option>
                ))}
              </select>
            )}
          </Field>
          <Field ids={ids} nom="revision" libelle="Date de révision" textHelp="À cette date, les auteurs reçoivent un rappel pour relire la page." erreur={errors.date} cle={nErrors}>
            {(props) => <input {...props} ref={dateField} type="date" value={revision} onChange={(e) => setRevision(e.target.value)} className={fieldClass} />}
          </Field>
        </div>
        <fieldset className="m-0 flex flex-col gap-1 border-0 p-0">
          <legend className={`${labelClass} mb-1 p-0`}>Auteurs</legend>
          <p id={`${ids}-auteurs-aide`} className={helpClass}>
            Montrés en tête de la page et abonnés à son fil. Sans choix, c'est toi.
          </p>
          <div className="grid max-h-56 gap-1 overflow-y-auto rounded-lg border border-encre/10 p-2 sm:grid-cols-2" data-testid="playbook-choix-auteurs">
            {members.map((m) => (
              <label key={m.id} className="flex min-h-11 items-center gap-2 rounded px-1.5 text-sm text-encre hover:bg-survol-liste">
                <input type="checkbox" checked={authors.includes(m.id)} onChange={() => toggle(m.id)} className="h-5 w-5 flex-none accent-prune" />
                <span className="[overflow-wrap:anywhere]">{m.nom}</span>
              </label>
            ))}
          </div>
        </fieldset>
        <label className="flex min-h-11 items-start gap-2 text-[15px] text-encre">
          <input type="checkbox" checked={key} onChange={(e) => setKey(e.target.checked)} aria-describedby={`${ids}-cle-aide`} className="mt-1 h-5 w-5 flex-none accent-prune" />
          <span className="flex flex-col">
            <span className="font-bold">Page clé</span>
            <span id={`${ids}-cle-aide`} className="text-xs text-texte-discret">
              Chacun est invité à confirmer « J'ai lu ».
            </span>
          </span>
        </label>
      </fieldset>

      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {sending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={cancel} className={subtleLinkClass}>
          Annuler
        </Link>
      </div>
      <Alert texte={alert} n={nAlert} />
    </form>
  );
}

type FieldProps = { id: string; "aria-describedby": string; "aria-invalid"?: true };

function Field({ ids, nom: name, libelle: label, textHelp, erreur: error, cle: key = 0, children }: { ids: string; nom: string; libelle: string; textHelp: string; erreur?: string; cle?: number; children: (p: FieldProps) => ReactNode }) {
  const id = `${ids}-${name}`;
  return (
    <div className="flex flex-col gap-1">
      <label htmlFor={id} className={labelClass}>
        {label}
      </label>
      {children({ id, "aria-describedby": error ? `${id}-aide ${id}-erreur` : `${id}-aide`, ...(error ? { "aria-invalid": true as const } : {}) })}
      <p id={`${id}-aide`} className={helpClass}>
        {textHelp}
      </p>
      {error && (
        <p key={key} id={`${id}-erreur`} role="alert" className={fieldErrorClass}>
          {error}
        </p>
      )}
    </div>
  );
}

function DeletePage({ id }: { id: number }) {
  const navigate = useNavigate();
  const remove = useDeletePage(id);
  const [confirm, setConfirm] = useState(false);
  const [alert, setAlert, nAlert] = useAlertText();
  const trigger = useRef<HTMLButtonElement>(null);
  return (
    <section className="flex flex-col gap-2 border-t border-encre/10 pt-5">
      <div>
        <button
          ref={trigger}
          type="button"
          aria-expanded={confirm}
          onClick={() => setConfirm(true)}
          className={`${buttonClass} bg-white text-alerte ring-2 ring-inset ring-alerte`}
          data-testid="playbook-supprimer-page"
        >
          Supprimer la page
        </button>
      </div>
      <p className={helpClass}>Une page supprimée part à la corbeille du Playbook, où les admins peuvent toujours la récupérer.</p>
      {confirm && (
        <ConfirmationOnline
          texte="Supprimer cette page ? Un admin pourra la récupérer depuis la corbeille du Playbook."
          libelle="Supprimer la page"
          namedByQuestion
          danger
          envoi={remove.isPending}
          onConfirm={() =>
            remove.mutate(undefined, {
              onSuccess: (r) => navigate(r.lien.replace(/^\/app/, ""), { state: { annonce: r.notice } }),
              onError: (err) => {
                setConfirm(false);
                setAlert(message(err)?.message ?? "La page n'a pas pu être supprimée.");
              },
            })
          }
          onCancel={() => {
            setConfirm(false);
            window.setTimeout(() => trigger.current?.focus());
          }}
        />
      )}
      <Alert texte={alert} n={nAlert} />
    </section>
  );
}

// La corbeille du Playbook (admins du hub) : rien n'y est jamais purgé.

export function PlaybookTrash() {
  const query = useTrash();
  const restore = useRestore();
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const [announcement, announce] = useAnnouncer();
  const [alert, setAlert, nAlert] = useAlertText();
  const [after, setAfter] = useState(0);
  const list = useRef<HTMLUListElement>(null);
  const forbidden = !d && query.error instanceof ApiError && query.error.status === 403;
  useFocusToArrival(d ? "corbeille" : forbidden ? "interdit" : null, h1);
  // L'élément restauré quitte la liste : le focus va au premier « Restaurer »
  // qui reste, ou au titre quand la corbeille est vide.
  useEffect(() => {
    if (after === 0) return;
    (list.current?.querySelector<HTMLElement>("button") ?? h1.current)?.focus();
  }, [after, d?.elements.length]);

  if (!d && !forbidden)
    return (
      <Frame courant="/app/playbook/trash">
        <Waiting query={query} quoi="la corbeille" titre="Corbeille du Playbook" notFound="Ce hub n'a pas de Playbook, ou tu n'y as pas accès." h1={h1} />
      </Frame>
    );
  return (
    <Frame courant="/app/playbook/trash">
      <Header retour="/playbook" labelBack="Playbook" titre="Corbeille du Playbook" h1={h1} />
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {!d ? (
        <p className="m-0 text-encre-douce">Seuls les admins du hub lisent la corbeille du Playbook.</p>
      ) : (
        <>
          <p className="m-0 max-w-[65ch] text-encre-douce">{d.intro}</p>
          {d.elements.length === 0 ? (
            <p className="m-0 text-texte-discret">{d.vide}</p>
          ) : (
            <ul ref={list} className="m-0 flex list-none flex-col divide-y divide-encre/10 rounded-xl border border-encre/10 bg-white p-0" data-testid="playbook-corbeille">
              {d.elements.map((e) => (
                <li key={e.id} className="flex flex-wrap items-center justify-between gap-3 px-4 py-3">
                  <div className="min-w-0">
                    <p className="m-0 font-bold text-encre [overflow-wrap:anywhere]">{e.titre}</p>
                    <p className="m-0 text-sm text-texte-discret">
                      {[e.genre, e.chapitre, e.deleted_on].filter(Boolean).join(" · ")}
                    </p>
                  </div>
                  <button
                    type="button"
                    aria-label={`Restaurer « ${e.titre} »`}
                    aria-disabled={restore.isPending || undefined}
                    onClick={() => {
                      if (restore.isPending) return;
                      setAlert(null);
                      restore.mutate(e.id, {
                        onSuccess: (r) => {
                          announce(r.notice);
                          setAfter((n) => n + 1);
                        },
                        onError: (err) => setAlert(message(err)?.message ?? "La restauration n'a pas pu se faire. Réessaie."),
                      });
                    }}
                    className={secondaryButtonClass}
                  >
                    Restaurer
                  </button>
                </li>
              ))}
            </ul>
          )}
          <Alert texte={alert} n={nAlert} />
        </>
      )}
    </Frame>
  );
}
