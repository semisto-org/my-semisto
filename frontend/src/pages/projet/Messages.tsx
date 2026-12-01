import { useRef } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMessagesDuProjet, type MessageDuTableau, type MessagesDuProjet } from "../../api/projectMessages";
import { FUSEAU } from "../../lib/dates";
import { nouveauMessage, ouvrirRecording } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";

// L'onglet « Messages » d'un projet, d'après le tableau de messages v1
// (message_boards/show) : les épinglés à part, en tête, puis les messages du
// plus récent au plus ancien ; une ligne = l'auteur, le sujet, sa catégorie,
// la signature, un extrait et le nombre de commentaires. Ouvrir un message,
// en écrire un, Tâches et Documents mènent encore à la v1.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const onglet = "inline-flex min-h-11 items-center border-b-2 px-3 text-[15px] font-bold no-underline focus-visible:outline-2 focus-visible:outline-brand-600";

// « 19 juil. 2026 », à Bruxelles comme le reste de l'app.
const dateDuMessage = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: FUSEAU }).format(new Date(iso));

const commentairesEnClair = (n: number) => `${n} commentaire${n > 1 ? "s" : ""}`;

export function Messages() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const requete = useMessagesDuProjet(projetId);
  const [params, setParams] = useSearchParams();
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;

  const choisie = params.get("categorie");
  // Une catégorie qui n'existe pas (ou plus) dans ce projet ne filtre rien.
  const categorie = donnees?.categories.find((c) => String(c.id) === choisie) ?? null;
  const visibles = (donnees?.messages ?? []).filter((m) => !categorie || m.category?.id === categorie.id);
  const epingles = visibles.filter((m) => m.epingle);
  const autres = visibles.filter((m) => !m.epingle);

  const choisir = (c: number | null) => {
    const suivant = new URLSearchParams(params);
    if (c === null) suivant.delete("categorie");
    else suivant.set("categorie", String(c));
    setParams(suivant, { replace: true });
  };

  const introuvable = !valide || (requete.error instanceof ApiError && requete.error.status === 404);
  const annonce = categorie
    ? visibles.length === 0
      ? `Aucun message dans ${categorie.label}.`
      : `${visibles.length} message${visibles.length > 1 ? "s" : ""} dans ${categorie.label}.`
    : "";

  return (
    <div className="flex max-w-[1120px] flex-col gap-5 pb-10">
      <Entete donnees={donnees} titre={titre} />

      <p role="status" className="sr-only">
        {annonce}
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
          {donnees.categories.length > 0 && (
            <div role="group" aria-label="Catégories" className="flex flex-wrap items-center gap-2">
              <Filtre actif={categorie === null} onClick={() => choisir(null)}>
                Tous les messages
              </Filtre>
              {donnees.categories.map((c) => (
                <Filtre key={c.id} actif={categorie?.id === c.id} onClick={() => choisir(c.id)}>
                  {c.label}
                </Filtre>
              ))}
            </div>
          )}

          {visibles.length === 0 ? (
            <div className="rounded-2xl border border-dashed border-loam-300 px-5 py-8 text-center">
              <p className="m-0 font-bold text-loam-800">{categorie ? "Aucun message dans cette catégorie." : "Aucun message pour l'instant."}</p>
              {categorie && (
                <button type="button" onClick={() => choisir(null)} className={`${bouton} mt-2 text-brand-700 underline`}>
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

function Entete({ donnees, titre }: { donnees: MessagesDuProjet | undefined; titre: React.RefObject<HTMLHeadingElement | null> }) {
  const outils = donnees?.outils;
  const tableau = donnees?.tableau ?? null;
  const ecrire = donnees?.projet.writable && tableau;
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
          <a href={nouveauMessage(tableau.id)} className={`${bouton} gap-2 bg-brand-600 text-white no-underline`}>
            <span aria-hidden="true">+</span>Nouveau message
          </a>
        )}
      </div>
      {donnees && (
        <nav aria-label="Outils du projet" className="flex flex-wrap items-end gap-1 border-b border-loam-900/10">
          <span aria-current="page" className={`${onglet} border-brand-600 text-brand-800`}>
            Messages
          </span>
          {outils?.taches && (
            <a href={ouvrirRecording(outils.taches)} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
              Tâches
            </a>
          )}
          {outils?.documents && (
            <a href={ouvrirRecording(outils.documents)} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
              Documents
            </a>
          )}
          {tableau && (
            <a href={ouvrirRecording(tableau.id)} className="ml-auto inline-flex min-h-11 items-center px-2 text-sm text-loam-600 underline focus-visible:outline-2 focus-visible:outline-brand-600">
              Ouvrir dans l'ancienne version
            </a>
          )}
        </nav>
      )}
    </header>
  );
}

function Filtre({ actif, onClick, children }: { actif: boolean; onClick: () => void; children: React.ReactNode }) {
  return (
    <button
      type="button"
      aria-pressed={actif}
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
  const auteur = m.auteur?.name ?? "Quelqu'un";
  return (
    <li className="relative flex gap-3 border-b border-loam-900/10 pb-4 pt-5 last:border-b-0">
      <span className="flex-none">
        <Avatar name={auteur} size={40} />
      </span>
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-baseline gap-2">
          <h3 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
            <a
              href={ouvrirRecording(m.id)}
              className="text-loam-900 no-underline after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-brand-600"
            >
              {m.title}
            </a>
          </h3>
          {m.category && <span className="rounded-full bg-brand-50 px-2 py-0.5 text-xs font-bold text-brand-700 [overflow-wrap:anywhere]">{m.category.label}</span>}
          {!m.lu && (
            <>
              <span aria-hidden="true" title="Non lu" className="inline-block h-2 w-2 rounded-full bg-brand-500" />
              <span className="sr-only">(non lu)</span>
            </>
          )}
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
