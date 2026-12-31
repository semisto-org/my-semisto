import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../api/client";
import { sendFile } from "../api/directUpload";
import { useCheckReminder, useEditReminder, useReminder, useDeleteReminder, type Reminder, type DetailedReminder } from "../api/myTasks";
import { gapInDays, dueDate } from "../lib/dates";
import { openGuardMessage } from "../lib/v1";
import { Button, classesButton } from "../ui/Button";
import { CLASSES_FIELD as CLASSES_FIELD_CLASS } from "../ui/Fields";
import { ConfirmationModal } from "../ui/ConfirmationModal";
import { SideDrawer } from "../ui/Drawer";
import { emptyBody } from "./messaging/rich";
import { DocumentEditor, type EditorHandle } from "./messaging/RichEditor";
import { RowActions } from "./MyTasksActions";

// Les rappels de « Mes tâches » (Weekly Academy, 2026-12-16) : « on ne peut pas
// les ouvrir ni leur ajouter un détail », « presque comme des post-it ».
//   • En haut de « Ma journée » et de « Toutes », une rangée de post-it : le titre,
//     le début des détails, l'échéance ; la case les coche, un clic les ouvre.
//   • Ouvert, un rappel est un tiroir : titre, échéance et détails (éditeur riche,
//     fichiers compris), puis ses gestes : fait, ranger dans un projet, supprimer.

// Au-delà, la rangée se replie : les tâches restent visibles sans défiler.
const VISIBLE = 6;

export function PostReminderIts({
  reminders: reminders,
  date,
  hubName,
  onOpen,
  onNew,
  announce,
}: {
  reminders: Reminder[];
  date: string;
  hubName: (id: number | null) => string | null;
  onOpen: (r: Reminder) => void;
  onNew: () => void;
  announce: (m: string) => void;
}) {
  const [all, setAll] = useState(false);
  const shown = all ? reminders : reminders.slice(0, VISIBLE);
  const hidden = reminders.length - shown.length;

  return (
    <section aria-label="Mes rappels" className="flex flex-col gap-3" data-testid="post-its">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <h2 className="m-0 flex items-baseline gap-2 text-h2 font-black leading-normal text-encre">
          Mes rappels
          {reminders.length > 0 && <span className="text-courant font-semibold text-texte-discret tabular-nums">{reminders.length}</span>}
        </h2>
        <button
          type="button"
          onClick={onNew}
          className="ml-auto inline-flex min-h-11 items-center gap-1.5 rounded-lg border-[1.5px] border-dashed border-prune/45 bg-transparent px-3.5 text-sm font-semibold text-prune hover:border-prune hover:bg-prune/5 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
          data-testid="post-it-nouveau"
        >
          <svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
            <path d="M12 5v14M5 12h14" />
          </svg>
          Nouveau rappel
        </button>
      </div>
      {reminders.length === 0 ? (
        <p className="m-0 rounded-xl bg-planche px-5 py-4 text-sm text-encre-douce">Ce que tu ne veux pas oublier, rien que pour toi.</p>
      ) : (
        // Une planche de pense-bêtes carrés ; sur téléphone, ils défilent de côté
        // et les tâches restent à portée de pouce.
        <ul
          className="m-0 flex list-none snap-x snap-mandatory gap-3.5 overflow-x-auto rounded-xl bg-planche p-4 sm:grid sm:snap-none sm:grid-cols-[repeat(auto-fill,minmax(11rem,1fr))] sm:gap-5 sm:overflow-visible sm:p-5 lg:grid-cols-[repeat(auto-fill,minmax(11rem,13rem))]"
          data-testid="post-its-liste"
        >
          {shown.map((r) => (
            <PostIt key={r.id} r={r} date={date} hub={hubName(r.hub_id)} onOpen={() => onOpen(r)} announce={announce} />
          ))}
        </ul>
      )}
      {(hidden > 0 || all) && reminders.length > VISIBLE && (
        <button type="button" onClick={() => setAll((x) => !x)} className="min-h-11 self-start text-sm font-bold text-prune hover:underline" data-testid="post-its-tous">
          {all ? "Replier mes rappels" : `Voir mes ${hidden} autres rappels`}
        </button>
      )}
    </section>
  );
}

// Tous sur le jaune canari des vrais Post-it (Michael, 2026-12-16) ; le retard
// se lit sur la date, en rouge.
const CALENDAR = (
  <svg aria-hidden="true" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" className="flex-none">
    <rect x="3" y="4" width="18" height="18" rx="2" />
    <path d="M16 2v4M8 2v4M3 10h18" />
  </svg>
);

function PostIt({ r, date, hub, onOpen, announce }: { r: Reminder; date: string; hub: string | null; onOpen: () => void; announce: (m: string) => void }) {
  const check = useCheckReminder();
  const gap = r.due_on && date ? gapInDays(r.due_on, date) : null;
  const overdue = gap !== null && gap < 0;
  const checkmark = check.isPending || check.isSuccess;

  return (
    <li
      className={`group relative flex aspect-square w-40 flex-none snap-start flex-col gap-2 rounded-[2px] px-3.5 pb-3 pt-[1.875rem] shadow-pense-bete transition-[opacity,box-shadow,transform] before:absolute before:inset-x-0 before:top-0 before:h-[1.125rem] before:bg-black/5 before:content-[''] hover:-translate-y-0.5 hover:shadow-pense-bete-leve sm:w-auto bg-post-it ${checkmark ? "opacity-60" : ""}`}
      data-testid="post-it"
    >
      <div className="flex items-start gap-2.5">
        <button
          type="button"
          data-tick
          onClick={() => {
            if (check.isPending) return;
            check.mutate({ id: r.id, hubId: r.hub_id, fait: true }, { onSuccess: () => announce(`« ${r.title} » est fait.`) });
          }}
          aria-label={`Marquer « ${r.title} » comme fait`}
          className="relative z-10 -m-2.5 flex h-11 w-11 flex-none items-center justify-center"
        >
          <span aria-hidden="true" className={`h-5 w-5 rounded-md border-2 ${checkmark ? "border-prune bg-prune" : "border-encre/45 bg-white/70"}`} />
        </button>
        <button
          type="button"
          onClick={onOpen}
          className={`min-w-0 flex-1 text-left text-[0.9375rem] font-semibold leading-snug sm:text-base text-encre [overflow-wrap:anywhere] after:absolute after:inset-0 after:rounded-[2px] after:content-[''] group-hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-offset-2 focus-visible:after:outline-prune ${checkmark ? "line-through" : ""}`}
          data-testid="post-it-titre"
        >
          {r.title}
        </button>
      </div>
      {r.notes_excerpt && (
        <p className="m-0 line-clamp-2 text-sm leading-snug text-encre/75 [overflow-wrap:anywhere]" data-testid="post-it-details">
          {r.notes_excerpt}
        </p>
      )}
      {check.isError && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          Ça n'a pas marché. Réessaie.
        </p>
      )}
      {(r.due_on || hub || r.saved_message_id) && (
        <p className="m-0 mt-auto flex flex-wrap items-center gap-x-2 gap-y-1 text-sm">
          {r.due_on && date && (
            <span className={`inline-flex items-center gap-1.5 font-semibold ${overdue ? "text-alerte" : "text-encre"}`}>
              {CALENDAR}
              {overdue && <span className="sr-only">En retard : </span>}
              {dueDate(r.due_on, date)}
            </span>
          )}
          {r.saved_message_id && (
            <a href={openGuardMessage(r.saved_message_id)} className="relative z-10 inline-flex min-h-11 items-center font-bold text-prune hover:underline" data-testid="my-reminder-message">
              Voir le message
            </a>
          )}
          {hub && <span className="rounded-full bg-white/60 px-2 py-px text-pastille font-bold text-encre-douce">{hub}</span>}
        </p>
      )}
    </li>
  );
}

// Le tiroir d'un rappel. Tout s'enregistre d'un coup (« Enregistrer ») ; fermer
// avec des changements demande d'abord s'il faut les laisser.
export function ReminderPanel({ reminder, onClose, announce }: { reminder: Reminder; onClose: () => void; announce: (m: string) => void }) {
  const titleId = useId();
  const page = useReminder(reminder.id, reminder.hub_id);
  const [leave, setLeave] = useState(false);
  const sale = useRef(false);
  const close = () => (sale.current ? setLeave(true) : onClose());

  return (
    <SideDrawer titleId={titleId} onClose={close}>
      <article className="flex min-h-full flex-col gap-5 p-6" data-testid="panneau-rappel">
        <header className="flex items-center gap-3">
          <div className="flex min-w-0 flex-1 flex-col gap-2">
            <span className="self-start rounded-full bg-tuile-ble px-2.5 py-0.5 text-xs font-bold text-ton-attention">Rappel</span>
            {/* Le titre se modifie dans le champ juste dessous : le nom du tiroir reste pour les lecteurs d'écran. */}
            <h2 id={titleId} className="sr-only">
              {page.data?.title ?? reminder.title}
            </h2>
          </div>
          <button type="button" onClick={close} className={`${classesButton("secondary")} max-md:h-11`} data-testid="panneau-fermer">
            Fermer
          </button>
        </header>
        {page.isPending ? (
          <p role="status" className="m-0 text-texte-discret">
            Chargement du rappel…
          </p>
        ) : page.isError ? (
          <p role="alert" className="m-0 text-encre">
            Ce rappel est introuvable. Il a peut-être été supprimé ou rangé dans un projet.
          </p>
        ) : (
          <Form r={page.data} hubId={reminder.hub_id} announce={announce} onClose={onClose} onSale={(x) => (sale.current = x)} />
        )}
      </article>
      {leave && (
        <ConfirmationModal
          titre="Fermer sans enregistrer ?"
          libelle="Fermer sans enregistrer"
          onConfirm={() => {
            setLeave(false);
            onClose();
          }}
          onCancel={() => setLeave(false)}
          testId="rappel-quitter"
        >
          Tes changements sur ce rappel seront perdus.
        </ConfirmationModal>
      )}
    </SideDrawer>
  );
}

function Form({
  r,
  hubId,
  announce,
  onClose,
  onSale,
}: {
  r: DetailedReminder;
  hubId: number;
  announce: (m: string) => void;
  onClose: () => void;
  onSale: (sale: boolean) => void;
}) {
  const base = useId();
  const edit = useEditReminder();
  const remove = useDeleteReminder();
  const check = useCheckReminder();
  const editor = useRef<EditorHandle>(null);
  const [title, setTitle] = useState(r.title);
  const [due, setDue] = useState(r.due_on ?? "");
  const [touchedNotes, setTouchedNotes] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const [confirm, setConfirm] = useState(false);
  const [file, setFile] = useState(false);
  const [saved, setSaved] = useState(false);

  const sale = title !== r.title || due !== (r.due_on ?? "") || touchedNotes;
  useEffect(() => {
    onSale(sale);
    if (sale) setSaved(false);
  }, [sale, onSale]);

  const refuse = (m: string) => {
    setError(m);
    setNError((n) => n + 1);
  };

  const save = (e: FormEvent) => {
    e.preventDefault();
    if (edit.isPending) return;
    if (!title.trim()) return refuse("Le rappel a besoin d'un titre.");
    if (editor.current?.inProgress()) return refuse("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    setError(null);
    const html = editor.current?.html() ?? "";
    edit.mutate(
      { id: r.id, hubId, title: title.trim(), due_on: due || null, ...(touchedNotes ? { notes: emptyBody(html) ? "" : html } : {}) },
      {
        onSuccess: (fresh) => {
          setTitle(fresh?.title ?? title.trim());
          setTouchedNotes(false);
          setSaved(true);
          announce("Rappel enregistré.");
        },
        onError: (x) => refuse(x instanceof ApiError && x.status === 422 ? "Un fichier joint n'a pas pu être gardé. Retire-le et réessaie." : "Le rappel n'a pas été enregistré. Réessaie dans un instant."),
      },
    );
  };

  return (
    <>
      <form noValidate onSubmit={save} className="flex flex-col gap-4" aria-label="Modifier le rappel">
        <div className="-mx-3 -mt-2 flex flex-col">
          <label htmlFor={`${base}-titre`} className="sr-only">
            Titre
          </label>
          <textarea
            id={`${base}-titre`}
            value={title}
            rows={1}
            maxLength={500}
            onChange={(e) => setTitle(e.target.value.replace(/\n/g, " "))}
            onKeyDown={(e) => {
              if (e.key === "Enter") e.preventDefault();
            }}
            className="min-h-11 [field-sizing:content] resize-none rounded-lg border border-transparent bg-transparent px-3 py-1.5 text-h2 font-black leading-snug text-encre [overflow-wrap:anywhere] hover:border-encre/15 focus-visible:border-filet-champ focus-visible:bg-white focus-visible:outline-2 focus-visible:outline-prune aria-[invalid=true]:border-alerte"
            aria-invalid={error && !title.trim() ? true : undefined}
            data-testid="rappel-titre"
          />
        </div>
        <div className="flex flex-col gap-1 sm:max-w-xs">
          <label htmlFor={`${base}-due`} className="text-sm font-bold text-encre-douce">
            Échéance (facultative)
          </label>
          <input id={`${base}-due`} type="date" value={due} onChange={(e) => setDue(e.target.value)} className={CLASSES_FIELD_CLASS} data-testid="rappel-echeance" />
        </div>
        <div className="flex flex-col gap-1">
          <span id={`${base}-details`} className="text-sm font-bold text-encre-douce">
            Détails
          </span>
          <DocumentEditor
            ref={editor}
            id={`${base}-notes`}
            label="Détails du rappel"
            labelledBy={`${base}-details`}
            placeholder="Ajouter des détails, un lien, un fichier…"
            initial={r.notes_source_html ?? ""}
            onChange={() => setTouchedNotes(true)}
            upload={(f) => sendFile(f, { hubId })}
          />
        </div>
        {error && (
          <p key={nError} role="alert" className="m-0 text-sm font-semibold text-alerte">
            {error}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <Button type="submit" variant="primary" aria-disabled={edit.isPending || undefined} data-testid="rappel-enregistrer">
            {edit.isPending ? "Enregistrement…" : "Enregistrer"}
          </Button>
          {saved && !sale && (
            <p role="status" className="m-0 text-sm font-semibold text-ton-succes">
              Enregistré
            </p>
          )}
        </div>
      </form>

      <footer className="mt-auto flex flex-col gap-3 border-t border-encre/10 pt-4">
        {file ? (
          <RowActions
            id={`${base}-ranger`}
            cible={{ kind: "rappel", id: r.id, hubId, titre: r.title }}
            announce={announce}
            afterDisappearance={onClose}
            rendreFocus={() => setFile(false)}
            directMove
          />
        ) : (
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={check.isPending || undefined}
              onClick={() => {
                if (check.isPending) return;
                check.mutate(
                  { id: r.id, hubId, fait: !r.completed },
                  {
                    onSuccess: () => {
                      announce(r.completed ? `« ${r.title} » est rouvert.` : `« ${r.title} » est fait.`);
                      onClose();
                    },
                  },
                );
              }}
              className={classesButton("secondary")}
              data-testid="rappel-fait"
            >
              {r.completed ? "Rouvrir" : "Marquer comme fait"}
            </button>
            {!r.completed && (
              <button type="button" onClick={() => setFile(true)} className={classesButton("secondary")} data-testid="rappel-ranger">
                Ranger dans un projet
              </button>
            )}
            <button type="button" onClick={() => setConfirm(true)} className={`${classesButton("danger")} sm:ml-auto`} data-testid="rappel-supprimer">
              Supprimer
            </button>
          </div>
        )}
        {r.saved_message_id && (
          <a href={openGuardMessage(r.saved_message_id)} className="self-start text-sm font-bold text-prune hover:underline">
            Voir le message d'origine
          </a>
        )}
        {(check.isError || remove.isError) && (
          <p role="alert" className="m-0 text-sm font-semibold text-alerte">
            Ça n'a pas marché. Réessaie dans un instant.
          </p>
        )}
      </footer>

      {confirm && (
        <ConfirmationModal
          titre="Supprimer ce rappel ?"
          libelle="Supprimer"
          danger
          envoi={remove.isPending}
          onConfirm={() =>
            remove.mutate(
              { id: r.id, hubId },
              {
                onSuccess: () => {
                  setConfirm(false);
                  announce(`« ${r.title} » est supprimé.`);
                  onClose();
                },
                onError: () => setConfirm(false),
              },
            )
          }
          onCancel={() => setConfirm(false)}
          testId="rappel-supprimer-confirmation"
        >
          « {r.title} » et ses détails disparaîtront. Ça ne se défait pas.
        </ConfirmationModal>
      )}
    </>
  );
}
