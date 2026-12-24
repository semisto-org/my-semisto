import { useCallback, useEffect, useRef, useState } from "react";
import { ContenuBouton, PageHeaderActions, classesBouton } from "../../ui/Button";
import { Link, useSearchParams } from "react-router";
import { SearchInput, SegmentedControl } from "../../ui/Champs";
import { SearchSelect } from "../../ui/SearchSelect";
import { ApiError } from "../../api/client";
import { useMessagesDuCollectif, visibleParEnClair, type MessageDuCollectifEnLigne } from "../../api/hubMessages";
import { ajouterJours, dateListe, ilYa, jourDe, lundiDe, moisAnnee } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { useAnnonceDArrivee } from "../projet/annonceDArrivee";

// La section « Discussions » du collectif, hors projet (Michael, 2026-12-15), à côté
// de la Bibliothèque et des Tâches. Tous les membres actifs la lisent et y
// publient. Un message peut être restreint à des groupes : sa ligne le dit
// (« Visible par : … »). Les épinglés (par un admin) restent en tête.
//
// Filtres : le texte (au serveur, `?q=`), la catégorie et le groupe (à l'écran),
// et « En cours / Archivés » (au serveur, `?archives=1`). Les épinglés sont des
// cartes en tête ; le reste se range par période (référence de design du
// 2026-12-16 : https://claude.ai/artifact/SiuRVKqEP8U4qCw2TX2WRz).

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";
const surTitre = "m-0 flex items-center gap-1.5 text-[12px] font-black uppercase tracking-[.1em] text-texte-discret";
const carte = "rounded-carte bg-white shadow-card";

// « il y a 3 jours » dans la semaine, « 9 déc. » au-delà.
const dateDuMessage = (iso: string, aujourdhui: string) => {
  const jour = jourDe(iso);
  return jour >= ajouterJours(aujourdhui, -6) ? ilYa(iso) : dateListe(jour, aujourdhui);
};

// La liste se range par période : cette semaine, plus tôt ce mois-ci, puis mois par mois.
function parPeriode(messages: MessageDuCollectifEnLigne[], aujourdhui: string) {
  const lundi = lundiDe(aujourdhui);
  const mois = aujourdhui.slice(0, 7);
  const groupes: { titre: string; messages: MessageDuCollectifEnLigne[] }[] = [];
  for (const m of messages) {
    const jour = jourDe(m.created_at);
    const titre = jour >= lundi ? "Cette semaine" : jour.slice(0, 7) === mois ? "Plus tôt ce mois-ci" : moisAnnee(jour);
    const dernier = groupes[groupes.length - 1];
    if (dernier?.titre === titre) dernier.messages.push(m);
    else groupes.push({ titre, messages: [m] });
  }
  return groupes;
}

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
  const dansLeGroupe = (m: MessageDuCollectifEnLigne) =>
    groupe === TOUS || (groupe === OUVERTS ? m.groupes.length === 0 : m.groupes.some((g) => String(g.id) === groupe));
  const tous = (donnees?.messages ?? []).filter(dansLeGroupe);
  const visibles = tous.filter((m) => !categorie || m.category?.id === categorie.id);
  const compte = (id: number | null) => (id === null ? tous.length : tous.filter((m) => m.category?.id === id).length);
  const epingles = visibles.filter((m) => m.epingle);
  const autres = visibles.filter((m) => !m.epingle);
  const aujourdhui = jourDe(new Date());
  const periodes = parPeriode(autres, aujourdhui);
  const filtre = Boolean(q || categorie || groupe !== TOUS);

  const refus = requete.error instanceof ApiError ? requete.error : null;
  const annonce = requete.isPending || requete.isPlaceholderData || !filtre ? "" : `${messagesEnClair(visibles.length)} affiché${visibles.length > 1 ? "s" : ""}.`;

  return (
    <div className="flex max-w-page flex-col gap-7 pb-reserve-bas pt-page-haut">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <div className="flex min-w-0 flex-col gap-2">
          <h1 ref={titre} tabIndex={-1} className="m-0 text-h1-mobile font-black leading-[1.1] text-encre focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]">
            Discussions
          </h1>
          <p className="m-0 max-w-3xl text-corps text-texte-discret">Les annonces, les nouvelles et la veille du collectif, hors projet.</p>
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
          <div className="flex flex-col gap-4">
            <div role="search" className="flex flex-wrap items-center gap-2">
              <SearchInput
                id="filtre-messages-collectif"
                label="Chercher dans les messages"
                className="min-w-0 flex-1 basis-56"
                value={texte}
                onChange={(e) => {
                  setTexte(e.target.value);
                  setArrivee("");
                }}
                placeholder="Chercher un titre, un mot…"
                title="Réduit les messages : le titre et le texte."
              />
              <SegmentedControl
                label="Messages en cours ou archivés"
                valeur={archives ? "archives" : "en-cours"}
                onChange={(v) => poser("archives", v === "archives" ? "1" : "")}
                choix={[
                  { valeur: "en-cours", libelle: "En cours" },
                  { valeur: "archives", libelle: "Archivés" },
                ]}
              />
              {donnees.groupes.length > 0 && (
                <SearchSelect
                  etiquette="Visible par"
                  className="w-full sm:w-60"
                  valeur={groupe}
                  onChoisir={setGroupe}
                  options={[
                    { valeur: TOUS, libelle: "Toutes les audiences" },
                    { valeur: OUVERTS, libelle: "Ouverts à tous les membres" },
                    ...donnees.groupes.map((g) => ({ valeur: String(g.id), libelle: `Réservés à ${g.name}`, groupe: "Groupes" })),
                  ]}
                />
              )}
            </div>

            <div className="flex flex-wrap items-center gap-x-2 gap-y-2">
              <div role="group" aria-label="Catégories" className="flex flex-wrap items-center gap-2">
                <Filtre actif={categorie === null} onClick={() => setCategorieChoisie(null)} nombre={compte(null)}>
                  Toutes
                </Filtre>
                {/* Une catégorie sans message ne s'affiche pas, sauf si elle est choisie. */}
                {donnees.categories.filter((c) => c.id === categorie?.id || compte(c.id) > 0).map((c) => (
                  <Filtre key={c.id} actif={categorie?.id === c.id} onClick={() => setCategorieChoisie(String(c.id))} nombre={compte(c.id)}>
                    {c.label}
                  </Filtre>
                ))}
              </div>
              {donnees.admin && (
                <Link
                  to="/messages/categories"
                  className="ml-auto inline-flex min-h-11 items-center gap-1.5 rounded-full px-2 text-secondaire font-bold text-texte-discret no-underline hover:text-encre focus-visible:outline-2 focus-visible:outline-prune md:min-h-8"
                >
                  <Icon name="crayon" size={15} />
                  Gérer les catégories
                </Link>
              )}
            </div>
          </div>

          {visibles.length === 0 ? (
            <div className="rounded-vide bg-fond-vide px-5 py-8 text-center">
              <p className="m-0 font-bold text-encre">
                {filtre ? "Aucun message ne correspond à ces filtres." : archives ? "Aucun message archivé." : "Aucun message pour l'instant."}
              </p>
              {!filtre && !archives && (
                <p className="m-0 mt-1 text-sm text-encre-douce">
                  Publie le premier, ou range ici un message d'un projet (bouton « Déplacer vers Discussions » sur sa page).
                </p>
              )}
            </div>
          ) : (
            <>
              {epingles.length > 0 && (
                <section aria-labelledby="t-epingles" className="flex flex-col gap-3">
                  <h2 id="t-epingles" className={surTitre}>
                    <span className="text-point-miel">{EPINGLE}</span>
                    Épinglés
                  </h2>
                  <ul className="m-0 grid list-none grid-cols-1 gap-3.5 p-0 md:grid-cols-2">
                    {epingles.map((m) => (
                      <CarteEpinglee key={m.id} m={m} aujourdhui={aujourdhui} />
                    ))}
                  </ul>
                </section>
              )}
              {periodes.map((p, i) => (
                <section key={p.titre} aria-labelledby={`t-periode-${i}`} className="flex flex-col gap-3">
                  <h2 id={`t-periode-${i}`} className={surTitre}>
                    {p.titre}
                  </h2>
                  <ul className={`m-0 list-none p-1.5 ${carte}`}>
                    {p.messages.map((m) => (
                      <Ligne key={m.id} m={m} aujourdhui={aujourdhui} />
                    ))}
                  </ul>
                </section>
              ))}
            </>
          )}
        </>
      )}
    </div>
  );
}

const EPINGLE = (
  <svg aria-hidden="true" viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
    <path d="M12 17v5M9 3h6l-1 6 3 3v2H7v-2l3-3z" />
  </svg>
);

function Filtre({ actif, onClick, nombre, children }: { actif: boolean; onClick: () => void; nombre: number; children: React.ReactNode }) {
  return (
    <button
      type="button"
      aria-pressed={actif}
      onClick={onClick}
      className={`inline-flex min-h-11 items-center gap-1.5 rounded-full px-[13px] text-secondaire font-bold [overflow-wrap:anywhere] md:min-h-8 focus-visible:outline-2 focus-visible:outline-prune ${actif ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/14 hover:ring-prune/40"}`}
    >
      {children}
      <span className={`text-[12px] ${actif ? "text-white/75" : "text-texte-discret"}`}>
        <span className="sr-only">, </span>
        {nombre}
        <span className="sr-only"> {nombre > 1 ? "messages" : "message"}</span>
      </span>
    </button>
  );
}

// La pastille d'un message réservé à des groupes : un cadenas et leurs noms, en
// gris discret (le jaune reste pour ce qui demande une action).
export function PastilleRestreinte({ groupes }: { groupes: { id: number; name: string }[] }) {
  const texte = visibleParEnClair(groupes);
  if (!texte) return null;
  return (
    <span className="inline-flex flex-none items-center gap-1 whitespace-nowrap text-encre-douce">
      <Icon name="cadenas" size={13} />
      {texte}
    </span>
  );
}

function PastilleCategorie({ label }: { label: string }) {
  return <span className="flex-none rounded-full bg-tuile-lavande px-2 py-px text-[12px] font-bold text-prune">{label}</span>;
}

function CarteEpinglee({ m, aujourdhui }: { m: MessageDuCollectifEnLigne; aujourdhui: string }) {
  const auteur = m.auteur?.name ?? "Quelqu'un";
  return (
    <li className={`relative flex flex-col gap-2 px-[22px] py-5 transition-shadow hover:shadow-card-hover ${carte}`}>
      <p className="m-0 flex flex-wrap items-center gap-2 text-[12px] text-texte-discret">
        <span aria-hidden="true">
          <Avatar name={auteur} size={22} />
        </span>
        <span>
          {auteur} · <time dateTime={m.created_at}>{dateDuMessage(m.created_at, aujourdhui)}</time>
        </span>
        <span className="ml-auto flex flex-wrap items-center gap-2">
          <PastilleRestreinte groupes={m.groupes} />
          {m.category && <PastilleCategorie label={m.category.label} />}
        </span>
      </p>
      <h3 className="m-0 text-[17px] font-black leading-snug [overflow-wrap:anywhere]">
        <Lien m={m} />
      </h3>
      {m.extrait && <p className="m-0 line-clamp-2 text-sm leading-relaxed text-encre-douce [overflow-wrap:anywhere]">{m.extrait}</p>}
    </li>
  );
}

// Le lien du titre couvre toute la carte ou toute la ligne.
function Lien({ m }: { m: MessageDuCollectifEnLigne }) {
  return (
    <Link
      to={`/messages/${m.id}`}
      className="text-inherit no-underline after:absolute after:inset-0 after:rounded-[inherit] after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune"
    >
      {m.title}
      {!m.lu && <span className="sr-only"> (non lu)</span>}
    </Link>
  );
}

function Ligne({ m, aujourdhui }: { m: MessageDuCollectifEnLigne; aujourdhui: string }) {
  const auteur = m.auteur?.name ?? "Quelqu'un";
  return (
    <li className="relative grid grid-cols-[8px_36px_minmax(0,1fr)] items-center gap-x-3 rounded-2xl py-3.5 pl-2.5 pr-4 hover:bg-survol-liste md:grid-cols-[8px_40px_minmax(0,1fr)_auto]">
      <span aria-hidden="true" className={`h-2 w-2 rounded-full ${m.lu ? "" : "bg-prune"}`} />
      <span aria-hidden="true" className="flex">
        <Avatar name={auteur} size={40} />
      </span>
      <div className="flex min-w-0 flex-col gap-1">
        <h3 className={`m-0 truncate text-base leading-snug ${m.lu ? "font-bold text-encre-douce" : "font-black text-encre"}`}>
          <Lien m={m} />
        </h3>
        <p className="m-0 flex min-w-0 flex-wrap items-center gap-x-2 gap-y-1 text-[13px] text-texte-discret md:flex-nowrap">
          <span className="flex-none">
            {auteur} · <time dateTime={m.created_at}>{dateDuMessage(m.created_at, aujourdhui)}</time>
          </span>
          {m.category && <PastilleCategorie label={m.category.label} />}
          <PastilleRestreinte groupes={m.groupes} />
          {m.extrait && <span className="hidden min-w-0 truncate text-filet-champ md:inline">{m.extrait}</span>}
        </p>
      </div>
      {m.commentaires > 0 && (
        <span className="col-start-3 flex items-center gap-1 text-[13px] text-texte-discret md:col-start-auto">
          <Icon name="messagerie" size={15} />
          <span aria-hidden="true">{m.commentaires}</span>
          <span className="sr-only">{commentairesEnClair(m.commentaires)}</span>
        </span>
      )}
    </li>
  );
}
