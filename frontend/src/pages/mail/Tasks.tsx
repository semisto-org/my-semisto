import { useId, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useCreateMailTask, useMailTaskPeople, useMailTaskSeats, type MailConversation, type MailPlace, type MailTask } from "../../api/mail";
import { FOCUS } from "../../ui/Button";
import { TextField } from "../../ui/Fields";
import { Failure, initialFailure } from "../../ui/Failure";
import { Icon } from "../../ui/Icon";
import { SearchableList } from "../../ui/SearchableList";
import { ConfirmationModal } from "../../ui/ConfirmationModal";
import { Skeleton, useToast } from "../../ui/Feedback";
import { SideDrawer } from "../../ui/Drawer";
import { AppLink } from "../academy/directory/Layout";
import { DrawerFoot, DrawerHead } from "./Drawer";
import { commentDate } from "./format";

// « Créer une tâche » from a conversation. It leads back to it, and the
// conversation shows it.

const LABEL = "text-libelle font-black text-encre";
const MINE = "mine";
const NOBODY = "";

export function NewTaskDrawer({ conversation, me, onClose, onCreated }: { conversation: MailConversation; me: number; onClose: () => void; onCreated: (task: MailTask) => void }) {
  const seats = useMailTaskSeats();
  const titleId = useId();
  const [changed, setChanged] = useState(false);
  const [leaving, setLeaving] = useState(false);
  const close = () => (changed ? setLeaving(true) : onClose());
  return (
    <SideDrawer titleId={titleId} onClose={close}>
      <div className="flex h-full flex-col">
        <DrawerHead titleId={titleId} title="Nouvelle tâche" onClose={close} />
        {initialFailure(seats) ? (
          <div className="px-4 py-5 md:px-7"><Failure quoi="les projets et les listes" query={seats} /></div>
        ) : !seats.data ? (
          <div className="px-4 py-5 md:px-7"><Skeleton lignes={5} label="Chargement" /></div>
        ) : (
          <TaskForm conversation={conversation} me={me} places={seats.data} onChanged={() => setChanged(true)} onCancel={close} onCreated={onCreated} />
        )}
      </div>
      {leaving && (
        <ConfirmationModal titre="Fermer sans créer la tâche ?" libelle="Fermer" onConfirm={onClose} onCancel={() => setLeaving(false)}>
          Ce que tu as écrit sera perdu.
        </ConfirmationModal>
      )}
    </SideDrawer>
  );
}

const GROUPS: Record<MailPlace["kind"], string | undefined> = { mine: undefined, collective: "Tâches du collectif", library: "Bibliothèque", project: "Projets" };

/** What `SearchableList` shows; `unnamed` is the place that has no name of its own. */
export const placeOptions = (seats: MailPlace[], unnamed: string) => seats.map((p) => ({ valeur: p.value, libelle: p.name ?? unnamed, groupe: GROUPS[p.kind] }));

function refusal(error: Error | null): string | null {
  if (!error) return null;
  const code = error instanceof ApiError ? error.code : null;
  if (code === "place_refused") return "Tu ne peux plus ajouter de tâche à cet endroit. Choisis-en un autre.";
  if (code === "not_a_member") return "Cette personne n'a pas accès à cet endroit. Choisis quelqu'un d'autre.";
  if (code === "impersonation_refused") return "On ne crée pas de tâche au nom de quelqu'un d'autre.";
  return "La tâche n'a pas été créée. Réessaie.";
}

function TaskForm({ conversation, me, places: seats, onChanged, onCancel, onCreated }: { conversation: MailConversation; me: number; places: MailPlace[]; onChanged: () => void; onCancel: () => void; onCreated: (task: MailTask) => void }) {
  const [title, setTitle] = useState(conversation.subject ?? "");
  const [place, setPlace] = useState(MINE);
  const [assigned, setAssigned] = useState(String(me));
  const [dueOn, setDueOn] = useState("");
  const [tried, setTried] = useState(false);
  const people = useMailTaskPeople(place);
  const create = useCreateMailTask(conversation.id);
  const toast = useToast();
  // Whoever was chosen for another place may have no access to this one.
  const given = people.data?.some((p) => String(p.id) === assigned) ? assigned : NOBODY;
  const error = refusal(create.error);

  const submit = (e: FormEvent) => {
    e.preventDefault();
    setTried(true);
    if (!title.trim() || create.isPending || (place !== MINE && !people.data)) return;
    create.mutate(
      { title, place, due_on: dueOn, assignee_id: place === MINE || given === NOBODY ? null : Number(given) },
      { onSuccess: (task) => { toast("Tâche créée", undefined, "mail"); onCreated(task); } },
    );
  };

  return (
    <form noValidate onSubmit={submit} className="flex min-h-0 flex-1 flex-col">
      <div className="flex min-h-0 flex-1 flex-col gap-4 overflow-y-auto px-4 py-5 md:px-7 md:py-6">
        <TextField label="Tâche" value={title} autoComplete="off" onChange={(e) => { setTitle(e.target.value); onChanged(); }} erreur={tried && !title.trim() ? "Écris ce qu'il y a à faire." : undefined} />
        <SearchableList etiquette="Où" visibleLabel={LABEL} compact options={placeOptions(seats, "Mes tâches")} valeur={place} onChoose={(v) => { setPlace(v); onChanged(); }} />
        {place !== MINE && (
          initialFailure(people) ? <Failure quoi="les personnes" query={people} />
          : !people.data ? <Skeleton lignes={1} label="Chargement des personnes" />
          : <SearchableList etiquette="Pour qui" visibleLabel={LABEL} compact options={[{ valeur: NOBODY, libelle: "Personne pour l'instant" }, ...people.data.map((p) => ({ valeur: String(p.id), libelle: p.name }))]} valeur={given} onChoose={(v) => { setAssigned(v); onChanged(); }} />
        )}
        <TextField label="Échéance" type="date" className="max-w-52" value={dueOn} onChange={(e) => { setDueOn(e.target.value); onChanged(); }} />
        {error && <p role="alert" className="m-0 text-secondaire font-bold text-alerte">{error}</p>}
      </div>
      <DrawerFoot label="Créer la tâche" busy={create.isPending} onCancel={onCancel} />
    </form>
  );
}

/** In the thread: the task, that opens, and whether it is done. */
export function TaskLine({ task, me }: { task: MailTask; me: number }) {
  const { title, done, url, place, at, author } = task;
  const who = author?.id === me ? "Tu as" : `${author?.short_name ?? "Quelqu'un"} a`;
  return (
    <p data-task={task.id} className="m-0 flex-none text-balance px-2 text-center text-secondaire text-texte-discret [overflow-wrap:anywhere]">
      <span aria-hidden="true" className={`mr-1.5 inline-flex align-[-3px] ${done ? "text-prune" : ""}`}><Icon name="tasks" size={15} /></span>
      {who} créé la tâche <AppLink url={url} className={`rounded font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`}>{title}</AppLink>
      {place ? ` dans ${place}` : " dans tes tâches"}, {commentDate(at)}{done && ". Elle est faite."}
    </p>
  );
}
