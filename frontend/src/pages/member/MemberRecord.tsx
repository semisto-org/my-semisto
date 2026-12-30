import { useEffect, useRef } from "react";
import { Link, useNavigate, useOutletContext, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMemberRecord, type MemberRecord as RecordView } from "../../api/directory";
import { Pinned } from "./DirectoryCard";
import type { DirectoryContext } from "./Directory";

// La fiche d'un membre de l'annuaire, en fenêtre par-dessus la liste comme la
// v1 (my_semisto/directory/member.html.erb) : bannière à sa couleur, photo,
// bio, coordonnées (commune, e-mail, téléphone, « Envoyer des Semos »,
// LinkedIn), compétences (un clic filtre l'annuaire et ferme la fiche) et les
// activités suivies. L'adresse /member/directory/:id l'ouvre directement ;
// la fermer (Échap, « Fermer », un clic à côté) revient à l'annuaire et rend le
// focus à ce qui l'avait ouverte.
export function MemberRecord() {
  const { id } = useParams();
  const record = useMemberRecord(Number(id));
  const { toggleSkill, skill } = useOutletContext<DirectoryContext>();
  const navigate = useNavigate();
  const dialog = useRef<HTMLDialogElement>(null);
  const title = useRef<HTMLHeadingElement>(null);

  const close = () => navigate("/member/directory", { preventScrollReset: true });

  // Ouverte en modale au montage ; le focus revient ensuite à l'élément qui l'a ouverte.
  useEffect(() => {
    const before = document.activeElement as HTMLElement | null;
    const d = dialog.current;
    // Sans `showModal` (environnements anciens), la fenêtre s'ouvre sans modalité.
    if (d && typeof d.showModal === "function") {
      if (!d.open) d.showModal();
    } else d?.setAttribute("open", "");
    return () => {
      if (before && before !== document.body && before.isConnected) before.focus();
    };
  }, []);

  // Le titre prend le focus quand la fiche arrive (la croix l'a en attendant).
  useEffect(() => {
    if (record.data) title.current?.focus();
  }, [record.data]);

  const notFound = record.error instanceof ApiError && record.error.status === 404;
  const d = record.data;

  return (
    <dialog
      ref={dialog}
      className="an-fiche"
      aria-labelledby="fiche-membre-nom"
      data-testid="dir-fiche"
      onCancel={(e) => {
        e.preventDefault();
        close();
      }}
      onClick={(e) => e.target === dialog.current && close()}
    >
      <div className="relative">
        <div
          className="an-fiche__banner"
          style={{
            background: d ? `linear-gradient(135deg, ${d.couleur}, color-mix(in srgb, ${d.couleur} 60%, var(--mh-prune-ink)))` : "var(--mh-prune-mist)",
          }}
        />
        <button
          type="button"
          onClick={close}
          className="absolute right-2 top-2 flex h-11 w-11 items-center justify-center rounded-full bg-black/25 text-white hover:bg-black/40 focus-visible:outline-2 focus-visible:outline-white"
          aria-label="Fermer"
          data-testid="dir-fiche-close"
        >
          <Line d="M18 6 6 18M6 6l12 12" taille={18} />
        </button>
      </div>
      <div className="px-5 pb-6 sm:px-6">
        {d ? (
          <Content d={d} titre={title} skill={skill} toggle={toggleSkill} />
        ) : (
          <>
            <h2 id="fiche-membre-nom" ref={title} tabIndex={-1} className="mt-5 text-xl text-[var(--mh-prune-ink)] focus:outline-none">
              {notFound ? "Ce membre n'est pas dans l'annuaire" : record.isError ? "Impossible de charger cette fiche" : "Fiche d'un membre"}
            </h2>
            {record.isPending ? (
              <p role="status" className="m-0 mt-2 text-sm">
                Chargement de la fiche…
              </p>
            ) : (
              <p className="m-0 mt-2 text-sm">{notFound ? "Il a peut-être choisi de ne plus y figurer." : "Réessaie dans un instant."}</p>
            )}
          </>
        )}
      </div>
    </dialog>
  );
}

function Content({
  d,
  titre: title,
  skill,
  toggle,
}: {
  d: RecordView;
  titre: React.RefObject<HTMLHeadingElement | null>;
  skill: string | null;
  toggle: (key: string, label: string) => void;
}) {
  return (
    <>
      <div className="flex items-end gap-4">
        <span className="an-fiche__avatar" style={{ background: d.couleur }}>
          {d.avatar_url ? <img src={d.avatar_url} alt="" /> : <span aria-hidden="true">{d.initiales}</span>}
        </span>
      </div>
      <h2
        id="fiche-membre-nom"
        ref={title}
        tabIndex={-1}
        className="mt-3 text-2xl text-[var(--mh-prune-ink)] focus:outline-none"
        style={{ fontFamily: "var(--font-display)", fontWeight: 500 }}
      >
        {d.nom}
      </h2>
      {d.bio_html && (
        // Bio nettoyée côté serveur (Member.clean_bio), comme la v1.
        <div className="mt-1 text-sm [&>p+p]:mt-2 [&>p]:m-0" data-testid="member-bio" dangerouslySetInnerHTML={{ __html: d.bio_html }} />
      )}

      <div className="mt-4 flex flex-wrap gap-2">
        {d.ville && (
          <span className="an-coord" data-testid="dir-fiche-city">
            <Pinned taille={15} />
            {d.ville}
          </span>
        )}
        <a href={`mailto:${d.email}`} className="an-coord link-plain" data-testid="dir-fiche-email">
          <Line d="M4 4h16a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zM22 6l-10 7L2 6" />
          {d.email}
        </a>
        {d.telephone && d.tel && (
          <a href={`tel:${d.tel}`} className="an-coord link-plain" data-testid="dir-fiche-phone">
            <Line d="M22 16.92v3a2 2 0 0 1-2.18 2 19.8 19.8 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.12 4.18 2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72c.13.96.36 1.9.7 2.81a2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45c.91.34 1.85.57 2.81.7A2 2 0 0 1 22 16.92z" />
            {d.telephone}
          </a>
        )}
        {d.semos && (
          <Link to={`/semos/send?to=${d.id}`} className="an-coord link-plain" data-testid="dir-fiche-semos">
            <Line d="M20 12V8H6a2 2 0 0 1 0-4h12v4M4 6v12a2 2 0 0 0 2 2h14v-4M18 12a2 2 0 0 0 0 4h4v-4z" />
            Envoyer des Semos
          </Link>
        )}
        {d.linkedin && (
          <a href={d.linkedin} target="_blank" rel="noopener noreferrer" className="an-coord link-plain" data-testid="dir-fiche-linkedin">
            <Line d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6M15 3h6v6M10 14 21 3" />
            LinkedIn<span className="sr-only"> (nouvel onglet)</span>
          </a>
        )}
      </div>

      {d.competences.length > 0 && (
        <section className="mt-6">
          <h3 className="m-0 text-xs font-semibold uppercase tracking-wide text-[var(--mh-ink-50)]">Compétences</h3>
          <div className="mt-2 flex flex-wrap gap-1.5">
            {d.competences.map((c) => (
              <SkillButton key={c} libelle={c} active={skill === c.toLowerCase()} toggle={toggle} />
            ))}
          </div>
        </section>
      )}

      <section className="mt-6">
        <h3 className="m-0 text-xs font-semibold uppercase tracking-wide text-[var(--mh-ink-50)]">Activités suivies</h3>
        {d.activites.length > 0 ? (
          <ul className="m-0 mt-3 list-none space-y-3 p-0" data-testid="dir-fiche-activities">
            {d.activites.map((a) => (
              <li key={a.id} className="flex items-start gap-3">
                <span className="mt-0.5 h-9 w-1 flex-none rounded-full" style={{ background: a.couleur }} aria-hidden="true" />
                <div className="min-w-0">
                  <p className="m-0 truncate font-medium text-[var(--mh-prune-ink)]">{a.nom}</p>
                  <p className="m-0 text-xs text-[var(--mh-ink-50)]">{a.dates}</p>
                </div>
              </li>
            ))}
          </ul>
        ) : (
          <p className="m-0 mt-2 text-sm" data-testid="dir-fiche-no-activities">
            Aucune activité enregistrée pour le moment.
          </p>
        )}
      </section>
    </>
  );
}

// Un tag de compétence cliquable : il filtre l'annuaire (re-cliquer retire le filtre).
export function SkillButton({ libelle: label, active, toggle }: { libelle: string; active: boolean; toggle: (key: string, label: string) => void }) {
  return (
    <button
      type="button"
      className="an-tag"
      aria-pressed={active}
      title={`Filtrer par la compétence « ${label} »`}
      onClick={() => toggle(label.trim().toLowerCase(), label)}
    >
      <Spark />
      <span>{label}</span>
    </button>
  );
}

export function Spark({ taille: size = 12 }: { taille?: number }) {
  return <Line d="M12 3v4M12 17v4M3 12h4M17 12h4M6.3 6.3l2.5 2.5M15.2 15.2l2.5 2.5M6.3 17.7l2.5-2.5M15.2 8.8l2.5-2.5" taille={size} />;
}

export function Line({ d, taille: size = 15 }: { d: string; taille?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d={d} />
    </svg>
  );
}
