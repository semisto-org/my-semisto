import { useCallback, useEffect, useRef, useState } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { SearchInput } from "../../ui/Champs";
import { Breadcrumb } from "../../ui/Navigation";
import { ApiError } from "../../api/client";
import { useMessagesDuProjet, type MessageDuTableau, type MessagesDuProjet } from "../../api/projectMessages";
import { useRangerDansLesMessages } from "../../api/hubMessages";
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
// `?categorie=` à l'arrivée) : changer de filtre n'est pas une navigation. Le
// filtre « Filtrer… » (titre et corps, épinglés compris) vit dans l'adresse
// (`?q=`, remplacée sans empiler d'historique) et se fait au serveur, comme
// en v1. Le tri serveur reste le défaut « message le plus récent » (pas de
// contrôle à l'écran). « Modifier les catégories… » ouvre l'écran des catégories du projet.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";
const onglet =
  "-mb-px inline-flex min-h-11 items-center border-b-[3px] px-0 text-corps font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";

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
  const q = (params.get("q") ?? "").trim();
  // Default server sort: most recent message (no UI control).
  const requete = useMessagesDuProjet(projetId, tableauDemande, { q });
  // Ce qui est tapé ; l'adresse (donc la requête) le suit 300 ms après la dernière frappe.
  const [texte, setTexte] = useState(() => params.get("q") ?? "");
  const poserQ = useCallback(
    (valeur: string) =>
      setParams(
        (av) => {
          const suite = new URLSearchParams(av);
          if (valeur) suite.set("q", valeur);
          else suite.delete("q");
          return suite;
        },
        { replace: true },
      ),
    [setParams],
  );
  useEffect(() => {
    if (texte.trim() === q) return;
    const minuteur = window.setTimeout(() => poserQ(texte.trim()), 300);
    return () => window.clearTimeout(minuteur);
  }, [texte, q, poserQ]);
  const effacerFiltre = () => {
    setTexte("");
    setAChoisi(true);
    poserQ("");
    setFocusFiltre(true);
  };
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  // « Déplacer vers Messages… » : null hors choix, sinon les messages cochés.
  const [selection, setSelection] = useState<Set<number> | null>(null);
  const [erreurDeplacement, setErreurDeplacement] = useState<string | null>(null);
  const ranger = useRangerDansLesMessages(projetId);
  const basculer = (mid: number) =>
    setSelection((av) => {
      const suite = new Set(av ?? []);
      if (suite.has(mid)) suite.delete(mid);
      else suite.add(mid);
      return suite;
    });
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
    <div className="flex max-w-[1008px] flex-col gap-5 pb-10">
      <Entete donnees={donnees} titre={titre} annoncer={annoncerArrivee} />

      <p role="status" className="sr-only">
        {arrivee || annonce}
      </p>

      {introuvable ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projets" className="font-bold text-prune underline">
            Voir les projets
          </Link>
        </p>
      ) : requete.isPending ? (
        <p role="status" className="text-texte-discret">
          Chargement des messages…
        </p>
      ) : requete.isError || !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les messages.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-vert-action text-white`}>
            Réessayer
          </button>
        </div>
      ) : donnees.tableau === null ? (
        <p className="m-0 text-encre-douce">Ce projet n'a pas de tableau de messages.</p>
      ) : (
        <>
          {donnees.brouillons.length > 0 && (
            <Brouillons brouillons={donnees.brouillons} lien={(b) => `/projets/${projetId}/messages/nouveau?tableau=${donnees.tableau!.id}&brouillon=${b}`} />
          )}

          <div role="search" className="flex flex-wrap items-center gap-2">
            <SearchInput
              id="filtre-messages"
              label="Filtrer les messages"
              className="min-w-0 flex-1 basis-48"
              value={texte}
              onChange={(e) => {
                setTexte(e.target.value);
                setAChoisi(true);
                setArrivee("");
              }}
              placeholder="Filtrer…"
              title="Réduit les messages de ce tableau : le titre et le texte."
            />
            {donnees.projet.writable && !selection && (
              <button type="button" onClick={() => setSelection(new Set())} className={`${bouton} bg-white text-encre ring-1 ring-inset ring-prune/40`}>
                Déplacer vers Messages…
              </button>
            )}
          </div>

          {selection && (
            <BarreDeDeplacement
              nombre={selection.size}
              envoi={ranger.isPending}
              erreur={erreurDeplacement}
              annuler={() => {
                setSelection(null);
                setErreurDeplacement(null);
              }}
              deplacer={() => {
                if (selection.size === 0 || ranger.isPending) return;
                const n = selection.size;
                ranger.mutate(
                  { recordingIds: [...selection], hubId: donnees.projet.hub_id },
                  {
                    onSuccess: () => {
                      setSelection(null);
                      setErreurDeplacement(null);
                      annoncerArrivee(n === 1 ? "1 message déplacé vers la section Messages." : `${n} messages déplacés vers la section Messages.`);
                    },
                    onError: () => setErreurDeplacement("Les messages n'ont pas pu être déplacés. Aucun n'a bougé."),
                  },
                );
              }}
            />
          )}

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
                  className="inline-flex min-h-11 items-center rounded-full px-3 text-sm font-bold text-encre-douce no-underline hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
                >
                  Modifier les catégories…
                </Link>
              )}
            </div>
          )}

          {visibles.length === 0 ? (
            <div className="rounded-2xl border border-dashed border-encre/20 px-5 py-8 text-center">
              <p className="m-0 font-bold text-encre">
                {q ? `Aucun message ne correspond à « ${q} ».` : categorie ? "Aucun message dans cette catégorie." : "Aucun message pour l'instant."}
              </p>
              {q && (
                <button type="button" onClick={effacerFiltre} className={`${bouton} mt-2 text-prune underline`}>
                  Effacer le filtre
                </button>
              )}
              {categorie && (
                <button type="button" onClick={() => choisir(null, { rendreFocus: true })} className={`${bouton} mt-2 text-prune underline`}>
                  Voir tous les messages
                </button>
              )}
            </div>
          ) : (
            <>
              {epingles.length > 0 && (
                <section aria-labelledby="t-epingles" className="rounded-xl border border-ton-attention/20 bg-tuile-ble/60 px-4 pb-2 pt-4">
                  <h2 id="t-epingles" className="m-0 text-sm font-bold text-ton-attention">
                    Épinglés
                  </h2>
                  <Liste messages={epingles} selection={selection} basculer={basculer} />
                </section>
              )}
              {autres.length > 0 && (
                <section aria-labelledby="t-messages">
                  <h2 id="t-messages" className="sr-only">
                    Messages
                  </h2>
                  <Liste messages={autres} selection={selection} basculer={basculer} />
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
      <Breadcrumb items={[{ libelle: "Projets", to: "/projets" }, ...(donnees ? [{ libelle: donnees.projet.name, to: `/projets/${donnees.projet.id}` }] : [])]} />
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={titre} tabIndex={-1} className="m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre [overflow-wrap:anywhere] focus:outline-none">
          {donnees?.projet.name ?? "Messages"}
        </h1>
        {ecrire && (
          <Link
            to={`${base}/nouveau${tableaux[0]?.id === tableau.id ? "" : `?tableau=${tableau.id}`}`}
            className={`${bouton} gap-2 bg-vert-action text-white no-underline hover:bg-vert-action-fort`}
          >
            <span aria-hidden="true">+</span>Nouveau message
          </Link>
        )}
      </div>
      {donnees && (
        <nav aria-label="Outils du projet" className="mt-2 flex flex-wrap items-end gap-x-7 border-b border-encre/12">
          <Link to={`/projets/${donnees.projet.id}`} className={`${onglet} border-transparent text-texte-discret hover:text-encre`}>
            Accueil du projet
          </Link>
          {onglets.map((o) => {
            const courant = tableaux.length <= 1 || o.id === tableau?.id;
            return (
              <Link
                key={o.id}
                to={o.to}
                aria-current={courant ? "page" : undefined}
                className={`${onglet} [overflow-wrap:anywhere] ${courant ? "border-prune text-encre" : "border-transparent text-texte-discret hover:text-encre"}`}
              >
                {o.title}
              </Link>
            );
          })}
          {outils?.taches && (
            <Link to={`/projets/${projetId}/taches`} className={`${onglet} border-transparent text-texte-discret hover:text-encre`}>
              Tâches
            </Link>
          )}
          {outils?.documents && (
            <Link to={`/projets/${projetId}/documents`} className={`${onglet} border-transparent text-texte-discret hover:text-encre`}>
              Documents
            </Link>
          )}
        </nav>
      )}
      {donnees && tableau && <GestesDeLOutil recordingId={tableau.id} hubId={donnees.projet.hub_id} annoncer={annoncer} />}
    </header>
  );
}

// Chaque brouillon se reprend dans le composeur v2 de ce tableau.
function Brouillons({ brouillons, lien }: { brouillons: MessagesDuProjet["brouillons"]; lien: (id: number) => string }) {
  return (
    <section aria-labelledby="t-brouillons" className="rounded-xl border border-prune/20 bg-tuile-lavande/50 px-4 py-3">
      <h2 id="t-brouillons" className="m-0 text-sm font-bold text-prune">
        Continuer la rédaction…
      </h2>
      <ul className="m-0 mt-1 list-none p-0">
        {brouillons.map((b) => (
          <li key={b.id} className="flex flex-wrap items-baseline gap-x-2">
            <Link
              to={lien(b.id)}
              aria-describedby={b.extrait ? `brouillon-${b.id}-extrait` : undefined}
              className="inline-flex min-h-11 items-center text-sm font-bold text-prune [overflow-wrap:anywhere] hover:text-encre focus-visible:outline-2 focus-visible:outline-prune">
              {b.title ?? "Brouillon sans titre"}
            </Link>
            {b.publish_at && <span className="text-xs text-prune">Publication le {datePublication(b.publish_at)}</span>}
            {b.extrait && <span id={`brouillon-${b.id}-extrait`} className="line-clamp-1 min-w-0 text-xs text-texte-discret [overflow-wrap:anywhere]">{b.extrait}</span>}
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
      className={`inline-flex min-h-11 items-center rounded-full px-4 text-secondaire font-bold [overflow-wrap:anywhere] md:min-h-8 focus-visible:outline-2 focus-visible:outline-prune ${actif ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/14 hover:ring-prune/40"}`}
    >
      {children}
    </button>
  );
}

// Choisir les messages à ranger dans la section Messages du collectif : tout ou rien.
function BarreDeDeplacement({ nombre, envoi, erreur, annuler, deplacer }: { nombre: number; envoi: boolean; erreur: string | null; annuler: () => void; deplacer: () => void }) {
  return (
    <div role="region" aria-label="Déplacer vers Messages" className="flex flex-col gap-2 rounded-xl bg-tuile-lavande/60 px-4 py-3">
      <p className="m-0 text-sm text-encre">
        Coche les messages à déplacer vers la section Messages du collectif. Ils y seront visibles par tous les membres actifs, avec leurs commentaires ; leurs anciens liens y mèneront.
      </p>
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" aria-disabled={nombre === 0 || envoi || undefined} onClick={deplacer} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {nombre === 0 ? "Déplacer" : nombre === 1 ? "Déplacer 1 message" : `Déplacer ${nombre} messages`}
        </button>
        <button type="button" onClick={annuler} className={`${bouton} text-encre-douce`}>
          Annuler
        </button>
      </div>
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}

function Liste({ messages, selection, basculer }: { messages: MessageDuTableau[]; selection: Set<number> | null; basculer: (id: number) => void }) {
  return (
    <ul className="m-0 list-none p-0">
      {messages.map((m) => (
        <Ligne key={m.id} m={m} coche={selection ? selection.has(m.id) : null} basculer={() => basculer(m.id)} />
      ))}
    </ul>
  );
}

function Ligne({ m, coche, basculer }: { m: MessageDuTableau; coche: boolean | null; basculer: () => void }) {
  const { id: projetId } = useParams();
  const auteur = m.auteur?.name ?? "Quelqu'un";
  return (
    <li className="relative flex gap-3 border-b border-encre/10 pb-4 pt-5 last:border-b-0">
      {coche !== null && (
        <span className="relative z-10 flex flex-none items-start pt-2">
          <input type="checkbox" checked={coche} onChange={basculer} aria-label={`Choisir « ${m.title} »`} className="h-5 w-5 accent-prune" />
        </span>
      )}
      <span aria-hidden="true" className="flex-none">
        <Avatar name={auteur} size={40} />
      </span>
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-baseline gap-2">
          <h3 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
            <Link
              to={`/projets/${projetId}/messages/${m.id}`}
              className="text-encre no-underline after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune"
            >
              {m.title}
              {!m.lu && <span className="sr-only"> (non lu)</span>}
            </Link>
          </h3>
          {m.category && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune [overflow-wrap:anywhere]">{m.category.label}</span>}
          {!m.lu && <span aria-hidden="true" className="inline-block h-2 w-2 rounded-full bg-prune" />}
        </div>
        <p className="m-0 mt-0.5 text-xs text-texte-discret [overflow-wrap:anywhere]">
          {auteur} · <time dateTime={m.created_at}>{dateDuMessage(m.created_at)}</time>
        </p>
        {m.extrait && <p className="m-0 mt-1.5 line-clamp-2 text-sm leading-relaxed text-encre-douce [overflow-wrap:anywhere]">{m.extrait}</p>}
      </div>
      {m.commentaires > 0 && (
        <span className="flex flex-none items-start gap-1 pt-0.5 text-xs text-texte-discret">
          <Icon name="messagerie" size={14} />
          <span aria-hidden="true">{m.commentaires}</span>
          <span className="sr-only">{commentairesEnClair(m.commentaires)}</span>
        </span>
      )}
    </li>
  );
}
