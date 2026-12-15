import { useCallback, useEffect, useRef, useState } from "react";
import { ContenuBouton, PageHeaderActions, classesBouton } from "../../ui/Button";
import { Link, useSearchParams } from "react-router";
import { SearchInput } from "../../ui/Champs";
import { SearchSelect } from "../../ui/SearchSelect";
import { ApiError } from "../../api/client";
import { useMessagesDuCollectif, visibleParEnClair, type MessageDuCollectifEnLigne } from "../../api/hubMessages";
import { FUSEAU } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { useAnnonceDArrivee } from "../projet/annonceDArrivee";

// La section « Messages » du collectif, hors projet (Michael, 2026-12-15), à côté
// de la Bibliothèque et des Tâches. Tous les membres actifs la lisent et y
// publient. Un message peut être restreint à des groupes : sa ligne le dit
// (« Visible par : … »). Les épinglés (par un admin) restent en tête.
//
// Filtres : le texte (au serveur, `?q=`), la catégorie et le groupe (à l'écran),
// et « Messages archivés » (au serveur, `?archives=1`).

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";

const dateDuMessage = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: FUSEAU }).format(new Date(iso));

const commentairesEnClair = (n: number) => `${n} commentaire${n > 1 ? "s" : ""}`;
const messagesEnClair = (n: number) => `${n} message${n > 1 ? "s" : ""}`;

// Le filtre de groupe : tous, ouverts à tous, ou ceux qui visent un groupe.
const TOUS = "";
const OUVERTS = "ouverts";

export function MessagesDuCollectif() {
  const [params, setParams] = useSearchParams();
  const q = (params.get("q") ?? "").trim();
  const archives = params.get("archives") === "1";
  const requete = useMessagesDuCollectif({ q, archives });
  const [texte, setTexte] = useState(() => params.get("q") ?? "");
  const poser = useCallback(
    (cle: string, valeur: string) =>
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
    const minuteur = window.setTimeout(() => poser("q", texte.trim()), 300);
    return () => window.clearTimeout(minuteur);
  }, [texte, q, poser]);

  const titre = useRef<HTMLHeadingElement>(null);
  const [arrivee, setArrivee] = useState("");
  const annoncerArrivee = useCallback((t: string) => setArrivee(t), []);
  const donnees = requete.data;
  useAnnonceDArrivee(Boolean(donnees), titre, annoncerArrivee);

  const [categorieChoisie, setCategorieChoisie] = useState<string | null>(() => params.get("categorie"));
  const [groupe, setGroupe] = useState<string>(TOUS);
  const categorie = donnees?.categories.find((c) => String(c.id) === categorieChoisie) ?? null;
  const visibles = (donnees?.messages ?? []).filter(
    (m) =>
      (!categorie || m.category?.id === categorie.id) &&
      (groupe === TOUS || (groupe === OUVERTS ? m.groupes.length === 0 : m.groupes.some((g) => String(g.id) === groupe))),
  );
  const epingles = visibles.filter((m) => m.epingle);
  const autres = visibles.filter((m) => !m.epingle);
  const filtre = Boolean(q || categorie || groupe !== TOUS);

  const refus = requete.error instanceof ApiError ? requete.error : null;
  const annonce = requete.isPending || requete.isPlaceholderData || !filtre ? "" : `${messagesEnClair(visibles.length)} affiché${visibles.length > 1 ? "s" : ""}.`;

  return (
    <div className="flex max-w-page flex-col gap-sections pb-reserve-bas pt-page-haut">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <div className="flex min-w-0 flex-col gap-3">
          <h1 ref={titre} tabIndex={-1} className="m-0 text-h1-mobile font-black leading-[1.1] text-encre focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]">
            Messages
          </h1>
          <p className="m-0 max-w-3xl text-corps text-texte-discret">Les messages du collectif, hors projet. Chaque membre actif les lit, sauf ceux réservés à certains groupes.</p>
        </div>
        {donnees?.projet.writable && (
          <PageHeaderActions>
            <Link to="/messages/new" className={classesBouton("create", true)}>
              <ContenuBouton variante="create" enTete>
                Nouveau message
              </ContenuBouton>
            </Link>
          </PageHeaderActions>
        )}
      </header>

      <p role="status" className="sr-only">
        {arrivee || annonce}
      </p>

      {refus && [403, 404].includes(refus.status) ? (
        <p className="m-0 text-encre-douce">Cette section est réservée aux membres actifs du collectif.</p>
      ) : requete.isPending ? (
        <p role="status" className="text-texte-discret">
          Chargement des messages…
        </p>
      ) : requete.isError || !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les messages.</p>
          <button type="button" onClick={() => void requete.refetch()} className={`${bouton} bg-vert-action text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <>
          <div role="search" className="flex flex-wrap items-center gap-2">
            <SearchInput
              id="filtre-messages-collectif"
              label="Filtrer les messages"
              className="min-w-0 flex-1 basis-48"
              value={texte}
              onChange={(e) => {
                setTexte(e.target.value);
                setArrivee("");
              }}
              placeholder="Filtrer…"
              title="Réduit les messages : le titre et le texte."
            />
            {donnees.groupes.length > 0 && (
              <SearchSelect
                etiquette="Visible par"
                className="w-full sm:w-64"
                valeur={groupe}
                onChoisir={setGroupe}
                options={[
                  { valeur: TOUS, libelle: "Tous les messages" },
                  { valeur: OUVERTS, libelle: "Ouverts à tous les membres" },
                  ...donnees.groupes.map((g) => ({ valeur: String(g.id), libelle: `Réservés à ${g.name}`, groupe: "Groupes" })),
                ]}
              />
            )}
          </div>

          <div role="group" aria-label="Catégories" className="flex flex-wrap items-center gap-2">
            <Filtre actif={categorie === null} onClick={() => setCategorieChoisie(null)}>
              Toutes les catégories
            </Filtre>
            {donnees.categories.map((c) => (
              <Filtre key={c.id} actif={categorie?.id === c.id} onClick={() => setCategorieChoisie(String(c.id))}>
                {c.label}
              </Filtre>
            ))}
            {donnees.admin && (
              <Link
                to="/messages/categories"
                className="inline-flex min-h-11 items-center rounded-full px-3 text-sm font-bold text-encre-douce no-underline hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
              >
                Modifier les catégories…
              </Link>
            )}
          </div>

          {visibles.length === 0 ? (
            <div className="rounded-2xl border border-dashed border-encre/20 px-5 py-8 text-center">
              <p className="m-0 font-bold text-encre">
                {filtre ? "Aucun message ne correspond à ces filtres." : archives ? "Aucun message archivé." : "Aucun message pour l'instant."}
              </p>
              {!filtre && !archives && (
                <p className="m-0 mt-1 text-sm text-encre-douce">
                  Publie le premier, ou range ici un message d'un projet (bouton « Déplacer vers Messages » sur sa page).
                </p>
              )}
            </div>
          ) : (
            <>
              {epingles.length > 0 && (
                <section aria-labelledby="t-epingles" className="rounded-xl border border-ton-attention/20 bg-tuile-ble/60 px-4 pb-2 pt-4">
                  <h2 id="t-epingles" className="m-0 text-sm font-bold text-ton-attention">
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

          <p className="m-0">
            <button
              type="button"
              onClick={() => poser("archives", archives ? "" : "1")}
              className="inline-flex min-h-11 items-center text-sm font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune"
            >
              {archives ? "Revenir aux messages en cours" : "Voir les messages archivés"}
            </button>
          </p>
        </>
      )}
    </div>
  );
}

function Filtre({ actif, onClick, children }: { actif: boolean; onClick: () => void; children: React.ReactNode }) {
  return (
    <button
      type="button"
      aria-pressed={actif}
      onClick={onClick}
      className={`inline-flex min-h-11 items-center rounded-full px-4 text-secondaire font-bold [overflow-wrap:anywhere] md:min-h-8 focus-visible:outline-2 focus-visible:outline-prune ${actif ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/14 hover:ring-prune/40"}`}
    >
      {children}
    </button>
  );
}

function Liste({ messages }: { messages: MessageDuCollectifEnLigne[] }) {
  return (
    <ul className="m-0 list-none p-0">
      {messages.map((m) => (
        <Ligne key={m.id} m={m} />
      ))}
    </ul>
  );
}

// La pastille d'un message réservé à des groupes : un cadenas et leurs noms.
export function PastilleRestreinte({ groupes }: { groupes: { id: number; name: string }[] }) {
  const texte = visibleParEnClair(groupes);
  if (!texte) return null;
  return (
    <span className="inline-flex items-center gap-1 rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-bold text-ton-attention [overflow-wrap:anywhere]">
      <svg aria-hidden="true" viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
        <path d="M7 11V8a5 5 0 0 1 10 0v3M5 11h14v10H5z" />
      </svg>
      {texte}
    </span>
  );
}

function Ligne({ m }: { m: MessageDuCollectifEnLigne }) {
  const auteur = m.auteur?.name ?? "Quelqu'un";
  return (
    <li className="relative flex gap-3 border-b border-encre/10 pb-4 pt-5 last:border-b-0">
      <span aria-hidden="true" className="flex-none">
        <Avatar name={auteur} size={40} />
      </span>
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-baseline gap-2">
          <h3 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
            <Link
              to={`/messages/${m.id}`}
              className="text-encre no-underline after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune"
            >
              {m.title}
              {!m.lu && <span className="sr-only"> (non lu)</span>}
            </Link>
          </h3>
          {m.category && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune [overflow-wrap:anywhere]">{m.category.label}</span>}
          <PastilleRestreinte groupes={m.groupes} />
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
