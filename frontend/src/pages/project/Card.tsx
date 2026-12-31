import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { ItemActions } from "./ItemActions";
import { Subtasks } from "./CardSubtasks";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  cardKey,
  readDestination,
  tableKey,
  useCorrectCard,
  useMove,
  useDiscardCard,
  useCardPage,
  type CardFields,
  type CardPage,
} from "../../api/projectCardTable";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { useRefusal } from "../hub/SettingsLayout";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Failure, initialFailure } from "../../ui/Failure";
import { PeopleChoice } from "../academy/Settings";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { emptyBody } from "../messaging/rich";
import { sendFile } from "../../api/directUpload";
import { useArchiveRecording } from "../../api/recordingThread";
import { useArrivalAnnouncement } from "./arrivalAnnouncement";
import { Subscribers, Comments, richBody as richBodyClass, dateAndHour, type Target } from "./RecordingThread";
import { field as fieldClass, subtle as subtleClass, longDueDate, label as labelClass, focus, main as mainClass, refusal, secondary as secondaryClass, useFocusAfter } from "./cards";

// La page d'une carte (v1 cards/show) : titre, qui l'a ajoutée, la
// colonne (« Déplacer vers »), les assignés, l'échéance, les sous-tâches, les
// notes, puis le fil : déplacements datés, abonnés et commentaires. Chaque champ
// s'édite en place par « Modifier », sans quitter la page.

type Ctx = {
  page: CardPage;
  projetId: string;
  writable: boolean;
  hubId: number;
  announce: (t: string) => void;
  titre: React.RefObject<HTMLHeadingElement | null>;
};

export function Card() {
  const { id = "", cardId = "" } = useParams();
  const valid = [id, cardId].every((n) => /^[1-9]\d*$/.test(n));
  const query = useCardPage(valid ? id : "", valid ? cardId : "");
  const data = query.data;
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncer();
  const notFound = !valid || (!data && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  useArrivalAnnouncement(Boolean(data), title, announce);
  const set = useRef(false);
  useEffect(() => {
    if (set.current || !(data || notFound)) return;
    set.current = true;
    title.current?.focus();
  }, [data, notFound]);

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm print:hidden">
        <Link to={data ? `/projects/${id}/card-tables/${data.tableau.id}` : `/projects/${id}`} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {data ? data.tableau.title : "Projet"}
        </Link>
        {data && (
          <span className="text-encre-douce">
            {data.projet.name} ·{" "}
            <Link to={`/projects/${id}/columns/${data.colonne.id}`} className={`inline-flex min-h-11 items-center underline ${focus}`}>
              {data.colonne.name}
            </Link>
          </span>
        )}
      </nav>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {notFound ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Carte introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Cette carte est introuvable, ou tu n'y as pas accès.{" "}
            <Link to={valid ? `/projects/${id}` : "/projects"} className={`font-bold text-prune underline ${focus}`}>
              Voir le projet
            </Link>
          </p>
        </>
      ) : data ? (
        <Content key={data.carte.id} ctx={{ page: data, projetId: id, writable: data.projet.writable, hubId: data.projet.hub_id, announce, titre: title }} />
      ) : initialFailure(query) ? (
        <Failure quoi="la carte" query={query} />
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement de la carte…
        </p>
      )}
    </div>
  );
}

function Content({ ctx }: { ctx: Ctx }) {
  const { page } = ctx;
  const { carte: card } = page;
  const [text, setText] = useState("");
  const target: Target = {
    ...page,
    genre: "carte",
    recordingId: card.id,
    cles: [cardKey(ctx.projetId, card.id), tableKey(ctx.projetId, page.tableau.id)],
  };
  return (
    <>
      <article className="rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
        {card.status === "archived" && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Archivée</span>}
        <Title ctx={ctx} />
        <p className="m-0 mt-2 flex flex-wrap items-center gap-x-1.5 text-sm text-encre-douce">
          Ajoutée par
          {card.author && (
            <span aria-hidden="true">
              <Avatar name={card.author.name} size={20} />
            </span>
          )}
          <span className="font-bold text-encre">{card.author?.name ?? "quelqu'un"}</span>
          le <time dateTime={card.created_at}>{dateAndHour(card.created_at)}</time>
        </p>
        {card.done && card.completed_at && (
          <p className="m-0 mt-1 text-sm text-ton-succes">
            Terminée le <time dateTime={card.completed_at}>{dateAndHour(card.completed_at)}</time>
          </p>
        )}
        <dl className="m-0 mt-6 flex flex-col gap-5">
          <Column ctx={ctx} />
          <Assignment ctx={ctx} />
          <DueDate ctx={ctx} />
          <Notes ctx={ctx} />
        </dl>
        <Subtasks ctx={ctx} />
        <Subscribers cible={target} announce={ctx.announce} />
      </article>

      {ctx.writable && <Archive ctx={ctx} cles={target.cles} />}
      {ctx.writable && <Trash ctx={ctx} />}
      <ItemActions recordingId={card.id} hubId={ctx.hubId} announce={ctx.announce} nom="cette carte" />

      <History ctx={ctx} />
      <Comments cible={target} announce={ctx.announce} texte={text} setText={setText} />
    </>
  );
}

function LineRow({ term, children }: { term: string; children: React.ReactNode }) {
  return (
    <div className="grid gap-1 sm:grid-cols-[10rem_1fr] sm:gap-4">
      <dt className="text-sm font-bold text-encre sm:pt-2.5">{term}</dt>
      <dd className="m-0 flex min-w-0 flex-col items-start gap-2">{children}</dd>
    </div>
  );
}

// Corriger la carte par clé présente : un champ n'écrase jamais les autres.
function useSave(ctx: Ctx) {
  const correct = useCorrectCard(ctx.projetId);
  const save = (fields: CardFields, says: string, ok?: () => void, ko?: (t: string) => void) =>
    correct.mutate(
      { hubId: ctx.hubId, id: ctx.page.carte.id, fields: fields },
      {
        onSuccess: () => {
          ctx.announce(says);
          ok?.();
        },
        onError: (e) => ko?.(refusal(e, "Rien n'a été enregistré. Réessaie.")),
      },
    );
  return { enregistrer: save, inProgress: correct.isPending };
}

function Title({ ctx }: { ctx: Ctx }) {
  const { carte: card } = ctx.page;
  const [editing, setEditing] = useState(false);
  const [value, setValue] = useState(card.title);
  const [error, setError, key] = useAlertText();
  const after = useFocusAfter();
  const trigger = useRef<HTMLButtonElement>(null);
  const fieldRef = useRef<HTMLInputElement>(null);
  const { enregistrer: save, inProgress } = useSave(ctx);
  const id = useId();
  useEffect(() => {
    if (editing) fieldRef.current?.focus();
  }, [editing]);
  const close = (toTitle = false) => {
    setEditing(false);
    setError(null);
    after(() => (toTitle ? ctx.titre.current : (trigger.current ?? ctx.titre.current)));
  };

  if (editing) {
    return (
      <form
        noValidate
        onSubmit={(e) => {
          e.preventDefault();
          if (inProgress) return;
          if (!value.trim()) return setError("Le titre ne peut pas être vide.");
          save({ title: value.trim() }, "Titre enregistré.", () => close(true), setError);
        }}
        className="mt-2 flex flex-col gap-2"
      >
        <label htmlFor={id} className={labelClass}>
          Titre de la carte
        </label>
        <input
          id={id}
          ref={fieldRef}
          value={value}
          onChange={(e) => setValue(e.target.value)}
          onKeyDown={(e) => e.key === "Escape" && (e.preventDefault(), setValue(card.title), close())}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${id}-erreur` : undefined}
          className={`${fieldClass} text-lg font-bold`}
        />
        {error && (
          <p id={`${id}-erreur`} key={key} role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
        <div className="flex flex-wrap gap-2">
          <button type="submit" aria-disabled={inProgress || undefined} className={mainClass}>
            {inProgress ? "Enregistrement…" : "Enregistrer"}
          </button>
          <button type="button" onClick={() => (setValue(card.title), close())} className={secondaryClass}>
            Annuler
          </button>
        </div>
      </form>
    );
  }
  return (
    <div className="mt-2 flex flex-wrap items-start gap-x-3 gap-y-1">
      <h1 ref={ctx.titre} tabIndex={-1} className={`m-0 min-w-0 flex-[1_1_14rem] text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight [overflow-wrap:anywhere] focus:outline-none ${card.done ? "text-texte-discret line-through" : "text-encre"}`}>
        {card.title}
      </h1>
      {ctx.writable && (
        <button ref={trigger} type="button" onClick={() => (setValue(card.title), setEditing(true))} className={`${subtleClass} print:hidden`}>
          Modifier le titre
        </button>
      )}
    </div>
  );
}

function Column({ ctx }: { ctx: Ctx }) {
  const { page } = ctx;
  const [to, setTo] = useState(page.position);
  const [error, setError, key] = useAlertText();
  const move = useMove(ctx.projetId);
  const id = useId();
  useEffect(() => setTo(page.position), [page.position]);
  const label = page.destinations.find((d) => d.value === page.position)?.label ?? page.colonne.name;

  return (
    <LineRow term="Colonne">
      {ctx.writable ? (
        <form
          className="flex flex-wrap items-end gap-2"
          onSubmit={(e: FormEvent) => {
            e.preventDefault();
            if (move.isPending || to === page.position) return;
            setError(null);
            move.mutate(
              { hubId: ctx.hubId, carteId: page.carte.id, ...readDestination(to) },
              {
                onSuccess: () => ctx.announce(`Carte déplacée vers « ${page.destinations.find((d) => d.value === to)?.label ?? ""} ».`),
                onError: (er) => setError(refusal(er, "La carte n'a pas pu être déplacée. Réessaie.")),
              },
            );
          }}
        >
          <label htmlFor={id} className="sr-only">
            Déplacer vers
          </label>
          <select id={id} value={to} onChange={(e) => setTo(e.target.value)} className={`${fieldClass} w-auto`}>
            {page.destinations.map((d) => (
              <option key={d.value} value={d.value}>
                {d.label}
              </option>
            ))}
          </select>
          <button type="submit" aria-disabled={move.isPending || to === page.position || undefined} className={secondaryClass}>
            Déplacer
          </button>
          {error && (
            <p key={key} role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
              {error}
            </p>
          )}
        </form>
      ) : (
        <p className="m-0 pt-2.5 text-[15px] text-encre">{label}</p>
      )}
    </LineRow>
  );
}

function Assignment({ ctx }: { ctx: Ctx }) {
  const { carte: card, personnes: people } = ctx.page;
  const [editing, setEditing] = useState(false);
  const [chosen, setChosen] = useState<number[]>([]);
  const id = useId();
  const refusal_ = useRefusal(`${id}-erreur`);
  const after = useFocusAfter();
  const trigger = useRef<HTMLButtonElement>(null);
  const zone = useRef<HTMLDivElement>(null);
  const { enregistrer: save, inProgress } = useSave(ctx);
  // Une personne déjà assignée mais sortie du projet reste proposée : enregistrer ne la retire pas en silence.
  const offerts = [
    ...people.flatMap((p) => (p.id ? [{ id: p.id, nom: p.name }] : [])),
    ...card.assignees.filter((p) => p.id && !people.some((q) => q.id === p.id)).map((p) => ({ id: p.id!, nom: p.name })),
  ];
  useEffect(() => {
    if (editing) zone.current?.querySelector<HTMLInputElement>("input")?.focus();
  }, [editing]);
  const close = () => {
    setEditing(false);
    refusal_.set(null);
    after(() => trigger.current ?? ctx.titre.current);
  };
  return (
    <LineRow term="Assignée à">
      {card.assignees.length > 0 ? (
        <ul className="m-0 flex list-none flex-wrap gap-1.5 p-0">
          {card.assignees.map((p, i) => (
            <li key={p.id ?? i} className="inline-flex items-center gap-1.5 rounded-full bg-tuile-lavande px-2.5 py-1 text-sm text-encre">
              <span aria-hidden="true">
                <Avatar name={p.name} size={20} />
              </span>
              {p.name}
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 pt-2.5 text-[15px] text-encre-douce">Personne</p>
      )}
      {ctx.writable &&
        (editing ? (
          <div
            ref={zone}
            id={`${id}-zone`}
            role="group"
            aria-label="Personnes à assigner"
            tabIndex={-1}
            {...refusal_.mark(`${id}-zone`)}
            className="flex w-full flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/50 p-3 focus:outline-none"
          >
            <PeopleChoice titre="Assigner" textHelp="Les personnes du projet. Chacune retrouve la carte dans « Mes tâches »." proposable={offerts} chosen={chosen} onChange={setChosen} />
            {refusal_.message}
            <div className="flex flex-wrap gap-2">
              <button type="button" aria-disabled={inProgress || undefined} onClick={() => !inProgress && save({ assignee_ids: chosen }, "Assignation enregistrée.", close, (t) => refusal_.set(t, `${id}-zone`))} className={mainClass}>
                {inProgress ? "Enregistrement…" : "Enregistrer"}
              </button>
              <button type="button" onClick={close} className={secondaryClass}>
                Annuler
              </button>
            </div>
          </div>
        ) : (
          <button ref={trigger} type="button" onClick={() => (setChosen(card.assignees.flatMap((p) => (p.id ? [p.id] : []))), setEditing(true))} className={`${subtleClass} print:hidden`}>
            {card.assignees.length > 0 ? (
              <>
                Modifier{" "}<span className="sr-only">les personnes assignées</span>
              </>
            ) : (
              "Assigner des personnes"
            )}
          </button>
        ))}
    </LineRow>
  );
}

function DueDate({ ctx }: { ctx: Ctx }) {
  const { carte: card } = ctx.page;
  const [editing, setEditing] = useState(false);
  const [value, setValue] = useState(card.due_on ?? "");
  const id = useId();
  const refusal_ = useRefusal(`${id}-erreur`);
  const after = useFocusAfter();
  const trigger = useRef<HTMLButtonElement>(null);
  const fieldRef = useRef<HTMLInputElement>(null);
  const { enregistrer: save, inProgress } = useSave(ctx);
  useEffect(() => {
    if (editing) fieldRef.current?.focus();
  }, [editing]);
  const close = () => {
    setEditing(false);
    refusal_.set(null);
    after(() => trigger.current ?? ctx.titre.current);
  };
  const send = (due: string) => {
    if (inProgress) return;
    save({ due_on: due }, due ? `Échéance : ${longDueDate(due)}.` : "Échéance retirée.", close, (t) => refusal_.set(t, `${id}-champ`));
  };
  return (
    <LineRow term="Échéance">
      {!editing && <p className="m-0 pt-2.5 text-[15px] text-encre">{card.due_on ? longDueDate(card.due_on) : "Aucune"}</p>}
      {ctx.writable &&
        (editing ? (
          <form
            noValidate
            onSubmit={(e) => (e.preventDefault(), send(value))}
            onKeyDown={(e) => e.key === "Escape" && (e.preventDefault(), close())}
            className="flex flex-wrap items-end gap-2"
          >
            <label className="flex flex-col gap-1">
              <span className={labelClass}>Date d'échéance</span>
              <input id={`${id}-champ`} ref={fieldRef} type="date" {...refusal_.mark(`${id}-champ`)} value={value} onChange={(e) => setValue(e.target.value)} className={`${fieldClass} w-auto`} />
            </label>
            <button type="submit" aria-disabled={inProgress || undefined} className={mainClass}>
              Enregistrer
            </button>
            {card.due_on && (
              <button type="button" onClick={() => send("")} className={secondaryClass}>
                Retirer l'échéance
              </button>
            )}
            <button type="button" onClick={close} className={secondaryClass}>
              Annuler
            </button>
            {refusal_.message}
          </form>
        ) : (
          <button ref={trigger} type="button" onClick={() => (setValue(card.due_on ?? ""), setEditing(true))} className={`${subtleClass} print:hidden`}>
            {card.due_on ? (
              <>
                Modifier{" "}<span className="sr-only">l'échéance</span>
              </>
            ) : (
              "Poser une échéance"
            )}
          </button>
        ))}
    </LineRow>
  );
}

function Notes({ ctx }: { ctx: Ctx }) {
  const { carte: card } = ctx.page;
  const [editing, setEditing] = useState(false);
  const [error, setError, key] = useAlertText();
  const after = useFocusAfter();
  const trigger = useRef<HTMLButtonElement>(null);
  const editor = useRef<EditorHandle>(null);
  const { enregistrer: save, inProgress } = useSave(ctx);
  useEffect(() => {
    if (editing) editor.current?.focus();
  }, [editing]);
  const close = () => {
    setEditing(false);
    setError(null);
    after(() => trigger.current ?? ctx.titre.current);
  };
  return (
    <LineRow term="Notes">
      {editing ? (
        <div className="flex w-full flex-col gap-2">
          <span id="carte-notes-label" className="sr-only">
            Notes de la carte
          </span>
          <div className="w-full"><DocumentEditor
              ref={editor}
              id="carte-notes"
              label="Notes de la carte"
              labelledBy="carte-notes-label"
              placeholder="Ajouter des détails…"
              initial={card.content_source_html ?? ""}
              describedBy={error ? "carte-notes-erreur" : undefined}
              onEscape={() => (close(), true)}
              upload={(f) => sendFile(f, { hubId: ctx.hubId })}
            /></div>
          {error && (
            <p id="carte-notes-erreur" key={key} role="alert" className="m-0 text-sm font-bold text-alerte">
              {error}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={inProgress || undefined}
              onClick={() => {
                if (inProgress) return;
                if (editor.current?.inProgress()) {
                  setError("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
                  return;
                }
                const html = editor.current?.html() ?? "";
                save({ content: emptyBody(html) ? "" : html }, "Notes enregistrées.", close, setError);
              }}
              className={mainClass}
            >
              {inProgress ? "Enregistrement…" : "Enregistrer"}
            </button>
            <button type="button" onClick={close} className={secondaryClass}>
              Annuler
            </button>
          </div>
        </div>
      ) : (
        <>
          {card.content_html ? <div className={`${richBodyClass} pt-1`} dangerouslySetInnerHTML={{ __html: card.content_html }} /> : <p className="m-0 pt-2.5 text-[15px] text-encre-douce">Aucune note</p>}
          {ctx.writable &&
            (card.content_editable ? (
              <button ref={trigger} type="button" onClick={() => setEditing(true)} className={`${subtleClass} print:hidden`}>
                {card.content_html ? (
                  <>
                    Modifier{" "}<span className="sr-only">les notes</span>
                  </>
                ) : (
                  "Ajouter des notes"
                )}
              </button>
            ) : (
              <p className="m-0 text-sm text-encre-douce">Ces notes portent un élément que l'éditeur ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.</p>
            ))}
        </>
      )}
    </LineRow>
  );
}

function History({ ctx }: { ctx: Ctx }) {
  const { evenements: events } = ctx.page;
  if (events.length === 0) return null;
  const sentence = (e: (typeof events)[number]) => (e.action === "moved" && e.colonne ? `a déplacé cette carte vers « ${e.colonne} »` : e.action === "created" ? "a ajouté cette carte" : "a modifié cette carte");
  return (
    <section aria-labelledby="carte-historique" className="flex flex-col gap-2">
      <h2 id="carte-historique" className="m-0 text-lg font-bold text-encre">
        Historique
      </h2>
      <ul className="m-0 flex list-none flex-col gap-1 p-0">
        {events.map((e) => (
          <li key={e.id} className="text-sm text-encre">
            <span className="font-bold">{e.author?.name ?? "Quelqu'un"}</span> {sentence(e)} · <time dateTime={e.created_at}>{dateAndHour(e.created_at)}</time>
          </li>
        ))}
      </ul>
    </section>
  );
}

// Archiver ou restaurer la carte, comme le menu ••• de la v1. Déplacer, copier, mettre en
// avant, lien public et historique viennent de `ItemActions` (partagé).
function Archive({ ctx, cles: keys }: { ctx: Ctx; cles: Target["cles"] }) {
  const { carte: card } = ctx.page;
  const archive = card.status === "archived";
  const archiveIt = useArchiveRecording(card.id, keys);
  const [error, setError, key] = useAlertText();
  return (
    <div className="flex flex-col items-start gap-2 print:hidden">
      <button
        type="button"
        aria-disabled={archiveIt.isPending || undefined}
        onClick={() => {
          if (archiveIt.isPending) return;
          setError(null);
          archiveIt.mutate(
            { hubId: ctx.hubId, archiver: !archive },
            {
              onSuccess: () => ctx.announce(archive ? "Carte restaurée." : "Carte archivée."),
              onError: (e) => setError(refusal(e, archive ? "La carte n'a pas pu être restaurée." : "La carte n'a pas pu être archivée.")),
            },
          );
        }}
        className={subtleClass}
      >
        {archive ? "Restaurer la carte" : "Archiver la carte"}
      </button>
      {error && (
        <p key={key} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}

function Trash({ ctx }: { ctx: Ctx }) {
  const [confirm, setConfirm] = useState(false);
  const discard = useDiscardCard(ctx.projetId);
  const navigate = useNavigate();
  const trigger = useRef<HTMLButtonElement>(null);
  const after = useFocusAfter();
  const [error, setError, key] = useAlertText();
  return (
    <div className="flex flex-col items-start gap-2 print:hidden">
      {confirm ? (
        <ConfirmationOnline
          texte="Mettre cette carte à la corbeille ?"
          libelle="Mettre la carte à la corbeille"
          danger
          envoi={discard.isPending}
          onConfirm={() =>
            discard.mutate(
              { hubId: ctx.hubId, id: ctx.page.carte.id },
              {
                onSuccess: () => navigate(`/projects/${ctx.projetId}/card-tables/${ctx.page.tableau.id}`, { state: { annonce: "Carte mise à la corbeille." } }),
                onError: (e) => setError(refusal(e, "La carte n'a pas pu être mise à la corbeille.")),
              },
            )
          }
          onCancel={() => {
            setConfirm(false);
            after(() => trigger.current);
          }}
        />
      ) : (
        <button ref={trigger} type="button" onClick={() => setConfirm(true)} className={`${subtleClass} text-alerte`}>
          Mettre la carte à la corbeille
        </button>
      )}
      {error && (
        <p key={key} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}
