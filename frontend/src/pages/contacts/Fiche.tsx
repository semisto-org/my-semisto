import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useLocation, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useCommenterContactCrm, useFicheCrm, useSupprimerContactCrm, type FicheContactCrm } from "../../api/contacts";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { EditeurRiche, type EditeurHandle } from "../messagerie/EditeurRiche";
import { bouton, carte, focus, Lien } from "../academy/annuaire/Cadre";
import { Activite, dateEtHeure, Historique } from "../academy/contacts/Fiche";
import { AccesReserveContacts, ArianeContacts, useLentilleContacts } from "./Commun";

// v2 (C2) : la fiche d'un contact, d'après l'écran v1 `/contacto/contacts/:id`
// (`contacts/_detail`), en page à onglets (?onglet=) : la Fiche (coordonnées,
// étiquettes, organisations ou personnes liées, notes), l'Academy (pour qui a
// aussi cette lentille), les Commentaires, l'Activité et, pour une personne,
// l'Accès (refait en C4 : il ouvre la fiche v1 en attendant). En tête :
// Modifier, Fusionner (v2, la fiche présélectionnée) et Supprimer (confirmé dans la page).

type Onglet = "fiche" | "academy" | "commentaires" | "activite" | "acces";

const titreSection = "m-0 text-sm font-semibold uppercase tracking-wide text-loam-600";
const lienTexte = `inline-flex min-h-11 items-center text-brand-700 underline underline-offset-2 ${focus}`;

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
    <div className="flex min-w-0 max-w-[1080px] flex-col gap-6">
      <ArianeContacts courant={d?.contact.nom ?? "Contact"} />
      {refuse ? (
        <AccesReserveContacts />
      ) : introuvable ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-brand-800">Contact introuvable</h2>
          <p className="mb-0 mt-2 text-loam-700">Ce contact n'existe pas, ou plus, dans ce hub.</p>
        </div>
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement de la fiche…
        </p>
      ) : requete.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger la fiche.</p>
          <button type="button" onClick={() => void requete.refetch()} className={`${bouton} bg-brand-600 text-white`}>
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
  const onglets: { cle: Onglet; libelle: string }[] = [
    { cle: "fiche", libelle: "Fiche" },
    ...(d.academy ? [{ cle: "academy" as const, libelle: "Academy" }] : []),
    ...(d.commentable
      ? [
          { cle: "commentaires" as const, libelle: "Commentaires" },
          { cle: "activite" as const, libelle: "Activité" },
        ]
      : []),
    ...(d.liens.acces_v1 ? [{ cle: "acces" as const, libelle: "Accès" }] : []),
  ];
  const demande = params.get("onglet");
  const actif: Onglet = onglets.find((o) => o.cle === demande)?.cle ?? "fiche";

  return (
    <>
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex min-w-0 items-center gap-4">
          <span
            aria-hidden="true"
            className={`flex h-14 w-14 flex-none items-center justify-center rounded-2xl text-lg font-bold text-white ${c.organisation ? "bg-humus-600" : "bg-brand-600"}`}
          >
            {c.initiales}
          </span>
          <div className="min-w-0">
            <p className="m-0 text-xs font-semibold uppercase tracking-[0.13em] text-loam-600">{c.organisation ? "Organisation" : "Personne"}</p>
            <h1
              ref={titre}
              tabIndex={-1}
              className="m-0 text-[clamp(1.8rem,6vw,2.6rem)] font-black leading-tight text-loam-900 [overflow-wrap:anywhere] focus:outline-none"
            >
              {c.nom}
            </h1>
          </div>
        </div>
        <Gestes d={d} />
      </header>

      <nav aria-label="Sections de la fiche" className="-mx-1 overflow-x-auto px-1">
        <ul className="m-0 flex list-none gap-1 border-b border-loam-900/10 p-0 pb-1">
          {onglets.map((o) => (
            <li key={o.cle} className="flex-none">
              <Link
                to={o.cle === "fiche" ? "?" : `?onglet=${o.cle}`}
                replace
                aria-current={o.cle === actif ? "true" : undefined}
                data-testid={`onglet-${o.cle}`}
                className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  o.cle === actif ? "bg-encre font-bold text-white" : "text-loam-700 hover:bg-loam-900/5"
                }`}
              >
                {o.libelle}
              </Link>
            </li>
          ))}
        </ul>
      </nav>

      {actif === "fiche" && <Identite d={d} />}
      {actif === "academy" && d.academy && <Historique h={d.academy} />}
      {actif === "commentaires" && <Commentaires d={d} />}
      {actif === "activite" &&
        (d.activite.length > 0 ? <Activite activite={d.activite} /> : <p className="m-0 text-loam-700">Aucune activité pour l'instant.</p>)}
      {actif === "acces" && d.liens.acces_v1 && (
        <section aria-labelledby="t-acces" className={`${carte} flex flex-col gap-2 p-5 sm:p-6`}>
          <h2 id="t-acces" className="m-0 text-lg font-black text-loam-900">
            Accès à My Semisto
          </h2>
          <p className="m-0 text-loam-700">
            La gestion des accès arrive bientôt dans cette fiche. En attendant, la promotion en membre de l'ASBL et l'ouverture de My Semisto au nom de la
            personne se font dans l'ancienne fiche.
          </p>
          <div>
            <a href={d.liens.acces_v1} className={`${bouton} border border-loam-900/20 text-loam-900`} data-testid="acces-v1">
              Ouvrir l'ancienne fiche
            </a>
          </div>
        </section>
      )}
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
        <Lien url={d.liens.modifier} className={`${bouton} border border-loam-900/20 text-loam-900`}>
          Modifier
        </Lien>
        <Lien url={d.liens.fusion} className={`${bouton} border border-loam-900/20 text-loam-900`}>
          Fusionner
        </Lien>
        <button
          ref={declencheur}
          type="button"
          aria-expanded={confirmer}
          onClick={() => setConfirmer((o) => !o)}
          className={`${bouton} border border-loam-900/20 text-brand-800`}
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
        <p key={erreur.n} ref={alerte} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-brand-800 focus:outline-none">
          {erreur.texte}
        </p>
      )}
    </div>
  );
}

function Champ({ terme, children, testId }: { terme: string; children: ReactNode; testId?: string }) {
  return (
    <div data-testid={testId} className="min-w-0">
      <dt className="text-loam-600">{terme}</dt>
      <dd className="m-0 [overflow-wrap:anywhere]">{children}</dd>
    </div>
  );
}

export function Coordonnees({ c }: { c: FicheContactCrm["contact"] }) {
  const champs = c.email || c.telephone || c.tva || c.linkedin || c.region || c.derniere_visite || c.stage || c.adhesion_declinee;
  if (!champs) return <p className="m-0 text-sm text-loam-600">Aucune coordonnée.</p>;
  return (
    <dl className="m-0 grid grid-cols-1 gap-x-6 gap-y-2 text-sm sm:grid-cols-2">
      {c.email && (
        <Champ terme="E-mail">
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
  );
}

export function Etiquettes({ noms }: { noms: string[] }) {
  if (noms.length === 0) return null;
  return (
    <ul aria-label="Étiquettes" className="m-0 flex list-none flex-wrap gap-1.5 p-0">
      {noms.map((e) => (
        <li key={e} className="rounded-full bg-loam-100 px-2.5 py-0.5 text-xs text-loam-800">
          {e}
        </li>
      ))}
    </ul>
  );
}

export function Liees({ liees, titreId }: { liees: FicheContactCrm["contact"]["liees"]; titreId: string }) {
  if (liees.contacts.length === 0) return null;
  return (
    <section aria-labelledby={titreId}>
      <h2 id={titreId} className={titreSection}>
        {liees.titre}
      </h2>
      <ul className="m-0 mt-1 list-none p-0 text-sm">
        {liees.contacts.map((l) => (
          <li key={l.id}>
            <Lien url={l.url} className={lienTexte}>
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
      <Liees liees={c.liees} titreId="t-liees" />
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
        <p className="m-0 text-loam-700">Aucun commentaire.</p>
      ) : (
        <ol ref={liste} className="m-0 flex list-none flex-col gap-3 p-0">
          {d.commentaires.map((c) => {
            const auteur = c.auteur?.nom ?? "Quelqu'un";
            return (
              <li key={c.id} tabIndex={-1} className={`flex gap-3 rounded-xl border border-loam-200 bg-white p-4 ${focus}`}>
                <span aria-hidden="true" className="flex-none">
                  <Avatar name={auteur} size={32} />
                </span>
                <div className="min-w-0 flex-1">
                  <p className="m-0 text-xs text-loam-600 [overflow-wrap:anywhere]">
                    <span className="font-bold text-loam-800">{auteur}</span> · <time dateTime={c.cree_le}>{dateEtHeure(c.cree_le)}</time>
                  </p>
                  {c.body_html && <div className="prose mt-1 max-w-none [overflow-wrap:anywhere]" dangerouslySetInnerHTML={{ __html: c.body_html }} />}
                </div>
              </li>
            );
          })}
        </ol>
      )}

      <form onSubmit={envoyer} className="flex max-w-2xl flex-col gap-2" noValidate>
        <span id="nouveau-commentaire-libelle" className="text-sm font-bold text-loam-800">
          Ajouter un commentaire
        </span>
        <div className="rounded-lg border border-loam-300 bg-white">
          <EditeurRiche
            ref={editeur}
            id="nouveau-commentaire"
            label="Ajouter un commentaire"
            labelledBy="nouveau-commentaire-libelle"
            describedBy={error ? "erreur-commentaire" : undefined}
            initial=""
          />
        </div>
        {error && (
          <p key={error.count} id="erreur-commentaire" role="alert" className="m-0 text-sm font-bold text-red-700">
            {error.text}
          </p>
        )}
        <div>
          <button type="submit" aria-disabled={commenter.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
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
