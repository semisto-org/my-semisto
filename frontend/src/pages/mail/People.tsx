import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import {
  useAddContactEmail, useCreateMailContact, useMailContactDraft, useMailCorrespondent,
  type MailContactDraft, type MailContactFields, type MailConversation, type MailCorrespondent, type MailStatus,
} from "../../api/mail";
import { shortRange } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { Button, FOCUS } from "../../ui/Button";
import { TextField } from "../../ui/Fields";
import { Failure, initialFailure } from "../../ui/Failure";
import { ConfirmationModal } from "../../ui/ConfirmationModal";
import { euros } from "../../ui/HoursRatio";
import { Skeleton, useToast } from "../../ui/Feedback";
import { SideDrawer } from "../../ui/Drawer";
import { AppLink } from "../academy/directory/Layout";
import { MailboxPill } from "./ConversationList";
import { DrawerFoot, DrawerHead } from "./Drawer";
import { shortDate, subjectOf } from "./format";
import { pathOf } from "./paths";

// Who writes to us: what we know of them, and their card when they have none.

/** The sender of an email: `messageId` is where their signature is read. */
export type Sender = { email: string; name: string; messageId: number };

const LINK = `font-bold text-prune underline underline-offset-2 hover:text-encre rounded ${FOCUS}`;
const ROW = "-mx-2.5 flex min-h-11 items-center gap-3 rounded-[10px] px-2.5 py-2 text-encre no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune";

/** « Qui m'écrit ». */
export function CorrespondentDrawer({ sender, conversationId, onCreate, onClose }: { sender: Sender; conversationId: number; onCreate: () => void; onClose: () => void }) {
  const request = useMailCorrespondent(sender.email, conversationId);
  const person = request.data;
  const contact = person?.contact;
  const titleId = useId();
  const name = contact?.name ?? sender.name;
  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      <div className="flex min-h-full flex-col">
        <DrawerHead titleId={titleId} title={name} avatar={name} onClose={onClose}>
          {name !== sender.email && <p className="m-0 mt-0.5 text-courant text-texte-discret [overflow-wrap:anywhere]">{sender.email}</p>}
        </DrawerHead>
        <div className="flex flex-col gap-7 px-4 py-5 md:px-7 md:py-6">
          {initialFailure(request) ? <Failure what="ce que nous savons de cette personne" query={request} /> : !person ? <Skeleton rows={6} label="Chargement" /> : <Known person={person} email={sender.email} onCreate={onCreate} onLeave={onClose} />}
        </div>
      </div>
    </SideDrawer>
  );
}

function Known({ person, email, onCreate, onLeave }: { person: MailCorrespondent; email: string; onCreate: () => void; onLeave: () => void }) {
  const { contact, registrations, projects, exchanges } = person;
  const others = contact?.emails.filter((e) => e.toLowerCase() !== email.toLowerCase()) ?? [];
  const facts: [string, ReactNode][] = contact
    ? ([
        [others.length > 1 ? "Autres adresses" : "Autre adresse", others.length > 0 && others.join(", ")],
        ["Téléphone", contact.phone && <a href={`tel:${contact.phone.replace(/[^\d+]/g, "")}`} className={LINK}>{contact.phone}</a>],
        [contact.organisation ? "Personnes" : "Organisation", contact.related.length > 0 && contact.related.map((r, i) => <span key={r.id}>{i > 0 && ", "}<Link to={`/contacts/${r.id}`} className={LINK}>{r.name}</Link></span>)],
        ["Localité", contact.place],
        ["Étiquettes", contact.tags.length > 0 && contact.tags.join(", ")],
      ] satisfies [string, ReactNode][]).filter(([, value]) => value)
    : [];
  return (
    <>
      {contact && (
        <section aria-label="Sa fiche">
          {facts.length > 0 && (
            <dl className="m-0 mb-1 md:mb-4 grid grid-cols-[auto_minmax(0,1fr)] gap-x-5 gap-y-2 text-courant">
              {facts.map(([term, value]) => (
                <div key={term} className="contents">
                  <dt className="text-texte-discret">{term}</dt>
                  <dd className="m-0 text-encre [overflow-wrap:anywhere]">{value}</dd>
                </div>
              ))}
            </dl>
          )}
          <Link to={`/contacts/${contact.id}`} className={`${LINK} inline-flex min-h-11 items-center text-courant md:min-h-0`}>Ouvrir sa fiche</Link>
        </section>
      )}
      {person.can_create && (
        <section aria-label="Sa fiche" className="flex flex-wrap items-center gap-3 rounded-carte bg-tuile-lavande px-4 py-3.5">
          <p className="m-0 min-w-0 flex-1 basis-40 text-courant text-encre">Pas encore dans nos contacts.</p>
          <Button className="max-md:h-11" onClick={onCreate}>Créer le contact</Button>
        </section>
      )}
      {registrations && registrations.length > 0 && (
        <Block title="Ses inscriptions">
          {registrations.map((r) => (
            <li key={r.id}>
              <AppLink url={r.url} className={ROW}>
                <span className="min-w-0 flex-1">
                  <span className="block text-courant font-bold [overflow-wrap:anywhere]">{r.name}</span>
                  <span className="block text-secondaire text-texte-discret">{[shortRange(r.from, r.to), r.status].filter(Boolean).join(" · ")}</span>
                </span>
                {!!r.due_cents && r.due_cents > 0 && <span className="flex-none text-secondaire font-bold text-ton-attention">Reste {euros(r.due_cents)}</span>}
              </AppLink>
            </li>
          ))}
        </Block>
      )}
      {projects && projects.length > 0 && (
        <Block title="Ses équipes et activités">
          {projects.map((p) => <li key={p.id}><Link to={`/projects/${p.id}`} className={`${ROW} text-courant font-bold`}>{p.name}</Link></li>)}
        </Block>
      )}
      {exchanges.total > 0 ? (
        <Block title={exchanges.total > 1 ? `Ses ${exchanges.total} autres conversations` : "Son autre conversation"}>
          {exchanges.latest.map((c) => <li key={c.id}><Exchange conversation={c} onOpen={onLeave} /></li>)}
          {exchanges.total > exchanges.latest.length && (
            <li><Link to={pathOf({ kind: "search", query: email })} onClick={onLeave} className={`${LINK} mt-1 inline-flex min-h-11 items-center text-courant md:min-h-9`}>Voir toutes ses conversations</Link></li>
          )}
        </Block>
      ) : (
        <p className="m-0 text-courant text-texte-discret">Aucune autre conversation avec cette adresse.</p>
      )}
    </>
  );
}

function Block({ title, children }: { title: string; children: ReactNode }) {
  const id = useId();
  return (
    <section aria-labelledby={id}>
      <h3 id={id} className="m-0 mb-1.5 text-corps font-black text-encre">{title}</h3>
      <ul className="m-0 flex list-none flex-col p-0">{children}</ul>
    </section>
  );
}

const STATUS: Record<MailStatus, string> = { to_handle: "À traiter", waiting: "En attente", done: "Traité" };

function Exchange({ conversation: c, onOpen }: { conversation: MailConversation; onOpen: () => void }) {
  return (
    <Link to={pathOf({ kind: "mine" }, "to_handle", c.id)} onClick={onOpen} className={ROW}>
      <span className="min-w-0 flex-1">
        <span className="block truncate text-courant font-bold">{subjectOf(c.subject)}</span>
        <span className="mt-1 flex items-center gap-2 text-secondaire text-texte-discret">
          <MailboxPill mailbox={c.mailbox} />
          <span className="truncate">{[STATUS[c.status], c.assignee?.short_name].filter(Boolean).join(" · ")}</span>
        </span>
      </span>
      <span className="flex-none self-start pt-0.5 text-secondaire text-texte-discret">{shortDate(c.at)}</span>
    </Link>
  );
}

const EMPTY: MailContactFields = { first_name: "", last_name: "", email: "", organisation: "", phone: "", city: "" };

/** « Nouveau contact », filled with what the email says of its author. */
export function NewContactDrawer({ sender, onClose }: { sender: Sender; onClose: () => void }) {
  const request = useMailContactDraft(sender.messageId);
  const titleId = useId();
  const [changed, setChanged] = useState(false);
  const [leaving, setLeaving] = useState(false);
  const close = () => (changed ? setLeaving(true) : onClose());
  return (
    <SideDrawer titleId={titleId} onClose={close}>
      <div className="flex h-full flex-col">
        <DrawerHead titleId={titleId} title="Nouveau contact" onClose={close} />
        {initialFailure(request) ? (
          <div className="px-4 py-5 md:px-7"><Failure what="la signature de cet email" query={request} /></div>
        ) : !request.data ? (
          <div className="px-4 py-5 md:px-7"><Skeleton rows={6} label="Lecture de la signature" /></div>
        ) : (
          <ContactForm key={sender.messageId} draft={request.data} onChanged={() => setChanged(true)} onCancel={close} onSaved={onClose} />
        )}
      </div>
      {leaving && (
        <ConfirmationModal title="Fermer sans enregistrer ?" label="Fermer sans enregistrer" onConfirm={onClose} onCancel={() => setLeaving(false)}>
          Ce que tu as corrigé sera perdu.
        </ConfirmationModal>
      )}
    </SideDrawer>
  );
}

const refusal = (error: Error | null, otherwise: string) =>
  error instanceof ApiError && error.code === "email_taken" ? "Cette adresse est déjà sur une autre fiche." : error instanceof ApiError && error.status === 422 ? "Vérifie les champs, puis réessaie." : otherwise;

function ContactForm({ draft, onChanged, onCancel, onSaved }: { draft: MailContactDraft; onChanged: () => void; onCancel: () => void; onSaved: () => void }) {
  const [fields, setFields] = useState<MailContactFields>(() => {
    const { likely: _, ...read } = draft;
    return Object.fromEntries(Object.entries({ ...EMPTY, ...read }).map(([k, v]) => [k, v ?? ""])) as MailContactFields;
  });
  const [tried, setTried] = useState(false);
  const create = useCreateMailContact();
  const add = useAddContactEmail();
  const toast = useToast();
  const failure = useRef<HTMLParagraphElement>(null);
  const nameless = !fields.first_name.trim() && !fields.last_name.trim() && !fields.organisation.trim();
  const badEmail = !/^\S+@\S+\.\S+$/.test(fields.email.trim());
  const error = create.isError ? refusal(create.error, "Le contact n'a pas été créé. Réessaie.") : add.isError ? refusal(add.error, "L'adresse n'a pas été ajoutée. Réessaie.") : null;
  const busy = create.isPending || add.isPending;
  useEffect(() => { if (error) failure.current?.scrollIntoView?.({ block: "nearest" }); }, [error]);

  const field = (name: keyof MailContactFields) => ({
    value: fields[name],
    autoComplete: "off",
    onChange: (e: { target: { value: string } }) => { setFields({ ...fields, [name]: e.target.value }); onChanged(); },
  });
  const submit = (e: FormEvent) => {
    e.preventDefault();
    setTried(true);
    if (nameless || badEmail || busy) return;
    add.reset();
    create.mutate(fields, { onSuccess: (contact) => { toast(`${contact.name} est dans les contacts`, undefined, "mail"); onSaved(); } });
  };
  const join = (id: number) => {
    create.reset();
    add.mutate({ id, email: draft.email ?? "" }, { onSuccess: (contact) => { toast(`Adresse ajoutée à la fiche de ${contact.name}`, undefined, "mail"); onSaved(); } });
  };

  return (
    <form noValidate onSubmit={submit} className="flex min-h-0 flex-1 flex-col">
      <div className="min-h-0 flex-1 overflow-y-auto px-4 py-5 md:px-7 md:py-6">
        {draft.likely.length > 0 && (
          <section aria-label="C'est peut-être la même personne" className="mb-5 rounded-[18px] bg-tuile-ble px-4 py-3.5 md:px-[18px]">
            <h3 className="m-0 text-corps font-black text-encre">C'est peut-être la même personne</h3>
            <ul className="m-0 mt-2 flex list-none flex-col gap-3 p-0">
              {draft.likely.map((c) => (
                <li key={c.id} className="flex flex-wrap items-center gap-x-3 gap-y-2">
                  <Avatar name={c.name} size={36} outline={false} />
                  <span className="min-w-0 flex-1 basis-40">
                    <Link to={`/contacts/${c.id}`} className={`block text-corps font-bold leading-tight text-encre no-underline hover:underline rounded ${FOCUS}`}>{c.name}</Link>
                    <span className="block text-secondaire text-encre-douce [overflow-wrap:anywhere]">{c.email ?? "Sans adresse e-mail"}</span>
                  </span>
                  <Button className="max-md:h-11 max-md:w-full" aria-disabled={busy || undefined} onClick={() => !busy && join(c.id)}>Ajouter l'adresse à sa fiche</Button>
                </li>
              ))}
            </ul>
          </section>
        )}
        <p className="m-0 mb-5 text-courant leading-relaxed text-texte-discret">{draft.likely.length > 0 ? "Sinon, crée sa fiche. Elle" : "La fiche"} est remplie avec l'email et sa signature, vérifie avant d'enregistrer.</p>
        <div className="grid grid-cols-2 gap-x-4 gap-y-4">
          <TextField label="Prénom" {...field("first_name")} />
          <TextField label="Nom" {...field("last_name")} />
          <TextField label="Adresse e-mail" type="email" className="col-span-2" {...field("email")} error={tried && badEmail ? "Vérifie l'adresse." : undefined} />
          <TextField label="Organisation" className="col-span-2" placeholder="Facultatif" {...field("organisation")} error={tried && nameless ? "Donne au moins un nom ou une organisation." : undefined} />
          <TextField label="Téléphone" type="tel" placeholder="Facultatif" {...field("phone")} />
          <TextField label="Localité" placeholder="Facultatif" {...field("city")} />
        </div>
        {error && <p ref={failure} role="alert" className="m-0 mt-4 text-secondaire font-bold text-alerte">{error}</p>}
      </div>
      <DrawerFoot label="Créer le contact" busy={busy} waiting={create.isPending} onCancel={onCancel} />
    </form>
  );
}
