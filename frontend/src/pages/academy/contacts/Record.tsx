import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { commentAnchor, useReachComment } from "../../../lib/reachComment";
import { useLocation, useParams } from "react-router";
import { ApiError } from "../../../api/client";
import { contactRecordKey, useCommentContact, useContactRecord, type ContactRecord, type FollowedSession } from "../../../api/academyContact";
import { DocumentEditor, type EditorHandle } from "../../messaging/RichEditor";
import { textOf } from "../../messaging/rich";
import { TIMEZONE, shortRange } from "../../../lib/dates";
import { Avatar } from "../../../ui/Avatar";
import { button as buttonClass, card as cardClass, euros, focus, AppLink, plural, useLens } from "../directory/Layout";
import { ContactBookmark } from "../../contacts/ContactBookmark";
import { BookedAccess, Ariane, Message, AcademyTabs } from "./Shared";

// La fiche d'un contact vue depuis l'Academy, d'après l'écran v1
// `/academio/contacts/:id` (`contacts/_detail` puis `academio/contacts/_history`) :
// l'identité et les coordonnées, les étiquettes, les organisations ou personnes
// liées, les notes, l'historique dans l'Academy (sessions suivies avec statut,
// payé, reste dû, retours et échéancier ; sessions animées), les commentaires et
// le journal d'activité. On lit et on commente ; « Modifier » ouvre le
// formulaire v2, « Encaisser » ouvre la session ou le projet de l'inscription.

export const dateAndHour = (iso: string) => {
  const d = new Date(iso);
  const day = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: TIMEZONE }).format(d);
  const hour = new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: TIMEZONE }).format(d);
  return `${day} à ${hour}`;
};

const shortDay = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(`${iso}T00:00:00Z`));

const sectionTitleClass = "m-0 text-sm font-semibold uppercase tracking-wide text-texte-discret";

export function RecordView() {
  const { id } = useParams();
  const lens = useLens();
  const query = useContactRecord(Number(id), lens === true);
  const location = useLocation();
  const title = useRef<HTMLHeadingElement>(null);
  // Arrivée depuis la création : le focus va au titre, une fois. Le message
  // est lu au montage : le Shell (`NavigationMessage`) l'affiche, l'annonce,
  // puis retire l'état de l'historique dès son premier rendu.
  const [arrival] = useState(() => (location.state as { message?: string } | null)?.message ?? "");
  const focusSet = useRef(false);
  const data = query.data;
  useEffect(() => {
    if (!arrival || !data || focusSet.current) return;
    focusSet.current = true;
    title.current?.focus();
  }, [arrival, data]);

  const refuse = lens === false || (query.error instanceof ApiError && query.error.status === 403);
  const notFound = query.error instanceof ApiError && query.error.status === 404;

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <Ariane etapes={[{ libelle: "Annuaire", url: "/app/academy/directory" }]} courant={data?.contact.nom ?? "Contact"} />
      {refuse ? (
        <BookedAccess />
      ) : notFound ? (
        <Message titre="Contact introuvable">Ce contact n'est pas dans l'Annuaire de l'Academy de ce hub.</Message>
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la fiche…
        </p>
      ) : query.isError && !data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger la fiche.</p>
          <button type="button" onClick={() => void query.refetch()} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : data ? (
        <Content d={data} titre={title} />
      ) : null}
    </div>
  );
}

function Content({ d, titre: title }: { d: ContactRecord; titre: React.RefObject<HTMLHeadingElement | null> }) {
  const c = d.contact;
  return (
    <>
      <AcademyTabs onglets={d.onglets} />

      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex min-w-0 items-center gap-4">
          <span
            aria-hidden="true"
            className={`flex h-14 w-14 flex-none items-center justify-center rounded-2xl text-lg font-bold text-white ${c.organisation ? "bg-prune" : "bg-encre"}`}
          >
            {c.initiales}
          </span>
          <div className="min-w-0">
            <p className="m-0 text-xs font-semibold uppercase tracking-[0.13em] text-texte-discret">{c.organisation ? "Organisation" : "Personne"}</p>
            <h1
              ref={title}
              tabIndex={-1}
              className="m-0 text-[clamp(1.8rem,6vw,2.6rem)] font-black leading-tight [overflow-wrap:anywhere] focus:outline-none"
             
            >
              {c.nom}
            </h1>
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <ContactBookmark path={`/my/academy/contacts/${c.id}`} queryKey={contactRecordKey(c.id)} bookmarked={d.bookmarked} />
          <AppLink url={c.modifier_url} className={`${buttonClass} border border-encre/20 text-encre`}>
            Modifier
          </AppLink>
        </div>
      </header>

      <Identity d={d} />
      <History h={d.historique} />
      {d.commentable && <Comments d={d} />}
      {d.commentable && <Activity activite={d.activite} />}
    </>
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

const textLinkClass = `inline-flex min-h-11 items-center text-prune underline underline-offset-2 ${focus}`;

function Identity({ d }: { d: ContactRecord }) {
  const c = d.contact;
  const fields = c.email || c.telephone || c.tva || c.linkedin || c.region || c.derniere_visite || c.stage || c.adhesion_declinee;
  return (
    <article className={`${cardClass} flex flex-col gap-4 p-5 sm:p-6`} aria-label="Coordonnées">
      {fields ? (
        <dl className="m-0 grid grid-cols-1 gap-x-6 gap-y-2 text-sm sm:grid-cols-2">
          {c.email && (
            <Field term="Email">
              <a href={`mailto:${c.email}`} className={`${textLinkClass} break-all`}>
                {c.email}
              </a>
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
          {c.adhesion_declinee && <Field term="Adhésion ASBL">{c.adhesion_declinee}</Field>}
        </dl>
      ) : null}

      {c.etiquettes.length > 0 && (
        <ul aria-label="Étiquettes" className="m-0 flex list-none flex-wrap gap-1.5 p-0">
          {c.etiquettes.map((e) => (
            <li key={e} className="rounded-full bg-tuile-lavande px-2.5 py-0.5 text-xs text-encre">
              {e}
            </li>
          ))}
        </ul>
      )}

      {c.liees.contacts.length > 0 && (
        <section aria-labelledby="t-liees">
          <h2 id="t-liees" className={sectionTitleClass}>
            {c.liees.titre}
          </h2>
          <ul className="m-0 mt-1 list-none p-0 text-sm">
            {c.liees.contacts.map((l) => (
              <li key={l.id}>
                {l.url ? (
                  <AppLink url={l.url} className={textLinkClass}>
                    {l.nom}
                  </AppLink>
                ) : (
                  <span className="inline-flex min-h-11 items-center">{l.nom}</span>
                )}
              </li>
            ))}
          </ul>
        </section>
      )}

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

export function History({ h }: { h: ContactRecord["historique"] }) {
  if (h.suivies.length === 0 && h.animees.length === 0) return null;
  return (
    <section aria-labelledby="t-academy" className="flex flex-col gap-3" data-testid="historique">
      <h2 id="t-academy" className={sectionTitleClass}>
        Dans l'Academy
      </h2>
      {h.suivies.length > 0 && (
        <>
          <h3 className="m-0 text-sm font-semibold text-encre">
            Sessions suivies <span className="font-normal text-texte-discret">{h.suivies.length}</span>
          </h3>
          <ul className={`${cardClass} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
            {h.suivies.map((s) => (
              <Followed key={s.session.id} s={s} />
            ))}
          </ul>
        </>
      )}
      {h.animees.length > 0 && (
        <>
          <h3 className="m-0 mt-2 text-sm font-semibold text-encre">
            Sessions animées <span className="font-normal text-texte-discret">{h.animees.length}</span>
          </h3>
          <ul className={`${cardClass} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
            {h.animees.map((s) => (
              <li key={s.id} className="flex flex-wrap items-center justify-between gap-x-4 px-4 py-1 text-sm" data-testid="animee">
                <AppLink url={s.url} className={`inline-flex min-h-11 min-w-11 items-center font-medium text-encre no-underline hover:underline ${focus}`}>
                  {s.nom}
                </AppLink>
                <span className="text-xs text-texte-discret">{shortRange(s.du, s.au) ?? "date à fixer"}</span>
              </li>
            ))}
          </ul>
        </>
      )}
    </section>
  );
}

const BADGE: Record<string, string> = {
  paid: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  overdue: "bg-tuile-rose text-ton-erreur ring-ton-erreur/15",
  partial: "bg-tuile-ble text-ton-attention ring-ton-attention/20",
  upcoming: "bg-fond-vide text-encre-douce ring-encre/10",
};

function Followed({ s }: { s: FollowedSession }) {
  const details = [shortRange(s.du, s.au) ?? "date à fixer", s.statut_libelle];
  if (s.retours > 0) details.push(plural(s.retours, "retour", "retours"));
  return (
    <li className="px-4 py-2 text-sm" data-testid="suivie">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1">
        <span className="min-w-0">
          <AppLink url={s.session.url} className={`inline-flex min-h-11 min-w-11 items-center font-medium text-encre no-underline hover:underline ${focus}`}>
            {s.session.nom}
          </AppLink>
          <span className="-mt-2 block text-xs text-texte-discret">{details.join(" · ")}</span>
        </span>
        <span className="flex-none text-right text-xs tabular-nums">
          <span className="block text-encre-douce">Payé {euros(s.paye_cents)}</span>
          {s.reste_cents > 0 && <span className="block font-semibold text-ton-attention">Reste {euros(s.reste_cents)}</span>}
        </span>
      </div>
      {s.echeancier ? (
        <div className="mt-1 flex flex-wrap items-center gap-1.5 text-xs text-texte-discret" data-testid="echeancier">
          <span>Échéancier :</span>
          <ul className="m-0 flex list-none flex-wrap gap-1.5 p-0">
            {s.echeancier.map((e) => (
              <li key={e.id} className={`rounded px-1.5 py-0.5 tabular-nums ring-1 ring-inset ${BADGE[e.etat] ?? BADGE.upcoming}`}>
                {e.etat === "paid" && <span aria-hidden="true">✓ </span>}
                {euros(e.montant_cents)}
                {e.echeance && ` · ${shortDay(e.echeance)}`}
                {` · ${[e.libelle, e.etat_libelle].filter(Boolean).join(", ")}`}
              </li>
            ))}
          </ul>
          {s.encaisser_url && (
            <AppLink url={s.encaisser_url} className={`inline-flex min-h-11 items-center font-semibold text-prune underline underline-offset-2 ${focus}`}>
              Gérer dans la formation
            </AppLink>
          )}
        </div>
      ) : s.encaisser_url ? (
        <div className="text-right text-xs">
          <AppLink url={s.encaisser_url} className={`inline-flex min-h-11 items-center font-semibold text-prune underline underline-offset-2 ${focus}`}>
            Proposer un échéancier
          </AppLink>
        </div>
      ) : null}
    </li>
  );
}

function Comments({ d }: { d: ContactRecord }) {
  const comment = useCommentContact(d.contact.id);
  const editor = useRef<EditorHandle>(null);
  const [error, setError] = useState<string | null>(null);
  const [announcement, setAnnouncement] = useState("");
  const [focusLast, setFocusLast] = useState(false);
  const list = useRef<HTMLOListElement>(null);
  useReachComment(d.commentaires);

  // Le commentaire publié, une fois la fiche relue : le focus va sur lui.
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
    if (!textOf(html)) {
      setError("Écris ton commentaire avant de le publier.");
      editor.current?.focus();
      return;
    }
    setError(null);
    setAnnouncement("");
    comment.mutate(html, {
      onSuccess: (r) => {
        editor.current?.empty();
        setAnnouncement(r.message);
        setFocusLast(true);
      },
      onError: () => setError("Le commentaire n'a pas pu être publié. Ton texte est gardé."),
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
            const author = c.auteur?.nom ?? "Quelqu'un";
            return (
              <li key={c.id} id={commentAnchor(c.id)} tabIndex={-1} className={`flex gap-3 rounded-xl border border-encre/10 bg-white p-4 ${focus}`}>
                <span aria-hidden="true" className="flex-none">
                  <Avatar name={author} size={32} />
                </span>
                <div className="min-w-0 flex-1">
                  <p className="m-0 text-xs text-texte-discret [overflow-wrap:anywhere]">
                    <span className="font-bold text-encre">{author}</span> · <time dateTime={c.cree_le}>{dateAndHour(c.cree_le)}</time>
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
          invalid={error ? true : undefined}
          initial=""
        />
        {error && (
          <p id="erreur-commentaire" role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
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

export function Activity({ activite: activity }: { activite: ContactRecord["activite"] }) {
  if (activity.length === 0) return null;
  return (
    <section aria-labelledby="t-activite" className="flex flex-col gap-2">
      <h2 id="t-activite" className={sectionTitleClass}>
        Activité
      </h2>
      <ul className="m-0 flex list-none flex-col gap-1 p-0 text-sm text-encre-douce">
        {activity.map((e) => (
          <li key={e.id} className="[overflow-wrap:anywhere]">
            {[e.acteur ?? "Quelqu'un", e.action].join(" · ")} · <time dateTime={e.le}>{dateAndHour(e.le)}</time>
          </li>
        ))}
      </ul>
    </section>
  );
}
