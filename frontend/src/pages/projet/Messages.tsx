import { useCallback, useEffect, useRef, useState } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { TRIS_MESSAGES, triConnu, useMessagesDuProjet, type MessageDuTableau, type MessagesDuProjet, type TriMessages } from "../../api/projectMessages";
import { FUSEAU } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { useAnnonceDArrivee } from "./annonceDArrivee";
import { GestesDeLOutil } from "./GestesDeLOutil";

// L'onglet « Messages » d'un projet, d'après le tableau de messages v1
// (message_boards/show) : les épinglés à part, en tête, puis les messages du
// plus récent au plus ancien ; une ligne = l'auteur, le sujet, sa catégorie,
// la signature, un extrait et le nombre de commentaires. Un message s'ouvre
// dans sa page v2 (`Message.tsx`), et « Nouveau message » dans son composeur v2
// (`MessageEcrire.tsx`), où un brouillon se rouvre aussi.
//
// Le filtre par catégorie vit dans l'état de l'écran (lu une fois dans
// `?categorie=` à l'arrivée) : changer de filtre n'est pas une navigation. Le tri (« Trier par… »
// : le plus récent, le dernier commentaire, A–Z) et le filtre « Filtrer… » (titre et corps, épinglés
// compris) vivent dans l'adresse (`?tri=`, `?q=`, remplacées sans empiler d'historique) et se
// font au serveur, comme en v1. « Modifier les catégories… » ouvre l'écran des catégories du projet.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const onglet = "inline-flex min-h-11 items-center border-b-2 px-3 text-[15px] font-bold no-underline focus-visible:outline-2 focus-visible:outline-brand-600";

// « 19 juil. 2026 », à Bruxelles comme le reste de l'app.
const dateDuMessage = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: FUSEAU }).format(new Date(iso));

const commentairesEnClair = (n: number) => `${n} commentaire${n > 1 ? "s" : ""}`;
const messagesEnClair = (n: number) => `${n} message${n > 1 ? "s" : ""}`;

// « 3 déc., 09:00 », l'heure de publication d'un brouillon programmé.
const datePublication = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", timeZone: FUSEAU }).format(new Date(iso));

export function Messages() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const [params, setParams] = useSearchParams();
  const tableauDemande = params.get("tableau");
  const tri = triConnu(params.get("tri"));
  const q = (params.get("q") ?? "").trim();
  const requete = useMessagesDuProjet(projetId, tableauDemande, { q, tri });
  // Ce qui est tapé ; l'adresse (donc la requête) le suit 300 ms après la dernière frappe.
  const [texte, setTexte] = useState(() => params.get("q") ?? "");
  const poserParam = useCallback(
    (cle: "q" | "tri", valeur: string) =>
      setParams(
        (av) => {
          const suite = new URLSearchParams(av);
          if (valeur) suite.set(cle, valeur);
          else suite.delete(cle);
          return suite;
        },
        { replace: true },
      ),
    [setParams],
  );
  useEffect(() => {
    if (texte.trim() === q) return;
    const minuteur = window.setTimeout(() => poserParam("q", texte.trim()), 300);
    return () => window.clearTimeout(minuteur);
  }, [texte, q, poserParam]);
  const choisirTri = (t: TriMessages) => {
    setAChoisi(true);
    setArrivee("");
    poserParam("tri", t === "newest" ? "" : t);
  };
  const effacerFiltre = () => {
    setTexte("");
    setAChoisi(true);
    poserParam("q", "");
    setFocusFiltre(true);
  };
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  const [choisie, setChoisie] = useState<string | null>(() => params.get("categorie"));
  // L'annonce ne parle qu'après un choix : l'arrivée sur l'écran reste muette.
  const [aChoisi, setAChoisi] = useState(false);
  const [focusTous, setFocusTous] = useState(false);
  const [focusFiltre, setFocusFiltre] = useState(false);
  // « Brouillon enregistré. », « Message mis à la corbeille. » : l'écran d'avant
  // le laisse ; il est dit à l'arrivée, le focus posé sur le titre du projet.
  const [arrivee, setArrivee] = useState("");
  const annoncerArrivee = useCallback((t: string) => setArrivee(t), []);
  useAnnonceDArrivee(Boolean(donnees), titre, annoncerArrivee);

  // Un autre tableau : le filtre et l'annonce repartent de zéro (les catégories
  // sont celles du projet, mais le choix portait sur la liste quittée).
  const tableauPrecedent = useRef(tableauDemande);
  useEffect(() => {
    if (tableauPrecedent.current === tableauDemande) return;
    tableauPrecedent.current = tableauDemande;
    setChoisie(null);
    setAChoisi(false);
  }, [tableauDemande]);

  // Une catégorie qui n'existe pas (ou plus) dans ce projet ne filtre rien.
  const categorie = donnees?.categories.find((c) => String(c.id) === choisie) ?? null;
  const visibles = (donnees?.messages ?? []).filter((m) => !categorie || m.category?.id === categorie.id);
  const epingles = visibles.filter((m) => m.epingle);
  const autres = visibles.filter((m) => !m.epingle);

  const choisir = (c: number | null, { rendreFocus = false } = {}) => {
    setChoisie(c === null ? null : String(c));
    setAChoisi(true);
    setArrivee("");
    if (rendreFocus) setFocusTous(true);
  };

  // « Voir tous les messages » disparaît avec l'état vide : le focus va au
  // filtre « Tous les messages », désormais enfoncé.
  useEffect(() => {
    if (!focusTous) return;
    document.querySelector<HTMLButtonElement>('[data-filtre="tous"]')?.focus();
    setFocusTous(false);
  }, [focusTous]);

  // « Effacer le filtre » disparaît avec l'état vide : le focus va au champ.
  useEffect(() => {
    if (!focusFiltre) return;
    document.getElementById("filtre-messages")?.focus();
    setFocusFiltre(false);
  }, [focusFiltre]);

  // 403 ou 404 : rien à réessayer, le projet est fermé ou n'existe pas.
  const introuvable = !valide || (requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  // Rien tant que la liste affichée n'est pas celle demandée : un « 0 message »
  // pendant le chargement d'un autre tableau serait faux.
  const portee = categorie ? ` dans ${categorie.label}` : "";
  const annonce = !aChoisi || requete.isPending || requete.isPlaceholderData
    ? ""
    : q
      ? visibles.length === 0
        ? `Aucun message${portee} pour « ${q} ».`
        : `${messagesEnClair(visibles.length)}${portee} pour « ${q} ».`
      : categorie
        ? visibles.length === 0
          ? `Aucun message dans ${categorie.label}.`
          : `${messagesEnClair(visibles.length)} dans ${categorie.label}.`
        : `Tous les messages : ${messagesEnClair(visibles.length)}.`;

  return (
    <div className="flex max-w-[1120px] flex-col gap-5 pb-10">
      <Entete donnees={donnees} titre={titre} annoncer={annoncerArrivee} />

      <p role="status" className="sr-only">
        {arrivee || annonce}
      </p>

      {introuvable ? (
        <p className="m-0 text-loam-700">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projets" className="font-bold text-brand-700 underline">
            Voir les projets
          </Link>
        </p>
      ) : requete.isPending ? (
        <p role="status" className="text-loam-500">
          Chargement des messages…
        </p>
      ) : requete.isError || !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les messages.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : donnees.tableau === null ? (
        <p className="m-0 text-loam-700">Ce projet n'a pas de tableau de messages.</p>
      ) : (
        <>
          {donnees.brouillons.length > 0 && (
            <Brouillons brouillons={donnees.brouillons} lien={(b) => `/projets/${projetId}/messages/nouveau?tableau=${donnees.tableau!.id}&brouillon=${b}`} />
          )}

          <div role="search" className="flex flex-wrap items-center gap-2">
            <label htmlFor="tri-messages" className="text-sm font-bold text-loam-700">
              Trier par
            </label>
            <select
              id="tri-messages"
              value={tri}
              onChange={(e) => choisirTri(triConnu(e.target.value))}
              className="min-h-11 rounded-xl border border-loam-900/20 bg-white px-3 text-[15px] text-loam-900 focus-visible:outline-2 focus-visible:outline-brand-600"
            >
              {TRIS_MESSAGES.map((t) => (
                <option key={t.valeur} value={t.valeur}>
                  {t.libelle}
                </option>
              ))}
            </select>
            <label htmlFor="filtre-messages" className="sr-only">
              Filtrer les messages
            </label>
            <input
              id="filtre-messages"
              type="search"
              value={texte}
              onChange={(e) => {
                setTexte(e.target.value);
                setAChoisi(true);
                setArrivee("");
              }}
              placeholder="Filtrer…"
              title="Réduit les messages de ce tableau : le titre et le texte."
              className="min-h-11 min-w-0 flex-1 basis-48 rounded-xl border border-loam-900/20 bg-white px-3 text-[15px] text-loam-900 focus-visible:outline-2 focus-visible:outline-brand-600"
            />
          </div>

          {donnees.categories.length > 0 && (
            <div role="group" aria-label="Catégories" className="flex flex-wrap items-center gap-2">
              <Filtre actif={categorie === null} onClick={() => choisir(null)} tous>
                Tous les messages
              </Filtre>
              {donnees.categories.map((c) => (
                <Filtre key={c.id} actif={categorie?.id === c.id} onClick={() => choisir(c.id)}>
                  {c.label}
                </Filtre>
              ))}
              {donnees.projet.writable && (
                <Link
                  to={`/projets/${projetId}/messages/categories${tableauDemande ? `?tableau=${encodeURIComponent(tableauDemande)}` : ""}`}
                  className="inline-flex min-h-11 items-center rounded-full px-3 text-sm font-bold text-loam-700 no-underline hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600"
                >
                  Modifier les catégories…
                </Link>
              )}
            </div>
          )}

          {visibles.length === 0 ? (
            <div className="rounded-2xl border border-dashed border-loam-300 px-5 py-8 text-center">
              <p className="m-0 font-bold text-loam-800">
                {q ? `Aucun message ne correspond à « ${q} ».` : categorie ? "Aucun message dans cette catégorie." : "Aucun message pour l'instant."}
              </p>
              {q && (
                <button type="button" onClick={effacerFiltre} className={`${bouton} mt-2 text-brand-700 underline`}>
                  Effacer le filtre
                </button>
              )}
              {categorie && (
                <button type="button" onClick={() => choisir(null, { rendreFocus: true })} className={`${bouton} mt-2 text-brand-700 underline`}>
                  Voir tous les messages
                </button>
              )}
            </div>
          ) : (
            <>
              {epingles.length > 0 && (
                <section aria-labelledby="t-epingles" className="rounded-xl border border-humus-200 bg-humus-50/60 px-4 pb-2 pt-4">
                  <h2 id="t-epingles" className="m-0 text-sm font-bold text-humus-700">
                    Épinglés
                  </h2>
                  <Liste messages={epingles} />
                </section>
              )}
              {autres.length > 0 && (
                <section aria-labelledby="t-messages">
                  <h2 id="t-messages" className="sr-only">
                    Messages
                  </h2>
                  <Liste messages={autres} />
                </section>
              )}
            </>
          )}
        </>
      )}
    </div>
  );
}

function Entete({ donnees, titre, annoncer }: { donnees: MessagesDuProjet | undefined; titre: React.RefObject<HTMLHeadingElement | null>; annoncer: (t: string) => void }) {
  const { id: projetId } = useParams();
  const outils = donnees?.outils;
  const tableau = donnees?.tableau ?? null;
  const ecrire = donnees?.projet.writable && tableau;
  const tableaux = donnees?.tableaux ?? [];
  const base = donnees ? `/projets/${donnees.projet.id}/messages` : "";
  // Un seul tableau : l'onglet s'appelle « Messages ». Plusieurs : un onglet
  // par tableau, à son nom.
  const onglets = tableaux.length > 1 ? tableaux.map((t, i) => ({ ...t, to: i === 0 ? base : `${base}?tableau=${t.id}` })) : [{ id: tableau?.id ?? 0, title: "Messages", to: base }];
  return (
    <header className="flex flex-col gap-3">
      <Link to="/projets" className="inline-flex min-h-11 w-fit items-center gap-1 text-sm font-bold text-brand-700 no-underline hover:underline focus-visible:outline-2 focus-visible:outline-brand-600">
        <span aria-hidden="true">←</span>Projets
      </Link>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={titre} tabIndex={-1} className="m-0 min-w-0 text-[clamp(1.75rem,5vw,2.4rem)] font-black leading-tight text-brand-600 [overflow-wrap:anywhere] focus:outline-none">
          {donnees?.projet.name ?? "Messages"}
        </h1>
        {ecrire && (
          <Link
            to={`${base}/nouveau${tableaux[0]?.id === tableau.id ? "" : `?tableau=${tableau.id}`}`}
            className={`${bouton} gap-2 bg-brand-600 text-white no-underline`}
          >
            <span aria-hidden="true">+</span>Nouveau message
          </Link>
        )}
      </div>
      {donnees && tableau && <GestesDeLOutil recordingId={tableau.id} hubId={donnees.projet.hub_id} annoncer={annoncer} />}
      {donnees && (
        <nav aria-label="Outils du projet" className="flex flex-wrap items-end gap-1 border-b border-loam-900/10">
          <Link to={`/projets/${donnees.projet.id}`} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
            Accueil du projet
          </Link>
          <Link to={`/projets/${donnees.projet.id}/activite`} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
            Activité
          </Link>
          {onglets.map((o) => {
            const courant = tableaux.length <= 1 || o.id === tableau?.id;
            return (
              <Link
                key={o.id}
                to={o.to}
                aria-current={courant ? "page" : undefined}
                className={`${onglet} [overflow-wrap:anywhere] ${courant ? "border-brand-600 text-brand-800" : "border-transparent text-loam-600 hover:text-brand-800"}`}
              >
                {o.title}
              </Link>
            );
          })}
          {outils?.taches && (
            <Link to={`/projets/${projetId}/taches`} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
              Tâches
            </Link>
          )}
          {outils?.documents && (
            <Link to={`/projets/${projetId}/documents`} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
              Documents
            </Link>
          )}
        </nav>
      )}
    </header>
  );
}

// Chaque brouillon se reprend dans le composeur v2 de ce tableau.
function Brouillons({ brouillons, lien }: { brouillons: MessagesDuProjet["brouillons"]; lien: (id: number) => string }) {
  return (
    <section aria-labelledby="t-brouillons" className="rounded-xl border border-brand-200/70 bg-brand-50/50 px-4 py-3">
      <h2 id="t-brouillons" className="m-0 text-sm font-bold text-brand-700">
        Continuer la rédaction…
      </h2>
      <ul className="m-0 mt-1 list-none p-0">
        {brouillons.map((b) => (
          <li key={b.id} className="flex flex-wrap items-baseline gap-x-2">
            <Link
              to={lien(b.id)}
              aria-describedby={b.extrait ? `brouillon-${b.id}-extrait` : undefined}
              className="inline-flex min-h-11 items-center text-sm font-bold text-loam-900 [overflow-wrap:anywhere] hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600">
              {b.title ?? "Brouillon sans titre"}
            </Link>
            {b.publish_at && <span className="text-xs text-brand-700">Publication le {datePublication(b.publish_at)}</span>}
            {b.extrait && <span id={`brouillon-${b.id}-extrait`} className="line-clamp-1 min-w-0 text-xs text-loam-600 [overflow-wrap:anywhere]">{b.extrait}</span>}
          </li>
        ))}
      </ul>
    </section>
  );
}

function Filtre({ actif, onClick, tous = false, children }: { actif: boolean; onClick: () => void; tous?: boolean; children: React.ReactNode }) {
  return (
    <button
      type="button"
      aria-pressed={actif}
      data-filtre={tous ? "tous" : undefined}
      onClick={onClick}
      className={`inline-flex min-h-11 items-center rounded-full px-4 text-sm font-bold [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-brand-600 ${actif ? "bg-brand-600 text-white" : "bg-white text-loam-700 ring-1 ring-inset ring-loam-200 hover:ring-brand-300"}`}
    >
      {children}
    </button>
  );
}

function Liste({ messages }: { messages: MessageDuTableau[] }) {
  return (
    <ul className="m-0 list-none p-0">
      {messages.map((m) => (
        <Ligne key={m.id} m={m} />
      ))}
    </ul>
  );
}

function Ligne({ m }: { m: MessageDuTableau }) {
  const { id: projetId } = useParams();
  const auteur = m.auteur?.name ?? "Quelqu'un";
  return (
    <li className="relative flex gap-3 border-b border-loam-900/10 pb-4 pt-5 last:border-b-0">
      <span aria-hidden="true" className="flex-none">
        <Avatar name={auteur} size={40} />
      </span>
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-baseline gap-2">
          <h3 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
            <Link
              to={`/projets/${projetId}/messages/${m.id}`}
              className="text-loam-900 no-underline after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-brand-600"
            >
              {m.title}
              {!m.lu && <span className="sr-only"> (non lu)</span>}
            </Link>
          </h3>
          {m.category && <span className="rounded-full bg-brand-50 px-2 py-0.5 text-xs font-bold text-brand-700 [overflow-wrap:anywhere]">{m.category.label}</span>}
          {!m.lu && <span aria-hidden="true" className="inline-block h-2 w-2 rounded-full bg-brand-500" />}
        </div>
        <p className="m-0 mt-0.5 text-xs text-loam-600 [overflow-wrap:anywhere]">
          {auteur} · <time dateTime={m.created_at}>{dateDuMessage(m.created_at)}</time>
        </p>
        {m.extrait && <p className="m-0 mt-1.5 line-clamp-2 text-sm leading-relaxed text-loam-700 [overflow-wrap:anywhere]">{m.extrait}</p>}
      </div>
      {m.commentaires > 0 && (
        <span className="flex flex-none items-start gap-1 pt-0.5 text-xs text-loam-600">
          <Icon name="messagerie" size={14} />
          <span aria-hidden="true">{m.commentaires}</span>
          <span className="sr-only">{commentairesEnClair(m.commentaires)}</span>
        </span>
      )}
    </li>
  );
}
