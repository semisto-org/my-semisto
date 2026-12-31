import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { commentAnchor, linkToAComment, useReachComment } from "../../lib/reachComment";
import { Link, useLocation, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { crmRecordKey, useCommentContactCrm, useCrmRecord, useRemoveEmailContact, useDeleteContactCrm, type CrmContactRecord } from "../../api/contacts";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Icon } from "../../ui/Icon";
import { ConfirmationModal } from "../../ui/ConfirmationModal";
import { OrganisationLogo } from "../../ui/OrganisationLogo";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/directory/Layout";
import { Activity, dateAndHour, History } from "../academy/contacts/Record";
import { Access } from "./Access";
import { ContactBookmark } from "./ContactBookmark";
import { LogoButton } from "./LogoDrawer";
import { RelationshipTab } from "./Relationship";
import { useRelationship } from "../../api/contactRelationship";
import { ContactBookedAccess, ArianeContacts, useContactLens } from "./Shared";

// v2 (C2) : la fiche d'un contact, d'après l'écran v1 `/contacto/contacts/:id`
// (`contacts/_detail`), en page à onglets (?tab=) : la Fiche (coordonnées,
// étiquettes, organisations ou personnes liées, notes), l'Academy (pour qui a
// aussi cette lentille), les Commentaires, l'Activité et, pour une personne,
// l'Accès (C4, admins du hub : `Access.tsx`). En tête :
// Modifier, Fusionner (v2, la fiche présélectionnée) et Supprimer (confirmé dans la page).

type Tab = "relationship" | "details" | "academy" | "comments" | "activity" | "access";

const sectionTitleClass = "m-0 text-sm font-semibold uppercase tracking-wide text-texte-discret";
const textLinkClass = `inline-flex min-h-11 items-center text-prune underline underline-offset-2 ${focus}`;

export function RecordView() {
  const id = Number(useParams().id);
  const lens = useContactLens();
  const query = useCrmRecord(id, lens === true);
  const location = useLocation();
  const title = useRef<HTMLHeadingElement>(null);
  // Arrivée depuis la création ou la modification : le focus va au titre, une fois.
  const [arrival] = useState(() => (location.state as { message?: string } | null)?.message ?? "");
  const focusSet = useRef(false);
  const d = query.data;
  useEffect(() => {
    if (!arrival || !d || focusSet.current) return;
    focusSet.current = true;
    title.current?.focus();
  }, [arrival, d]);

  const refuse = lens === false || (query.error instanceof ApiError && query.error.status === 403);
  const notFound = !Number.isInteger(id) || id <= 0 || (query.error instanceof ApiError && query.error.status === 404);

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <ArianeContacts courant={d?.contact.nom ?? "Contact"} />
      {refuse ? (
        <ContactBookedAccess />
      ) : notFound ? (
        <div role="alert" className={`${cardClass} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Contact introuvable</h2>
          <p className="mb-0 mt-2 text-encre-douce">Ce contact n'existe pas, ou plus, dans ce hub.</p>
        </div>
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la fiche…
        </p>
      ) : query.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger la fiche.</p>
          <button type="button" onClick={() => void query.refetch()} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <Content d={d} titre={title} />
      ) : null}
    </div>
  );
}

function Content({ d, titre: title }: { d: CrmContactRecord; titre: React.RefObject<HTMLHeadingElement | null> }) {
  const c = d.contact;
  const [params] = useSearchParams();
  const { hash } = useLocation();
  const relation = useRelationship(c.id);
  const tabs: { cle: Tab; libelle: string }[] = [
    { cle: "relationship", libelle: "Relation" },
    { cle: "details", libelle: "Fiche" },
    ...(d.academy ? [{ cle: "academy" as const, libelle: "Academy" }] : []),
    ...(d.commentable
      ? [
          { cle: "comments" as const, libelle: "Commentaires" },
          { cle: "activity" as const, libelle: "Activité" },
        ]
      : []),
    ...(d.access_tab ? [{ cle: "access" as const, libelle: "Accès" }] : []),
  ];
  // Un lien vers un commentaire (`#comment-<id>`) ouvre l'onglet qui les montre,
  // même sans `?tab=comments`.
  const request = params.get("tab") ?? (linkToAComment(hash) ? "comments" : null);
  const active: Tab = tabs.find((o) => o.cle === request)?.cle ?? "relationship";
  const role = relation.data?.organisations[0];

  return (
    <>
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex min-w-0 items-center gap-4">
          {c.organisation ? (
            <LogoButton c={c} />
          ) : (
            <span aria-hidden="true" className="flex h-14 w-14 flex-none items-center justify-center rounded-2xl bg-encre text-lg font-bold text-white">
              {c.initiales}
            </span>
          )}
          <div className="min-w-0">
            <p className="m-0 text-xs font-semibold uppercase tracking-[0.13em] text-texte-discret">{c.organisation ? "Organisation" : "Personne"}</p>
            <h1
              ref={title}
              tabIndex={-1}
              className="m-0 text-[clamp(1.8rem,6vw,2.6rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none"
            >
              {c.nom}
            </h1>
            {role && (
              <p className="m-0 mt-1 text-encre-douce [overflow-wrap:anywhere]">
                {role.role ? `${role.role}, ` : ""}
                <AppLink url={role.url} className="text-encre-douce underline underline-offset-2 hover:text-encre">
                  {role.name}
                </AppLink>
              </p>
            )}
          </div>
        </div>
        <Actions d={d} />
      </header>

      <nav aria-label="Sections de la fiche" className="-mx-1 overflow-x-auto px-1">
        <ul className="m-0 flex list-none gap-1 border-b border-encre/10 p-0 pb-1">
          {tabs.map((o) => (
            <li key={o.cle} className="flex-none">
              <Link
                to={o.cle === "relationship" ? "?" : `?tab=${o.cle}`}
                replace
                aria-current={o.cle === active ? "true" : undefined}
                data-testid={`onglet-${o.cle}`}
                className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  o.cle === active ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {o.libelle}
              </Link>
            </li>
          ))}
        </ul>
      </nav>

      {active === "relationship" && <RelationshipTab d={d} />}
      {active === "details" && <Identity d={d} />}
      {active === "academy" && d.academy && <History h={d.academy} />}
      {active === "comments" && <Comments d={d} />}
      {active === "activity" &&
        (d.activite.length > 0 ? <Activity activite={d.activite} /> : <p className="m-0 text-encre-douce">Aucune activité pour l'instant.</p>)}
      {active === "access" && d.access_tab && <Access id={c.id} />}
    </>
  );
}

// Modifier, Fusionner, Supprimer (`contacts/_detail`, lentille Contacto).
function Actions({ d }: { d: CrmContactRecord }) {
  const remove = useDeleteContactCrm(d.contact.id);
  const navigate = useNavigate();
  const [confirm, setConfirm] = useState(false);
  const [errorText, setError] = useState<{ texte: string; n: number } | null>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (errorText) alert.current?.focus();
  }, [errorText]);

  return (
    <div className="flex flex-col items-end gap-2">
      <div className="flex flex-wrap items-center gap-2">
        <ContactBookmark path={`/my/contacts/${d.contact.id}`} queryKey={crmRecordKey(d.contact.id)} bookmarked={d.bookmarked} />
        <AppLink url={`/app/contacts/requests?${new URLSearchParams({ new: "1", contact: String(d.contact.id), name: d.contact.nom })}`} className={`${buttonClass} border border-encre/20 text-encre`} data-testid="nouvelle-demande">
          <Icon name="flag" size={15} />
          Nouvelle demande
        </AppLink>
        <AppLink url={d.liens.modifier} className={`${buttonClass} border border-encre/20 text-encre`}>
          Modifier
        </AppLink>
        <AppLink url={d.liens.fusion} className={`${buttonClass} border border-encre/20 text-encre`}>
          Fusionner
        </AppLink>
        <button
          ref={trigger}
          type="button"
          aria-expanded={confirm}
          onClick={() => setConfirm((o) => !o)}
          className={`${buttonClass} border border-encre/20 text-encre`}
          data-testid="supprimer"
        >
          Supprimer
        </button>
      </div>
      {confirm && (
        <ConfirmationOnline
          texte={`Supprimer la fiche de ${d.contact.nom} ? Ses étiquettes, liens et commentaires disparaissent avec elle. C'est définitif.`}
          libelle="Supprimer la fiche"
          danger
          envoi={remove.isPending}
          testId="confirmer-suppression"
          onCancel={() => {
            setConfirm(false);
            trigger.current?.focus();
          }}
          onConfirm={() =>
            remove.mutate(undefined, {
              onSuccess: (r) => navigate("/contacts", { state: { message: r.message } }),
              onError: (error) => {
                // A 403: deleting needs the Contacts access in this hub, retrying will not help.
                const forbidden = error instanceof ApiError && error.status === 403;
                const text = forbidden
                  ? "Supprimer une fiche demande l'accès aux Contacts dans ce hub. Demande-le à un·e admin du hub."
                  : "La fiche n'a pas pu être supprimée. Réessaie.";
                setError((a) => ({ texte: text, n: (a?.n ?? 0) + 1 }));
              },
            })
          }
        />
      )}
      {errorText && (
        <p key={errorText.n} ref={alert} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-encre focus:outline-none">
          {errorText.texte}
        </p>
      )}
    </div>
  );
}

function Field({ term, children, testId }: { term: string; children: ReactNode; testId?: string }) {
  return (
    <div data-testid={testId} className="min-w-0">
      <dt className="text-texte-discret">{term}</dt>
      <dd className="m-0 [overflow-wrap:anywhere]">{children}</dd>
    </div>
  );
}

// « https://www.exemple.org/fr/ » reads « exemple.org/fr ».
export const siteName = (url: string) => url.replace(/^https?:\/\/(www\.)?/i, "").replace(/\/$/, "");

export function Coordinates({ c, column = false }: { c: CrmContactRecord["contact"]; column?: boolean }) {
  const fields = c.email || c.autres_emails.length > 0 || c.telephone || c.tva || c.site || c.linkedin || c.region || c.derniere_visite || c.stage || c.membership_declined;
  if (!fields) return <p className="m-0 text-sm text-texte-discret">Aucune coordonnée.</p>;
  return (
    <dl className={`m-0 grid grid-cols-1 gap-x-6 gap-y-2 text-sm ${column ? "" : "sm:grid-cols-2"}`}>
      {c.email && (
        <Field term="E-mail">
          <a href={`mailto:${c.email}`} className={`${textLinkClass} break-all`}>
            {c.email}
          </a>
        </Field>
      )}
      {c.autres_emails.length > 0 && (
        <Field term={c.autres_emails.length > 1 ? "Autres adresses" : "Autre adresse"}>
          <OtherEmails contactId={c.id} emails={c.autres_emails} />
        </Field>
      )}
      {c.telephone && (
        <Field term="Téléphone">
          <a href={`tel:${c.telephone.replace(/[^\d+]/g, "")}`} className={textLinkClass}>
            {c.telephone}
          </a>
        </Field>
      )}
      {c.tva && (
        <Field term="N° de TVA">
          <span className="font-mono">{c.tva}</span>
        </Field>
      )}
      {c.site && (
        <Field term="Site web">
          <a href={c.site} target="_blank" rel="noopener noreferrer" className={`${textLinkClass} break-all`}>
            {siteName(c.site)}
          </a>
        </Field>
      )}
      {c.linkedin && (
        <Field term="LinkedIn">
          <a href={c.linkedin} target="_blank" rel="noopener noreferrer" className={`${textLinkClass} break-all`}>
            {c.linkedin}
          </a>
        </Field>
      )}
      {c.region && <Field term="Région">{c.region}</Field>}
      {c.derniere_visite && (
        <Field term="Dernière connexion à My Semisto" testId="derniere-visite">
          {c.derniere_visite.le ? <time dateTime={c.derniere_visite.le}>{c.derniere_visite.libelle}</time> : c.derniere_visite.libelle}
        </Field>
      )}
      {c.stage && <Field term="Stage">{c.stage}</Field>}
      {c.membership_declined && <Field term="Adhésion ASBL">{c.membership_declined}</Field>}
    </dl>
  );
}

function OtherEmails({ contactId, emails }: { contactId: number; emails: CrmContactRecord["contact"]["autres_emails"] }) {
  const [chosen, setChosen] = useState<{ id: number; email: string } | null>(null);
  const remove = useRemoveEmailContact(contactId);
  const close = () => { setChosen(null); remove.reset(); };
  return (
    <>
      <ul className="m-0 flex list-none flex-col p-0">
        {emails.map((e) => (
          <li key={e.id} className="flex items-center gap-1">
            <a href={`mailto:${e.email}`} className={`${textLinkClass} min-w-0 break-all`}>{e.email}</a>
            <button type="button" aria-label={`Retirer ${e.email}`} title="Retirer" onClick={() => setChosen(e)} className="-my-2.5 inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:text-encre focus-visible:outline-2 focus-visible:outline-prune md:-my-1 md:h-7 md:w-7">
              <Icon name="close" size={14} />
            </button>
          </li>
        ))}
      </ul>
      {chosen && (
        <ConfirmationModal titre="Retirer cette adresse ?" libelle={remove.isPending ? "Un instant…" : "Retirer"} envoi={remove.isPending} onCancel={close} onConfirm={() => remove.mutate(chosen.id, { onSuccess: close })}>
          {remove.isError ? <span role="alert">L'adresse n'a pas été retirée. Réessaie.</span> : `Les emails de ${chosen.email} ne seront plus reliés à cette fiche.`}
        </ConfirmationModal>
      )}
    </>
  );
}

export function Labels({ noms: names }: { noms: string[] }) {
  if (names.length === 0) return null;
  return (
    <ul aria-label="Étiquettes" className="m-0 flex list-none flex-wrap gap-1.5 p-0">
      {names.map((e) => (
        <li key={e} className="rounded-full bg-tuile-lavande px-2.5 py-0.5 text-xs text-encre">
          {e}
        </li>
      ))}
    </ul>
  );
}

// `organisations`: the links are a person's organisations, shown with their logo.
export function Linked({ liees: linked, titleId, organisations = false }: { liees: CrmContactRecord["contact"]["liees"]; titleId: string; organisations?: boolean }) {
  if (linked.contacts.length === 0) return null;
  return (
    <section aria-labelledby={titleId}>
      <h2 id={titleId} className={sectionTitleClass}>
        {linked.titre}
      </h2>
      <ul className="m-0 mt-1 list-none p-0 text-sm">
        {linked.contacts.map((l) => (
          <li key={l.id}>
            <AppLink url={l.url} className={`${textLinkClass} gap-2.5`}>
              {organisations && <OrganisationLogo name={l.nom} src={l.logo_url} size={32} />}
              {l.nom}
            </AppLink>
          </li>
        ))}
      </ul>
    </section>
  );
}

function Identity({ d }: { d: CrmContactRecord }) {
  const c = d.contact;
  return (
    <article className={`${cardClass} flex flex-col gap-4 p-5 sm:p-6`} aria-label="Coordonnées">
      <Coordinates c={c} />
      <Labels noms={c.labels} />
      <Linked liees={c.liees} titleId="t-liees" organisations={!c.organisation} />
      {c.notes_html && (
        <section aria-labelledby="t-notes" className="text-sm">
          <h2 id="t-notes" className={sectionTitleClass}>
            Notes
          </h2>
          <div className="prose-sm mt-1 max-w-none [overflow-wrap:anywhere]" dangerouslySetInnerHTML={{ __html: c.notes_html }} />
        </section>
      )}
    </article>
  );
}

// Le fil de la fiche (v1 : `Recording#comment!`, éditeur riche), le
// commentaire publié prend le focus une fois la fiche relue.
function Comments({ d }: { d: CrmContactRecord }) {
  const comment = useCommentContactCrm(d.contact.id);
  const editor = useRef<EditorHandle>(null);
  // Keyed on a counter: the same alert twice in a row is a new node, read again.
  const [error, setError] = useState<{ text: string; count: number } | null>(null);
  const showError = (text: string) => setError((previous) => ({ text, count: (previous?.count ?? 0) + 1 }));
  const [announcement, setAnnouncement] = useState("");
  const [focusLast, setFocusLast] = useState(false);
  const list = useRef<HTMLOListElement>(null);
  useReachComment(d.commentaires);

  useEffect(() => {
    if (!focusLast) return;
    const last = list.current?.querySelector<HTMLElement>("li:last-child");
    if (!last) return;
    last.focus();
    setFocusLast(false);
  }, [focusLast, d.commentaires.length]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (comment.isPending) return;
    const html = editor.current?.html() ?? "";
    if (!html.replace(/<[^>]*>/g, "").trim()) {
      showError("Écris ton commentaire avant de le publier.");
      editor.current?.focus();
      return;
    }
    setError(null);
    comment.mutate(html, {
      onSuccess: (r) => {
        editor.current?.empty();
        // Le même message deux fois de suite se relit (espace insécable alterné).
        setAnnouncement((a) => (a === r.message ? `${r.message}\u00a0` : r.message));
        setFocusLast(true);
      },
      onError: () => {
        showError("Le commentaire n'a pas pu être publié. Ton texte est gardé.");
        editor.current?.focus();
      },
    });
  };

  return (
    <section aria-labelledby="t-commentaires" className="flex flex-col gap-3">
      <h2 id="t-commentaires" className={sectionTitleClass}>
        Commentaires
      </h2>
      {d.commentaires.length === 0 ? (
        <p className="m-0 text-encre-douce">Aucun commentaire.</p>
      ) : (
        <ol ref={list} className="m-0 flex list-none flex-col gap-3 p-0">
          {d.commentaires.map((c) => {
            const author = c.author?.nom ?? "Quelqu'un";
            return (
              <li key={c.id} id={commentAnchor(c.id)} tabIndex={-1} className={`flex gap-3 rounded-xl border border-encre/10 bg-white p-4 ${focus}`}>
                <span aria-hidden="true" className="flex-none">
                  <Avatar name={author} size={32} />
                </span>
                <div className="min-w-0 flex-1">
                  <p className="m-0 text-xs text-texte-discret [overflow-wrap:anywhere]">
                    <span className="font-bold text-encre">{author}</span> · <time dateTime={c.created_on}>{dateAndHour(c.created_on)}</time>
                  </p>
                  {c.body_html && <div className="prose mt-1 max-w-none [overflow-wrap:anywhere]" dangerouslySetInnerHTML={{ __html: c.body_html }} />}
                </div>
              </li>
            );
          })}
        </ol>
      )}

      <form onSubmit={send} className="flex max-w-2xl flex-col gap-2" noValidate>
        <span id="nouveau-commentaire-libelle" className="text-sm font-bold text-encre">
          Ajouter un commentaire
        </span>
        <DocumentEditor
          ref={editor}
          id="nouveau-commentaire"
          label="Ajouter un commentaire"
          labelledBy="nouveau-commentaire-libelle"
          describedBy={error ? "erreur-commentaire" : undefined}
          initial=""
        />
        {error && (
          <p key={error.count} id="erreur-commentaire" role="alert" className="m-0 text-sm font-bold text-alerte">
            {error.text}
          </p>
        )}
        <div>
          <button type="submit" aria-disabled={comment.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {comment.isPending ? "Publication…" : "Commenter"}
          </button>
        </div>
        <p role="status" className="sr-only">
          {announcement}
        </p>
      </form>
    </section>
  );
}
