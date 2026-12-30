import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { ancreDuCommentaire, useAtteindreLeCommentaire } from "../../../lib/atteindreLeCommentaire";
import { useLocation, useParams } from "react-router";
import { ApiError } from "../../../api/client";
import { ficheContactKey, useCommenterContact, useFicheContact, type FicheContact, type SessionSuivie } from "../../../api/academyContact";
import { EditeurDocument, type EditeurHandle } from "../../messagerie/EditeurRiche";
import { texteDe } from "../../messagerie/riche";
import { FUSEAU, plageCourte } from "../../../lib/dates";
import { Avatar } from "../../../ui/Avatar";
import { bouton, carte, euros, focus, Lien, pluriel, useLentille } from "../annuaire/Cadre";
import { ContactBookmark } from "../../contacts/ContactBookmark";
import { AccesReserve, Ariane, Message, OngletsAcademy } from "./Commun";

// La fiche d'un contact vue depuis l'Academy, d'après l'écran v1
// `/academio/contacts/:id` (`contacts/_detail` puis `academio/contacts/_history`) :
// l'identité et les coordonnées, les étiquettes, les organisations ou personnes
// liées, les notes, l'historique dans l'Academy (sessions suivies avec statut,
// payé, reste dû, retours et échéancier ; sessions animées), les commentaires et
// le journal d'activité. On lit et on commente ; « Modifier » ouvre le
// formulaire v2, « Encaisser » ouvre la session ou le projet de l'inscription.

export const dateEtHeure = (iso: string) => {
  const d = new Date(iso);
  const jour = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: FUSEAU }).format(d);
  const heure = new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: FUSEAU }).format(d);
  return `${jour} à ${heure}`;
};

const jourCourt = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(`${iso}T00:00:00Z`));

const titreSection = "m-0 text-sm font-semibold uppercase tracking-wide text-texte-discret";

export function Fiche() {
  const { id } = useParams();
  const lentille = useLentille();
  const requete = useFicheContact(Number(id), lentille === true);
  const location = useLocation();
  const titre = useRef<HTMLHeadingElement>(null);
  // Arrivée depuis la création : le focus va au titre, une fois. Le message
  // est lu au montage : le Shell (`MessageDeNavigation`) l'affiche, l'annonce,
  // puis retire l'état de l'historique dès son premier rendu.
  const [arrivee] = useState(() => (location.state as { message?: string } | null)?.message ?? "");
  const focusPose = useRef(false);
  const donnees = requete.data;
  useEffect(() => {
    if (!arrivee || !donnees || focusPose.current) return;
    focusPose.current = true;
    titre.current?.focus();
  }, [arrivee, donnees]);

  const refuse = lentille === false || (requete.error instanceof ApiError && requete.error.status === 403);
  const introuvable = requete.error instanceof ApiError && requete.error.status === 404;

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <Ariane etapes={[{ libelle: "Annuaire", url: "/app/academy/directory" }]} courant={donnees?.contact.nom ?? "Contact"} />
      {refuse ? (
        <AccesReserve />
      ) : introuvable ? (
        <Message titre="Contact introuvable">Ce contact n'est pas dans l'Annuaire de l'Academy de ce hub.</Message>
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la fiche…
        </p>
      ) : requete.isError && !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger la fiche.</p>
          <button type="button" onClick={() => void requete.refetch()} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : donnees ? (
        <Contenu d={donnees} titre={titre} />
      ) : null}
    </div>
  );
}

function Contenu({ d, titre }: { d: FicheContact; titre: React.RefObject<HTMLHeadingElement | null> }) {
  const c = d.contact;
  return (
    <>
      <OngletsAcademy onglets={d.onglets} />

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
              ref={titre}
              tabIndex={-1}
              className="m-0 text-[clamp(1.8rem,6vw,2.6rem)] font-black leading-tight [overflow-wrap:anywhere] focus:outline-none"
             
            >
              {c.nom}
            </h1>
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <ContactBookmark path={`/my/academy/contacts/${c.id}`} queryKey={ficheContactKey(c.id)} bookmarked={d.bookmarked} />
          <Lien url={c.modifier_url} className={`${bouton} border border-encre/20 text-encre`}>
            Modifier
          </Lien>
        </div>
      </header>

      <Identite d={d} />
      <Historique h={d.historique} />
      {d.commentable && <Commentaires d={d} />}
      {d.commentable && <Activite activite={d.activite} />}
    </>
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

const lienTexte = `inline-flex min-h-11 items-center text-prune underline underline-offset-2 ${focus}`;

function Identite({ d }: { d: FicheContact }) {
  const c = d.contact;
  const champs = c.email || c.telephone || c.tva || c.linkedin || c.region || c.derniere_visite || c.stage || c.adhesion_declinee;
  return (
    <article className={`${carte} flex flex-col gap-4 p-5 sm:p-6`} aria-label="Coordonnées">
      {champs ? (
        <dl className="m-0 grid grid-cols-1 gap-x-6 gap-y-2 text-sm sm:grid-cols-2">
          {c.email && (
            <Champ terme="Email">
              <a href={`mailto:${c.email}`} className={`${lienTexte} break-all`}>
                {c.email}
              </a>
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
          <h2 id="t-liees" className={titreSection}>
            {c.liees.titre}
          </h2>
          <ul className="m-0 mt-1 list-none p-0 text-sm">
            {c.liees.contacts.map((l) => (
              <li key={l.id}>
                {l.url ? (
                  <Lien url={l.url} className={lienTexte}>
                    {l.nom}
                  </Lien>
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
          <h2 id="t-notes" className={titreSection}>
            Notes
          </h2>
          <div className="prose-sm mt-1 max-w-none [overflow-wrap:anywhere]" dangerouslySetInnerHTML={{ __html: c.notes_html }} />
        </section>
      )}
    </article>
  );
}

export function Historique({ h }: { h: FicheContact["historique"] }) {
  if (h.suivies.length === 0 && h.animees.length === 0) return null;
  return (
    <section aria-labelledby="t-academy" className="flex flex-col gap-3" data-testid="historique">
      <h2 id="t-academy" className={titreSection}>
        Dans l'Academy
      </h2>
      {h.suivies.length > 0 && (
        <>
          <h3 className="m-0 text-sm font-semibold text-encre">
            Sessions suivies <span className="font-normal text-texte-discret">{h.suivies.length}</span>
          </h3>
          <ul className={`${carte} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
            {h.suivies.map((s) => (
              <Suivie key={s.session.id} s={s} />
            ))}
          </ul>
        </>
      )}
      {h.animees.length > 0 && (
        <>
          <h3 className="m-0 mt-2 text-sm font-semibold text-encre">
            Sessions animées <span className="font-normal text-texte-discret">{h.animees.length}</span>
          </h3>
          <ul className={`${carte} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
            {h.animees.map((s) => (
              <li key={s.id} className="flex flex-wrap items-center justify-between gap-x-4 px-4 py-1 text-sm" data-testid="animee">
                <Lien url={s.url} className={`inline-flex min-h-11 min-w-11 items-center font-medium text-encre no-underline hover:underline ${focus}`}>
                  {s.nom}
                </Lien>
                <span className="text-xs text-texte-discret">{plageCourte(s.du, s.au) ?? "date à fixer"}</span>
              </li>
            ))}
          </ul>
        </>
      )}
    </section>
  );
}

const PASTILLE: Record<string, string> = {
  paid: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  overdue: "bg-tuile-rose text-ton-erreur ring-ton-erreur/15",
  partial: "bg-tuile-ble text-ton-attention ring-ton-attention/20",
  upcoming: "bg-fond-vide text-encre-douce ring-encre/10",
};

function Suivie({ s }: { s: SessionSuivie }) {
  const details = [plageCourte(s.du, s.au) ?? "date à fixer", s.statut_libelle];
  if (s.retours > 0) details.push(pluriel(s.retours, "retour", "retours"));
  return (
    <li className="px-4 py-2 text-sm" data-testid="suivie">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1">
        <span className="min-w-0">
          <Lien url={s.session.url} className={`inline-flex min-h-11 min-w-11 items-center font-medium text-encre no-underline hover:underline ${focus}`}>
            {s.session.nom}
          </Lien>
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
              <li key={e.id} className={`rounded px-1.5 py-0.5 tabular-nums ring-1 ring-inset ${PASTILLE[e.etat] ?? PASTILLE.upcoming}`}>
                {e.etat === "paid" && <span aria-hidden="true">✓ </span>}
                {euros(e.montant_cents)}
                {e.echeance && ` · ${jourCourt(e.echeance)}`}
                {` · ${[e.libelle, e.etat_libelle].filter(Boolean).join(", ")}`}
              </li>
            ))}
          </ul>
          {s.encaisser_url && (
            <Lien url={s.encaisser_url} className={`inline-flex min-h-11 items-center font-semibold text-prune underline underline-offset-2 ${focus}`}>
              Gérer dans la formation
            </Lien>
          )}
        </div>
      ) : s.encaisser_url ? (
        <div className="text-right text-xs">
          <Lien url={s.encaisser_url} className={`inline-flex min-h-11 items-center font-semibold text-prune underline underline-offset-2 ${focus}`}>
            Proposer un échéancier
          </Lien>
        </div>
      ) : null}
    </li>
  );
}

function Commentaires({ d }: { d: FicheContact }) {
  const commenter = useCommenterContact(d.contact.id);
  const editeur = useRef<EditeurHandle>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [annonce, setAnnonce] = useState("");
  const [focusDernier, setFocusDernier] = useState(false);
  const liste = useRef<HTMLOListElement>(null);
  useAtteindreLeCommentaire(d.commentaires);

  // Le commentaire publié, une fois la fiche relue : le focus va sur lui.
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
    if (!texteDe(html)) {
      setErreur("Écris ton commentaire avant de le publier.");
      editeur.current?.focus();
      return;
    }
    setErreur(null);
    setAnnonce("");
    commenter.mutate(html, {
      onSuccess: (r) => {
        editeur.current?.vider();
        setAnnonce(r.message);
        setFocusDernier(true);
      },
      onError: () => setErreur("Le commentaire n'a pas pu être publié. Ton texte est gardé."),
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
          describedBy={erreur ? "erreur-commentaire" : undefined}
          invalid={erreur ? true : undefined}
          initial=""
        />
        {erreur && (
          <p id="erreur-commentaire" role="alert" className="m-0 text-sm font-bold text-alerte">
            {erreur}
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

export function Activite({ activite }: { activite: FicheContact["activite"] }) {
  if (activite.length === 0) return null;
  return (
    <section aria-labelledby="t-activite" className="flex flex-col gap-2">
      <h2 id="t-activite" className={titreSection}>
        Activité
      </h2>
      <ul className="m-0 flex list-none flex-col gap-1 p-0 text-sm text-encre-douce">
        {activite.map((e) => (
          <li key={e.id} className="[overflow-wrap:anywhere]">
            {[e.acteur ?? "Quelqu'un", e.action].join(" · ")} · <time dateTime={e.le}>{dateEtHeure(e.le)}</time>
          </li>
        ))}
      </ul>
    </section>
  );
}
