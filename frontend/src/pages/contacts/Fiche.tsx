import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { ancreDuCommentaire, lienVersUnCommentaire, useAtteindreLeCommentaire } from "../../lib/atteindreLeCommentaire";
import { Link, useLocation, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { ficheCrmKey, useCommenterContactCrm, useFicheCrm, useRetirerEmailContact, useSupprimerContactCrm, type FicheContactCrm } from "../../api/contacts";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Icon } from "../../ui/Icon";
import { ModaleConfirmation } from "../../ui/ModaleConfirmation";
import { OrganisationLogo } from "../../ui/OrganisationLogo";
import { EditeurDocument, type EditeurHandle } from "../messagerie/EditeurRiche";
import { bouton, carte, focus, Lien } from "../academy/annuaire/Cadre";
import { Activite, dateEtHeure, Historique } from "../academy/contacts/Fiche";
import { Acces } from "./Acces";
import { ContactBookmark } from "./ContactBookmark";
import { LogoButton } from "./LogoDrawer";
import { RelationshipTab } from "./Relationship";
import { useRelationship } from "../../api/contactRelationship";
import { AccesReserveContacts, ArianeContacts, useLentilleContacts } from "./Commun";

// v2 (C2) : la fiche d'un contact, d'après l'écran v1 `/contacto/contacts/:id`
// (`contacts/_detail`), en page à onglets (?onglet=) : la Fiche (coordonnées,
// étiquettes, organisations ou personnes liées, notes), l'Academy (pour qui a
// aussi cette lentille), les Commentaires, l'Activité et, pour une personne,
// l'Accès (C4, admins du hub : `Acces.tsx`). En tête :
// Modifier, Fusionner (v2, la fiche présélectionnée) et Supprimer (confirmé dans la page).

type Onglet = "relation" | "fiche" | "academy" | "commentaires" | "activite" | "acces";

const titreSection = "m-0 text-sm font-semibold uppercase tracking-wide text-texte-discret";
const lienTexte = `inline-flex min-h-11 items-center text-prune underline underline-offset-2 ${focus}`;

export function Fiche() {
  const id = Number(useParams().id);
  const lentille = useLentilleContacts();
  const requete = useFicheCrm(id, lentille === true);
  const location = useLocation();
  const titre = useRef<HTMLHeadingElement>(null);
  // Arrivée depuis la création ou la modification : le focus va au titre, une fois.
  const [arrivee] = useState(() => (location.state as { message?: string } | null)?.message ?? "");
  const focusPose = useRef(false);
  const d = requete.data;
  useEffect(() => {
    if (!arrivee || !d || focusPose.current) return;
    focusPose.current = true;
    titre.current?.focus();
  }, [arrivee, d]);

  const refuse = lentille === false || (requete.error instanceof ApiError && requete.error.status === 403);
  const introuvable = !Number.isInteger(id) || id <= 0 || (requete.error instanceof ApiError && requete.error.status === 404);

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <ArianeContacts courant={d?.contact.nom ?? "Contact"} />
      {refuse ? (
        <AccesReserveContacts />
      ) : introuvable ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Contact introuvable</h2>
          <p className="mb-0 mt-2 text-encre-douce">Ce contact n'existe pas, ou plus, dans ce hub.</p>
        </div>
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la fiche…
        </p>
      ) : requete.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger la fiche.</p>
          <button type="button" onClick={() => void requete.refetch()} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <Contenu d={d} titre={titre} />
      ) : null}
    </div>
  );
}

function Contenu({ d, titre }: { d: FicheContactCrm; titre: React.RefObject<HTMLHeadingElement | null> }) {
  const c = d.contact;
  const [params] = useSearchParams();
  const { hash } = useLocation();
  const relation = useRelationship(c.id);
  const onglets: { cle: Onglet; libelle: string }[] = [
    { cle: "relation", libelle: "Relation" },
    { cle: "fiche", libelle: "Fiche" },
    ...(d.academy ? [{ cle: "academy" as const, libelle: "Academy" }] : []),
    ...(d.commentable
      ? [
          { cle: "commentaires" as const, libelle: "Commentaires" },
          { cle: "activite" as const, libelle: "Activité" },
        ]
      : []),
    ...(d.onglet_acces ? [{ cle: "acces" as const, libelle: "Accès" }] : []),
  ];
  // Un lien vers un commentaire (`#comment-<id>`) ouvre l'onglet qui les montre,
  // même sans `?onglet=commentaires`.
  const demande = params.get("onglet") ?? (lienVersUnCommentaire(hash) ? "commentaires" : null);
  const actif: Onglet = onglets.find((o) => o.cle === demande)?.cle ?? "relation";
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
              ref={titre}
              tabIndex={-1}
              className="m-0 text-[clamp(1.8rem,6vw,2.6rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none"
            >
              {c.nom}
            </h1>
            {role && (
              <p className="m-0 mt-1 text-encre-douce [overflow-wrap:anywhere]">
                {role.role ? `${role.role}, ` : ""}
                <Lien url={role.url} className="text-encre-douce underline underline-offset-2 hover:text-encre">
                  {role.name}
                </Lien>
              </p>
            )}
          </div>
        </div>
        <Gestes d={d} />
      </header>

      <nav aria-label="Sections de la fiche" className="-mx-1 overflow-x-auto px-1">
        <ul className="m-0 flex list-none gap-1 border-b border-encre/10 p-0 pb-1">
          {onglets.map((o) => (
            <li key={o.cle} className="flex-none">
              <Link
                to={o.cle === "relation" ? "?" : `?onglet=${o.cle}`}
                replace
                aria-current={o.cle === actif ? "true" : undefined}
                data-testid={`onglet-${o.cle}`}
                className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  o.cle === actif ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {o.libelle}
              </Link>
            </li>
          ))}
        </ul>
      </nav>

      {actif === "relation" && <RelationshipTab d={d} />}
      {actif === "fiche" && <Identite d={d} />}
      {actif === "academy" && d.academy && <Historique h={d.academy} />}
      {actif === "commentaires" && <Commentaires d={d} />}
      {actif === "activite" &&
        (d.activite.length > 0 ? <Activite activite={d.activite} /> : <p className="m-0 text-encre-douce">Aucune activité pour l'instant.</p>)}
      {actif === "acces" && d.onglet_acces && <Acces id={c.id} />}
    </>
  );
}

// Modifier, Fusionner, Supprimer (`contacts/_detail`, lentille Contacto).
function Gestes({ d }: { d: FicheContactCrm }) {
  const supprimer = useSupprimerContactCrm(d.contact.id);
  const navigate = useNavigate();
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<{ texte: string; n: number } | null>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);

  return (
    <div className="flex flex-col items-end gap-2">
      <div className="flex flex-wrap items-center gap-2">
        <ContactBookmark path={`/my/contacts/${d.contact.id}`} queryKey={ficheCrmKey(d.contact.id)} bookmarked={d.bookmarked} />
        <Lien url={`/app/contacts/requests?${new URLSearchParams({ new: "1", contact: String(d.contact.id), name: d.contact.nom })}`} className={`${bouton} border border-encre/20 text-encre`} data-testid="nouvelle-demande">
          <Icon name="drapeau" size={15} />
          Nouvelle demande
        </Lien>
        <Lien url={d.liens.modifier} className={`${bouton} border border-encre/20 text-encre`}>
          Modifier
        </Lien>
        <Lien url={d.liens.fusion} className={`${bouton} border border-encre/20 text-encre`}>
          Fusionner
        </Lien>
        <button
          ref={declencheur}
          type="button"
          aria-expanded={confirmer}
          onClick={() => setConfirmer((o) => !o)}
          className={`${bouton} border border-encre/20 text-encre`}
          data-testid="supprimer"
        >
          Supprimer
        </button>
      </div>
      {confirmer && (
        <ConfirmationEnLigne
          texte={`Supprimer la fiche de ${d.contact.nom} ? Ses étiquettes, liens et commentaires disparaissent avec elle. C'est définitif.`}
          libelle="Supprimer la fiche"
          danger
          envoi={supprimer.isPending}
          testId="confirmer-suppression"
          onAnnuler={() => {
            setConfirmer(false);
            declencheur.current?.focus();
          }}
          onConfirmer={() =>
            supprimer.mutate(undefined, {
              onSuccess: (r) => navigate("/contacts", { state: { message: r.message } }),
              onError: (error) => {
                // A 403: deleting needs the Contacts access in this hub, retrying will not help.
                const forbidden = error instanceof ApiError && error.status === 403;
                const texte = forbidden
                  ? "Supprimer une fiche demande l'accès aux Contacts dans ce hub. Demande-le à un·e admin du hub."
                  : "La fiche n'a pas pu être supprimée. Réessaie.";
                setErreur((a) => ({ texte, n: (a?.n ?? 0) + 1 }));
              },
            })
          }
        />
      )}
      {erreur && (
        <p key={erreur.n} ref={alerte} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-encre focus:outline-none">
          {erreur.texte}
        </p>
      )}
    </div>
  );
}

function Champ({ terme, children, testId }: { terme: string; children: ReactNode; testId?: string }) {
  return (
    <div data-testid={testId} className="min-w-0">
      <dt className="text-texte-discret">{terme}</dt>
      <dd className="m-0 [overflow-wrap:anywhere]">{children}</dd>
    </div>
  );
}

// « https://www.exemple.org/fr/ » reads « exemple.org/fr ».
export const siteName = (url: string) => url.replace(/^https?:\/\/(www\.)?/i, "").replace(/\/$/, "");

export function Coordonnees({ c, column = false }: { c: FicheContactCrm["contact"]; column?: boolean }) {
  const champs = c.email || c.autres_emails.length > 0 || c.telephone || c.tva || c.site || c.linkedin || c.region || c.derniere_visite || c.stage || c.adhesion_declinee;
  if (!champs) return <p className="m-0 text-sm text-texte-discret">Aucune coordonnée.</p>;
  return (
    <dl className={`m-0 grid grid-cols-1 gap-x-6 gap-y-2 text-sm ${column ? "" : "sm:grid-cols-2"}`}>
      {c.email && (
        <Champ terme="E-mail">
          <a href={`mailto:${c.email}`} className={`${lienTexte} break-all`}>
            {c.email}
          </a>
        </Champ>
      )}
      {c.autres_emails.length > 0 && (
        <Champ terme={c.autres_emails.length > 1 ? "Autres adresses" : "Autre adresse"}>
          <AutresEmails contactId={c.id} emails={c.autres_emails} />
        </Champ>
      )}
      {c.telephone && (
        <Champ terme="Téléphone">
          <a href={`tel:${c.telephone.replace(/[^\d+]/g, "")}`} className={lienTexte}>
            {c.telephone}
          </a>
        </Champ>
      )}
      {c.tva && (
        <Champ terme="N° de TVA">
          <span className="font-mono">{c.tva}</span>
        </Champ>
      )}
      {c.site && (
        <Champ terme="Site web">
          <a href={c.site} target="_blank" rel="noopener noreferrer" className={`${lienTexte} break-all`}>
            {siteName(c.site)}
          </a>
        </Champ>
      )}
      {c.linkedin && (
        <Champ terme="LinkedIn">
          <a href={c.linkedin} target="_blank" rel="noopener noreferrer" className={`${lienTexte} break-all`}>
            {c.linkedin}
          </a>
        </Champ>
      )}
      {c.region && <Champ terme="Région">{c.region}</Champ>}
      {c.derniere_visite && (
        <Champ terme="Dernière connexion à My Semisto" testId="derniere-visite">
          {c.derniere_visite.le ? <time dateTime={c.derniere_visite.le}>{c.derniere_visite.libelle}</time> : c.derniere_visite.libelle}
        </Champ>
      )}
      {c.stage && <Champ terme="Stage">{c.stage}</Champ>}
      {c.adhesion_declinee && <Champ terme="Adhésion ASBL">{c.adhesion_declinee}</Champ>}
    </dl>
  );
}

function AutresEmails({ contactId, emails }: { contactId: number; emails: FicheContactCrm["contact"]["autres_emails"] }) {
  const [choisi, setChoisi] = useState<{ id: number; email: string } | null>(null);
  const retirer = useRetirerEmailContact(contactId);
  const fermer = () => { setChoisi(null); retirer.reset(); };
  return (
    <>
      <ul className="m-0 flex list-none flex-col p-0">
        {emails.map((e) => (
          <li key={e.id} className="flex items-center gap-1">
            <a href={`mailto:${e.email}`} className={`${lienTexte} min-w-0 break-all`}>{e.email}</a>
            <button type="button" aria-label={`Retirer ${e.email}`} title="Retirer" onClick={() => setChoisi(e)} className="-my-2.5 inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:text-encre focus-visible:outline-2 focus-visible:outline-prune md:-my-1 md:h-7 md:w-7">
              <Icon name="fermer" size={14} />
            </button>
          </li>
        ))}
      </ul>
      {choisi && (
        <ModaleConfirmation titre="Retirer cette adresse ?" libelle={retirer.isPending ? "Un instant…" : "Retirer"} envoi={retirer.isPending} onAnnuler={fermer} onConfirmer={() => retirer.mutate(choisi.id, { onSuccess: fermer })}>
          {retirer.isError ? <span role="alert">L'adresse n'a pas été retirée. Réessaie.</span> : `Les emails de ${choisi.email} ne seront plus reliés à cette fiche.`}
        </ModaleConfirmation>
      )}
    </>
  );
}

export function Etiquettes({ noms }: { noms: string[] }) {
  if (noms.length === 0) return null;
  return (
    <ul aria-label="Étiquettes" className="m-0 flex list-none flex-wrap gap-1.5 p-0">
      {noms.map((e) => (
        <li key={e} className="rounded-full bg-tuile-lavande px-2.5 py-0.5 text-xs text-encre">
          {e}
        </li>
      ))}
    </ul>
  );
}

// `organisations`: the links are a person's organisations, shown with their logo.
export function Liees({ liees, titreId, organisations = false }: { liees: FicheContactCrm["contact"]["liees"]; titreId: string; organisations?: boolean }) {
  if (liees.contacts.length === 0) return null;
  return (
    <section aria-labelledby={titreId}>
      <h2 id={titreId} className={titreSection}>
        {liees.titre}
      </h2>
      <ul className="m-0 mt-1 list-none p-0 text-sm">
        {liees.contacts.map((l) => (
          <li key={l.id}>
            <Lien url={l.url} className={`${lienTexte} gap-2.5`}>
              {organisations && <OrganisationLogo name={l.nom} src={l.logo_url} size={32} />}
              {l.nom}
            </Lien>
          </li>
        ))}
      </ul>
    </section>
  );
}

function Identite({ d }: { d: FicheContactCrm }) {
  const c = d.contact;
  return (
    <article className={`${carte} flex flex-col gap-4 p-5 sm:p-6`} aria-label="Coordonnées">
      <Coordonnees c={c} />
      <Etiquettes noms={c.etiquettes} />
      <Liees liees={c.liees} titreId="t-liees" organisations={!c.organisation} />
      {c.notes_html && (
        <section aria-labelledby="t-notes" className="text-sm">
          <h2 id="t-notes" className={titreSection}>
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
function Commentaires({ d }: { d: FicheContactCrm }) {
  const commenter = useCommenterContactCrm(d.contact.id);
  const editeur = useRef<EditeurHandle>(null);
  // Keyed on a counter: the same alert twice in a row is a new node, read again.
  const [error, setError] = useState<{ text: string; count: number } | null>(null);
  const showError = (text: string) => setError((previous) => ({ text, count: (previous?.count ?? 0) + 1 }));
  const [annonce, setAnnonce] = useState("");
  const [focusDernier, setFocusDernier] = useState(false);
  const liste = useRef<HTMLOListElement>(null);
  useAtteindreLeCommentaire(d.commentaires);

  useEffect(() => {
    if (!focusDernier) return;
    const dernier = liste.current?.querySelector<HTMLElement>("li:last-child");
    if (!dernier) return;
    dernier.focus();
    setFocusDernier(false);
  }, [focusDernier, d.commentaires.length]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (commenter.isPending) return;
    const html = editeur.current?.html() ?? "";
    if (!html.replace(/<[^>]*>/g, "").trim()) {
      showError("Écris ton commentaire avant de le publier.");
      editeur.current?.focus();
      return;
    }
    setError(null);
    commenter.mutate(html, {
      onSuccess: (r) => {
        editeur.current?.vider();
        // Le même message deux fois de suite se relit (espace insécable alterné).
        setAnnonce((a) => (a === r.message ? `${r.message}\u00a0` : r.message));
        setFocusDernier(true);
      },
      onError: () => {
        showError("Le commentaire n'a pas pu être publié. Ton texte est gardé.");
        editeur.current?.focus();
      },
    });
  };

  return (
    <section aria-labelledby="t-commentaires" className="flex flex-col gap-3">
      <h2 id="t-commentaires" className={titreSection}>
        Commentaires
      </h2>
      {d.commentaires.length === 0 ? (
        <p className="m-0 text-encre-douce">Aucun commentaire.</p>
      ) : (
        <ol ref={liste} className="m-0 flex list-none flex-col gap-3 p-0">
          {d.commentaires.map((c) => {
            const auteur = c.auteur?.nom ?? "Quelqu'un";
            return (
              <li key={c.id} id={ancreDuCommentaire(c.id)} tabIndex={-1} className={`flex gap-3 rounded-xl border border-encre/10 bg-white p-4 ${focus}`}>
                <span aria-hidden="true" className="flex-none">
                  <Avatar name={auteur} size={32} />
                </span>
                <div className="min-w-0 flex-1">
                  <p className="m-0 text-xs text-texte-discret [overflow-wrap:anywhere]">
                    <span className="font-bold text-encre">{auteur}</span> · <time dateTime={c.cree_le}>{dateEtHeure(c.cree_le)}</time>
                  </p>
                  {c.body_html && <div className="prose mt-1 max-w-none [overflow-wrap:anywhere]" dangerouslySetInnerHTML={{ __html: c.body_html }} />}
                </div>
              </li>
            );
          })}
        </ol>
      )}

      <form onSubmit={envoyer} className="flex max-w-2xl flex-col gap-2" noValidate>
        <span id="nouveau-commentaire-libelle" className="text-sm font-bold text-encre">
          Ajouter un commentaire
        </span>
        <EditeurDocument
          ref={editeur}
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
          <button type="submit" aria-disabled={commenter.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            {commenter.isPending ? "Publication…" : "Commenter"}
          </button>
        </div>
        <p role="status" className="sr-only">
          {annonce}
        </p>
      </form>
    </section>
  );
}
