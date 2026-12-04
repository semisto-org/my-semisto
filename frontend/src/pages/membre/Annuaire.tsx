import { useDeferredValue, useEffect, useMemo, useRef, useState } from "react";
import { Link, Outlet, useMatch, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useAnnuaire, type CarteMembre } from "../../api/directory";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { CarteAnnuaire, Epingle } from "./CarteAnnuaire";
import { BoutonCompetence, Etincelle, Trait } from "./FicheMembre";
import { InvitationAnnuaire } from "./InvitationAnnuaire";
import "../../styles/annuaire.css";
import alisma from "../../../../app/assets/images/my_semisto/alisma.webp";

// L'annuaire de l'Espace Membre v2, d'après l'écran My Semisto
// (my_semisto/directory/show.html.erb et my_semisto_directory_controller.js) :
// l'en-tête (membres, communes), l'invitation à s'y ajouter, les visages A→Z ou
// la carte par commune, la recherche (prénom, commune, compétence, bio) et le
// filtre par compétence, qui filtrent les deux vues. La fiche d'un membre
// s'ouvre par-dessus (route enfant /member/directory/:id, FicheMembre).

export type ContexteAnnuaire = {
  competence: string | null;
  basculerCompetence: (cle: string, libelle: string) => void;
};

const recherche = (m: CarteMembre) => [m.nom, m.ville, m.bio, m.competences.join(" ")].join(" ").toLowerCase();

export function Annuaire() {
  const annuaire = useAnnuaire();
  const titre = useRef<HTMLHeadingElement>(null);
  const filtreActif = useRef<HTMLButtonElement>(null);
  const champ = useRef<HTMLInputElement>(null);
  const puces = useRef(new Map<string, HTMLButtonElement>());
  // « Retirer le filtre » disparaît sous le doigt : le focus va à la compétence
  // populaire qu'il portait, sinon au champ de recherche.
  const filtreRetire = useRef<string | null>(null);
  // La fiche ouverte par-dessus (route enfant) : le parent ne voit pas ses paramètres.
  const id = useMatch("/member/directory/:id")?.params.id;
  const naviguer = useNavigate();
  const [vue, setVue] = useState<"visages" | "carte">("visages");
  const [carteOuverte, setCarteOuverte] = useState(false);
  const [texte, setTexte] = useState("");
  const cherche = useDeferredValue(texte.trim());
  const q = cherche.toLowerCase();
  const [competence, setCompetence] = useState<{ cle: string; libelle: string } | null>(null);
  const d = annuaire.data;

  const refus = annuaire.error instanceof ApiError ? annuaire.error : null;
  const cleFocus = d ? "annuaire" : refus?.status === 404 ? "sans-fiche" : refus?.status === 403 ? "reserve" : annuaire.isError ? "erreur" : null;
  useFocusALArrivee(id ? null : cleFocus, titre);

  const visibles = useMemo(
    () => (d?.membres ?? []).filter((m) => (!q || recherche(m).includes(q)) && (!competence || m.competences.some((c) => c.toLowerCase() === competence.cle))),
    [d, q, competence],
  );

  const groupes = useMemo(() => {
    const par = new Map<string, CarteMembre[]>();
    visibles.forEach((m) => {
      if (!par.has(m.lettre)) par.set(m.lettre, []);
      par.get(m.lettre)!.push(m);
    });
    return [...par.entries()].sort(([a], [b]) => (a === "#" ? 1 : b === "#" ? -1 : a.localeCompare(b)));
  }, [visibles]);

  const basculerCompetence = (cle: string, libelle: string) => {
    const retire = competence?.cle === cle;
    setCompetence(retire ? null : { cle, libelle });
    // Depuis la fiche, on la ferme pour révéler la liste filtrée ; quand la
    // compétence s'ajoute, le focus va au filtre actif (« Retirer le filtre »).
    if (id) {
      naviguer("/member/directory", { preventScrollReset: true });
      if (!retire) window.setTimeout(() => filtreActif.current?.focus(), 0);
    }
  };

  const montrer = (v: "visages" | "carte") => {
    setVue(v);
    if (v === "carte") setCarteOuverte(true);
  };

  const contexte: ContexteAnnuaire = { competence: competence?.cle ?? null, basculerCompetence };

  // La fiche (route enfant) reste au même endroit de l'arbre pendant que
  // l'annuaire charge puis s'affiche : elle ne se remonte pas.
  useEffect(() => {
    if (competence || filtreRetire.current === null) return;
    const cle = filtreRetire.current;
    filtreRetire.current = null;
    (puces.current.get(cle) ?? champ.current)?.focus();
  }, [competence]);

  if (!d)
    return (
      <div data-testid="annuaire">
        <div className="flex max-w-2xl flex-col gap-4 pb-10">
          <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
            Annuaire
          </h1>
          {annuaire.isPending ? (
            <p role="status" className="m-0 text-loam-600">
              Chargement de l'annuaire…
            </p>
          ) : refus?.status === 404 ? (
            <p className="m-0 rounded-2xl border border-loam-900/10 bg-white p-5 text-loam-700">
              Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.
            </p>
          ) : refus?.status === 403 ? (
            <p className="m-0 rounded-2xl border border-loam-900/10 bg-white p-5 text-loam-700" data-testid="dir-reserve">
              L'annuaire est réservé aux membres de l'association.{" "}
              <a href="/my/designs" className="font-semibold text-brand-700 underline">
                Voir mes designs
              </a>
            </p>
          ) : (
            <div role="alert" className="flex flex-wrap items-center gap-3">
              <p className="m-0">Impossible de charger l'annuaire.</p>
              <button
                type="button"
                onClick={() => void annuaire.refetch()}
                className="inline-flex min-h-11 items-center rounded-lg bg-brand-600 px-4 text-[15px] font-bold text-white focus-visible:outline-2 focus-visible:outline-brand-600"
              >
                Réessayer
              </button>
            </div>
          )}
        </div>
        <Outlet context={contexte} />
      </div>
    );

  const filtre = q || competence;
  const nomDuFiltre = [cherche && `« ${cherche} »`, competence && `« ${competence.libelle} »`].filter(Boolean).join(" et ");

  return (
    <div data-testid="annuaire">
      <div className="pb-10">
        <section className="mp-hero" data-testid="dir-entete">
          <div className="mp-hero__text">
            <p className="mh-eyebrow">
              <span data-testid="dir-stat-members">{d.stats.membres <= 1 ? `${d.stats.membres} membre` : `${d.stats.membres} membres`}</span>
              <span aria-hidden="true"> · </span>
              <span data-testid="dir-stat-cities">{d.stats.communes <= 1 ? `${d.stats.communes} commune` : `${d.stats.communes} communes`}</span>
            </p>
            <h1 ref={titre} tabIndex={-1} className="mp-hero__title focus:outline-none">
              Notre annuaire de la forêt comestible
            </h1>
            <p className="mp-hero__lead">Qui plante près de chez toi ? Qui sait greffer ? Mettons-nous en lien pour créer un réseau de compétences.</p>
          </div>
          <img src={alisma} alt="" className="mp-hero__pic" width={210} height={262} />
        </section>

        <InvitationAnnuaire ouverte={d.invitation_annuaire} />

        <div className="mt-6 flex flex-wrap items-center justify-between gap-4">
          <div className="an-toggle" role="group" aria-label="Choisir l'affichage">
            <button type="button" aria-pressed={vue === "visages"} onClick={() => montrer("visages")} data-testid="dir-view-list">
              <Trait d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01" taille={16} />
              Visages
            </button>
            <button type="button" aria-pressed={vue === "carte"} onClick={() => montrer("carte")} data-testid="dir-view-map">
              <Trait d="M9 4 3 6v14l6-2 6 2 6-2V4l-6 2-6-2zM9 4v14M15 6v14" taille={16} />
              Carte
            </button>
          </div>
        </div>

        {d.membres.length > 0 && (
          <>
            <div className="relative mt-5">
              <span className="pointer-events-none absolute left-3.5 top-1/2 -translate-y-1/2 text-[var(--mh-ink-50)]">
                <Trait d="M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16zM21 21l-4.35-4.35" taille={18} />
              </span>
              <input
                type="search"
                className="an-search"
                placeholder="Prénom, compétence, commune…"
                aria-label="Rechercher un membre"
                ref={champ}
                value={texte}
                onChange={(e) => setTexte(e.target.value)}
                data-testid="dir-search"
              />
            </div>

            {d.populaires.length > 1 && (
              <div className="mt-5" data-testid="dir-popular-skills">
                <h2 className="m-0 text-xs font-semibold uppercase tracking-wide text-[var(--mh-ink-50)]">Compétences populaires</h2>
                <div className="mt-2 flex flex-wrap gap-2">
                  {d.populaires.map((p) => (
                    <button
                      key={p.cle}
                      ref={(el) => {
                        if (el) puces.current.set(p.cle, el);
                        else puces.current.delete(p.cle);
                      }}
                      type="button"
                      className="an-chip"
                      aria-pressed={competence?.cle === p.cle}
                      title={`Filtrer par la compétence « ${p.libelle} »`}
                      onClick={() => basculerCompetence(p.cle, p.libelle)}
                    >
                      <Etincelle taille={13} />
                      <span>{p.libelle}</span>
                      <span className="an-chip__count">
                        {p.nombre}
                        <span className="sr-only"> {p.nombre <= 1 ? "membre" : "membres"}</span>
                      </span>
                    </button>
                  ))}
                </div>
              </div>
            )}

            {competence && (
              <div className="mt-4 flex flex-wrap items-center gap-2" data-testid="dir-active-filter">
                <span className="text-sm text-[var(--mh-ink-50)]">Compétence :</span>
                <button
                  ref={filtreActif}
                  type="button"
                  className="an-pill"
                  aria-label={`Retirer le filtre : ${competence.libelle}`}
                  onClick={() => {
                    filtreRetire.current = competence.cle;
                    setCompetence(null);
                  }}
                  data-testid="dir-filter-clear"
                >
                  <span>{competence.libelle}</span>
                  <Trait d="M18 6 6 18M6 6l12 12" taille={14} />
                </button>
              </div>
            )}
          </>
        )}

        {/* Le nombre de résultats, dit à chaque filtre. */}
        <p role="status" className="sr-only" data-testid="dir-count">
          {filtre ? `${visibles.length} ${visibles.length <= 1 ? "membre" : "membres"} pour ${nomDuFiltre}` : ""}
        </p>

        <div hidden={vue !== "visages"}>
          {d.membres.length === 0 ? (
            <div className="mt-6 rounded-2xl border border-dashed border-[var(--mh-line-strong)] bg-white/50 px-6 py-14 text-center" data-testid="dir-empty">
              <p className="m-0 font-semibold text-[var(--mh-prune-ink)]">Aucun contact pour le moment</p>
              <p className="m-0 mt-1 text-sm text-[var(--mh-ink-70)]">L'annuaire se remplira au fur et à mesure.</p>
            </div>
          ) : visibles.length === 0 ? (
            <p className="mt-6 text-center text-[var(--mh-ink-70)]" data-testid="dir-no-results">
              {q ? `Aucun résultat pour « ${cherche} »` : `Aucun membre pour la compétence « ${competence?.libelle} »`}
            </p>
          ) : (
            <div className="mt-6 space-y-8">
              {groupes.map(([lettre, gens]) => (
                <section key={lettre} aria-label={lettre === "#" ? "Autres" : `Lettre ${lettre}`} data-testid="dir-group">
                  <div className="flex items-center gap-3">
                    <span className="an-letter" aria-hidden="true">
                      {lettre}
                    </span>
                    <span className="h-px flex-1 bg-[var(--mh-line)]" />
                  </div>
                  <ul className="m-0 mt-4 grid list-none gap-3 p-0 md:grid-cols-2">
                    {gens.map((m) => (
                      <li key={m.id} className="min-w-0">
                        <CarteVisage m={m} competence={competence?.cle ?? null} basculer={basculerCompetence} />
                      </li>
                    ))}
                  </ul>
                </section>
              ))}
            </div>
          )}
        </div>

        {carteOuverte && (
          <div className="mt-5" hidden={vue !== "carte"}>
            <CarteAnnuaire visibles={visibles} tous={d.membres} moi={d.moi} />
          </div>
        )}
      </div>
      <Outlet context={contexte} />
    </div>
  );
}

// Une carte de visage : le lien étiré ouvre la fiche, les compétences filtrent.
function CarteVisage({ m, competence, basculer }: { m: CarteMembre; competence: string | null; basculer: (cle: string, libelle: string) => void }) {
  return (
    <div className="an-card group" data-testid="dir-card">
      <span className="an-avatar" style={{ background: m.couleur }}>
        {m.avatar_url ? <img src={m.avatar_url} alt="" /> : <span aria-hidden="true">{m.initiales}</span>}
      </span>
      <div className="min-w-0 flex-1">
        <Link to={`/member/directory/${m.id}`} className="an-card__link link-plain" data-testid="dir-card-link">
          <p className="an-card__name">{m.nom}</p>
          <span className="sr-only">, ouvrir sa fiche</span>
        </Link>
        {m.bio && <p className="m-0 mt-0.5 truncate text-sm text-[var(--mh-ink-70)]">{m.bio}</p>}
        {m.ville && (
          <p className="m-0 mt-1 inline-flex items-center gap-1 text-xs text-[var(--mh-ink-50)]">
            <Epingle taille={13} />
            {m.ville}
          </p>
        )}
        {m.competences.length > 0 && (
          <div className="mt-2 flex flex-wrap gap-1.5">
            {m.competences.slice(0, 3).map((c) => (
              <BoutonCompetence key={c} libelle={c} active={competence === c.toLowerCase()} basculer={basculer} />
            ))}
            {m.competences.length > 3 && (
              <span className="an-tag opacity-80">
                +{m.competences.length - 3}
                <span className="sr-only"> {m.competences.length - 3 === 1 ? "autre compétence" : "autres compétences"}</span>
              </span>
            )}
          </div>
        )}
      </div>
    </div>
  );
}
