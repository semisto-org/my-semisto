import { useDeferredValue, useEffect, useMemo, useRef, useState } from "react";
import { Link, Outlet, useMatch, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useDirectory, type MemberCard } from "../../api/directory";
import { Failure, initialFailure } from "../../ui/Failure";
import { PageHeader } from "../../ui/PageHeader";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { DirectoryCard, Pinned } from "./DirectoryCard";
import { SkillButton, Spark, Line } from "./MemberRecord";
import { InvitationDirectory } from "./DirectoryInvitation";
import "../../styles/directory.css";

// L'annuaire de l'Espace Membre v2, d'après l'écran My Semisto
// (my_semisto/directory/show.html.erb et my_semisto_directory_controller.js) :
// l'en-tête (membres, communes), l'invitation à s'y ajouter, les visages A→Z ou
// la carte par commune, la recherche (prénom, commune, compétence, bio) et le
// filtre par compétence, qui filtrent les deux vues. La fiche d'un membre
// s'ouvre par-dessus (route enfant /member/directory/:id, FicheMembre).

export type DirectoryContext = {
  skill: string | null;
  toggleSkill: (key: string, label: string) => void;
};

const search = (m: MemberCard) => [m.nom, m.city, m.bio, m.competences.join(" ")].join(" ").toLowerCase();

const THREAD = [{ libelle: "Annuaire" }];

export function Directory() {
  const directory = useDirectory();
  const title = useRef<HTMLHeadingElement>(null);
  const activeFilter = useRef<HTMLButtonElement>(null);
  const field = useRef<HTMLInputElement>(null);
  const bullets = useRef(new Map<string, HTMLButtonElement>());
  // « Retirer le filtre » disparaît sous le doigt : le focus va à la compétence
  // populaire qu'il portait, sinon au champ de recherche.
  const removedFilter = useRef<string | null>(null);
  // La fiche ouverte par-dessus (route enfant) : le parent ne voit pas ses paramètres.
  const id = useMatch("/member/directory/:id")?.params.id;
  const navigate = useNavigate();
  const [view, setView] = useState<"visages" | "carte">("visages");
  const [openCard, setOpenCard] = useState(false);
  const [text, setText] = useState("");
  const searched = useDeferredValue(text.trim());
  const q = searched.toLowerCase();
  const [skill, setSkill] = useState<{ cle: string; libelle: string } | null>(null);
  const d = directory.data;

  const refusal = directory.error instanceof ApiError ? directory.error : null;
  const focusKey = d ? "annuaire" : refusal?.status === 404 ? "sans-fiche" : refusal?.status === 403 ? "reserve" : directory.isError ? "erreur" : null;
  useFocusToArrival(id ? null : focusKey, title);

  const visible = useMemo(
    () => (d?.membres ?? []).filter((m) => (!q || search(m).includes(q)) && (!skill || m.competences.some((c) => c.toLowerCase() === skill.cle))),
    [d, q, skill],
  );

  const groups = useMemo(() => {
    const by = new Map<string, MemberCard[]>();
    visible.forEach((m) => {
      if (!by.has(m.letter)) by.set(m.letter, []);
      by.get(m.letter)!.push(m);
    });
    return [...by.entries()].sort(([a], [b]) => (a === "#" ? 1 : b === "#" ? -1 : a.localeCompare(b)));
  }, [visible]);

  const toggleSkill = (key: string, label: string) => {
    const removed = skill?.cle === key;
    setSkill(removed ? null : { cle: key, libelle: label });
    // Depuis la fiche, on la ferme pour révéler la liste filtrée ; quand la
    // compétence s'ajoute, le focus va au filtre actif (« Retirer le filtre »).
    if (id) {
      navigate("/member/directory", { preventScrollReset: true });
      if (!removed) window.setTimeout(() => activeFilter.current?.focus(), 0);
    }
  };

  const show = (v: "visages" | "carte") => {
    setView(v);
    if (v === "carte") setOpenCard(true);
  };

  const context: DirectoryContext = { skill: skill?.cle ?? null, toggleSkill };

  // La fiche (route enfant) reste au même endroit de l'arbre pendant que
  // l'annuaire charge puis s'affiche : elle ne se remonte pas.
  useEffect(() => {
    if (skill || removedFilter.current === null) return;
    const key = removedFilter.current;
    removedFilter.current = null;
    (bullets.current.get(key) ?? field.current)?.focus();
  }, [skill]);

  if (!d)
    return (
      <div data-testid="annuaire">
        <div className="flex max-w-page flex-col gap-sections pb-10">
          <PageHeader title="Annuaire" titleRef={title} breadcrumb={THREAD} />
          {refusal?.status === 404 ? (
            <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce">
              Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.
            </p>
          ) : refusal?.status === 403 ? (
            <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="dir-reserve">
              L'annuaire est réservé aux membres de l'association.{" "}
              <a href="/my/designs" className="font-semibold text-prune underline">
                Voir mes designs
              </a>
            </p>
          ) : initialFailure(directory) ? (
            <Failure quoi="l'annuaire" query={directory} testId="dir-echec" />
          ) : (
            <p role="status" className="m-0 text-texte-discret">
              Chargement de l'annuaire…
            </p>
          )}
        </div>
        <Outlet context={context} />
      </div>
    );

  const filter = q || skill;
  const filterName = [searched && `« ${searched} »`, skill && `« ${skill.libelle} »`].filter(Boolean).join(" et ");

  return (
    <div data-testid="annuaire">
      <div className="max-w-page pb-10">
        <PageHeader
          testId="dir-entete"
          title="Notre annuaire de la forêt comestible"
          titleRef={title}
          breadcrumb={THREAD}
          lead="Qui plante près de chez toi ? Qui sait greffer ? Mettons-nous en lien pour créer un réseau de compétences."
          meta={
            <>
              <span data-testid="dir-stat-members">{d.stats.membres <= 1 ? `${d.stats.membres} membre` : `${d.stats.membres} membres`}</span>
              <span aria-hidden="true"> · </span>
              <span data-testid="dir-stat-cities">{d.stats.municipalities <= 1 ? `${d.stats.municipalities} commune` : `${d.stats.municipalities} communes`}</span>
            </>
          }
        />

        <InvitationDirectory open={d.invitation_annuaire} />

        <div className="mt-6 flex flex-wrap items-center justify-between gap-4">
          <div className="an-toggle" role="group" aria-label="Choisir l'affichage">
            <button type="button" aria-pressed={view === "visages"} onClick={() => show("visages")} data-testid="dir-view-list">
              <Line d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01" taille={16} />
              Visages
            </button>
            <button type="button" aria-pressed={view === "carte"} onClick={() => show("carte")} data-testid="dir-view-map">
              <Line d="M9 4 3 6v14l6-2 6 2 6-2V4l-6 2-6-2zM9 4v14M15 6v14" taille={16} />
              Carte
            </button>
          </div>
        </div>

        {d.membres.length > 0 && (
          <>
            <div className="relative mt-5">
              <span className="pointer-events-none absolute left-3.5 top-1/2 -translate-y-1/2 text-[var(--mh-ink-50)]">
                <Line d="M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16zM21 21l-4.35-4.35" taille={18} />
              </span>
              <input
                type="search"
                className="an-search"
                placeholder="Prénom, compétence, commune…"
                aria-label="Rechercher un membre"
                ref={field}
                value={text}
                onChange={(e) => setText(e.target.value)}
                data-testid="dir-search"
              />
            </div>

            {d.popular.length > 1 && (
              <div className="mt-5" data-testid="dir-popular-skills">
                <h2 className="m-0 text-xs font-semibold uppercase tracking-wide text-[var(--mh-ink-50)]">Compétences populaires</h2>
                <div className="mt-2 flex flex-wrap gap-2">
                  {d.popular.map((p) => (
                    <button
                      key={p.cle}
                      ref={(el) => {
                        if (el) bullets.current.set(p.cle, el);
                        else bullets.current.delete(p.cle);
                      }}
                      type="button"
                      className="an-chip"
                      aria-pressed={skill?.cle === p.cle}
                      title={`Filtrer par la compétence « ${p.libelle} »`}
                      onClick={() => toggleSkill(p.cle, p.libelle)}
                    >
                      <Spark taille={13} />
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

            {skill && (
              <div className="mt-4 flex flex-wrap items-center gap-2" data-testid="dir-active-filter">
                <span className="text-sm text-[var(--mh-ink-50)]">Compétence :</span>
                <button
                  ref={activeFilter}
                  type="button"
                  className="an-pill"
                  aria-label={`Retirer le filtre : ${skill.libelle}`}
                  onClick={() => {
                    removedFilter.current = skill.cle;
                    setSkill(null);
                  }}
                  data-testid="dir-filter-clear"
                >
                  <span>{skill.libelle}</span>
                  <Line d="M18 6 6 18M6 6l12 12" taille={14} />
                </button>
              </div>
            )}
          </>
        )}

        {/* Le nombre de résultats, dit à chaque filtre. */}
        <p role="status" className="sr-only" data-testid="dir-count">
          {filter ? `${visible.length} ${visible.length <= 1 ? "membre" : "membres"} pour ${filterName}` : ""}
        </p>

        <div hidden={view !== "visages"}>
          {d.membres.length === 0 ? (
            <div className="mt-6 rounded-2xl border border-dashed border-[var(--mh-line-strong)] bg-white/50 px-6 py-14 text-center" data-testid="dir-empty">
              <p className="m-0 font-semibold text-[var(--mh-prune-ink)]">Aucun contact pour le moment</p>
              <p className="m-0 mt-1 text-sm text-[var(--mh-ink-70)]">L'annuaire se remplira au fur et à mesure.</p>
            </div>
          ) : visible.length === 0 ? (
            <p className="mt-6 text-center text-[var(--mh-ink-70)]" data-testid="dir-no-results">
              {q ? `Aucun résultat pour « ${searched} »` : `Aucun membre pour la compétence « ${skill?.libelle} »`}
            </p>
          ) : (
            <div className="mt-6 space-y-8">
              {groups.map(([letter, people]) => (
                <section key={letter} aria-label={letter === "#" ? "Autres" : `Lettre ${letter}`} data-testid="dir-group">
                  <div className="flex items-center gap-3">
                    <span className="an-letter" aria-hidden="true">
                      {letter}
                    </span>
                    <span className="h-px flex-1 bg-[var(--mh-line)]" />
                  </div>
                  <ul className="m-0 mt-4 grid list-none gap-3 p-0 md:grid-cols-2">
                    {people.map((m) => (
                      <li key={m.id} className="min-w-0">
                        <FaceCard m={m} skill={skill?.cle ?? null} toggle={toggleSkill} />
                      </li>
                    ))}
                  </ul>
                </section>
              ))}
            </div>
          )}
        </div>

        {openCard && (
          <div className="mt-5" hidden={view !== "carte"}>
            <DirectoryCard visible={visible} all={d.membres} moi={d.moi} />
          </div>
        )}
      </div>
      <Outlet context={context} />
    </div>
  );
}

// Une carte de visage : le lien étiré ouvre la fiche, les compétences filtrent.
function FaceCard({ m, skill, toggle }: { m: MemberCard; skill: string | null; toggle: (key: string, label: string) => void }) {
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
        {m.city && (
          <p className="m-0 mt-1 inline-flex items-center gap-1 text-xs text-[var(--mh-ink-50)]">
            <Pinned taille={13} />
            {m.city}
          </p>
        )}
        {m.competences.length > 0 && (
          <div className="mt-2 flex flex-wrap gap-1.5">
            {m.competences.slice(0, 3).map((c) => (
              <SkillButton key={c} libelle={c} active={skill === c.toLowerCase()} toggle={toggle} />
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
