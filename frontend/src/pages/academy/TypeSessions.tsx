import { useEffect, useRef, useState, type RefObject } from "react";
import { useLocation, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { euros, usePageType, type PageType, type NextClassSession } from "../../api/academyTypes";
import { useMe } from "../../api/me";
import { TIMEZONE } from "../../lib/dates";
import { SessionList } from "./Activities";
import { createButton as createButtonClass } from "./AcademyLayout";
import { BookedAccess, Ariane, card as cardClass, LoadingError, focus, NotFound, AppLink, AcademyTabs } from "./Header";

// La page d'une activité du catalogue, d'après l'écran v1 `/academio/activities/:id` :
// sa couleur, son nom et sa phrase, la page sur le site, la fiche, le workflow
// et le modèle de coûts ; « Organiser une session », qui ouvre « Ajouter une
// activité » sur ce type ; ses sessions, à venir puis passées (repliées) ; ses
// prochaines séances et les notes de l'équipe. Le catalogue, la création d'un
// type et la frise de l'accueil y mènent.

const linkClass = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;

export function TypeSessions() {
  const { id: raw } = useParams();
  const id = Number(raw);
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const page = usePageType(id, lens === true && Number.isInteger(id));
  const title = useRef<HTMLHeadingElement>(null);

  // Après la création du type, le formulaire arrive ici avec son annonce (v1 :
  // le flash « Type d'activité ajouté. ») : posée après coup dans une zone déjà
  // là, le focus au titre, puis l'état effacé pour qu'un retour ne la redise pas.
  const location = useLocation();
  const navigate = useNavigate();
  const announcement = (location.state as { annonce?: string } | null)?.annonce;
  const [says, setSays] = useState("");
  const ready = page.data !== undefined;
  useEffect(() => {
    if (!announcement || !ready) return;
    setSays(announcement);
    title.current?.focus();
    navigate(location.pathname + location.search, { replace: true, state: null });
  }, [announcement, ready, navigate, location.pathname, location.search]);

  const refuse = lens === false || (page.error instanceof ApiError && page.error.status === 403);
  const absent = !Number.isInteger(id) || (page.error instanceof ApiError && page.error.status === 404);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <Ariane
        breadcrumbs={[
          { libelle: "Academy", to: "/academy" },
          { libelle: "Types d'activité", to: "/academy/types" },
          { libelle: page.data?.type.nom ?? "Type d'activité" },
        ]}
      />
      <p role="status" className="sr-only">
        {says}
      </p>
      {refuse ? (
        <BookedAccess />
      ) : absent ? (
        <NotFound retour="/academy/types" />
      ) : page.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du type d'activité…
        </p>
      ) : page.isError ? (
        <LoadingError quoi="le type d'activité" retry={() => void page.refetch()} />
      ) : (
        <Content page={page.data} titre={title} />
      )}
    </div>
  );
}

function Content({ page, titre: title }: { page: PageType; titre: RefObject<HTMLHeadingElement | null> }) {
  const t = page.type;
  const price = euros(page.modele_couts.price_cents);
  return (
    <>
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex min-w-0 flex-col gap-1">
          <h1
            ref={title}
            tabIndex={-1}
            className="m-0 flex items-center gap-3 break-words text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight focus:outline-none"
           
          >
            <span aria-hidden="true" className="inline-block size-3.5 flex-none rounded-full ring-1 ring-inset ring-encre/15" style={{ background: t.couleur }} />
            <span className="min-w-0 [overflow-wrap:anywhere]">{t.nom}</span>
          </h1>
          {t.description && <p className="m-0 max-w-2xl text-encre-douce [overflow-wrap:anywhere]">{t.description}</p>}
        </div>
        <AppLink url={page.liens.organize} className={createButtonClass}>
          <span aria-hidden="true">+</span>Organiser une session
        </AppLink>
      </header>

      <ul aria-label="Autour du type d'activité" className="m-0 -mt-3 flex list-none flex-wrap gap-x-5 p-0 text-sm">
        {t.site_web && (
          <li>
            <a href={t.site_web} target="_blank" rel="noopener noreferrer" className={linkClass}>
              Page sur le site{" "}
              <span className="sr-only">(nouvel onglet)</span>
            </a>
          </li>
        )}
        <li>
          <AppLink url={`${page.liens.fiche}?return_to=activity`} className={linkClass}>
            Modifier la fiche
          </AppLink>
        </li>
        <li>
          <AppLink url={page.liens.workflow} className={linkClass}>
            {t.etapes > 0 ? `Workflow, ${t.etapes} étape${t.etapes > 1 ? "s" : ""}` : "Workflow à définir"}
          </AppLink>
        </li>
        <li>
          <AppLink url={page.liens.modele_couts} className={linkClass}>
            {/* Un seul enfant : dans un lien inline-flex, chaque enfant devient
                un bloc, et le nom accessible gagnait une espace avant la virgule. */}
            <span>
              Modèle de coûts
              {price && <span className="font-normal text-texte-discret">{`, ${price} TVAC`}</span>}
            </span>
          </AppLink>
        </li>
      </ul>

      <AcademyTabs onglets={page.onglets} under={page.sous_onglets} />

      <div className="grid items-start gap-8 lg:grid-cols-3">
        <div className="min-w-0 lg:col-span-2">
          <Sessions page={page} />
        </div>
        <aside aria-label="À côté des sessions" className="flex min-w-0 flex-col gap-8">
          {page.next_class_sessions.length > 0 && <Next class_sessions={page.next_class_sessions} />}
          {t.notes_html && (
            <section aria-labelledby="notes-titre" data-testid="notes">
              <h2 id="notes-titre" className="m-0 mb-3 text-[19px] font-black text-encre">
                Notes
              </h2>
              <div className={`${cardClass} prose-sm max-w-none p-4 text-sm text-encre [overflow-wrap:anywhere]`} dangerouslySetInnerHTML={{ __html: t.notes_html }} />
            </section>
          )}
        </aside>
      </div>
    </>
  );
}

function Sessions({ page }: { page: PageType }) {
  const { a_venir: upcoming, passees: past } = page;
  if (upcoming.length === 0 && past.length === 0) {
    return (
      <section aria-labelledby="sessions-titre" className={`${cardClass} flex flex-col items-start gap-3 p-6`}>
        <h2 id="sessions-titre" className="m-0 text-xl font-black text-encre">
          Aucune session pour l'instant
        </h2>
        <p className="m-0 text-encre-douce">Organise la première : elle reprendra le gabarit de l'activité (checklist, prix, formateurs).</p>
        <AppLink url={page.liens.organize} className={createButtonClass}>
          <span aria-hidden="true">+</span>Organiser une session
        </AppLink>
      </section>
    );
  }
  return (
    <section aria-labelledby="sessions-titre" className="flex flex-col gap-3">
      <h2 id="sessions-titre" className="m-0 flex items-baseline gap-2 text-[19px] font-black text-encre">
        Sessions {upcoming.length > 0 && <span className="text-sm font-bold text-texte-discret">{upcoming.length}</span>}
      </h2>
      {upcoming.length > 0 && <SessionList sessions={upcoming} />}
      {past.length > 0 && (
        <details className="group" data-testid="sessions-passees">
          <summary className={`inline-flex min-h-11 cursor-pointer list-none items-center gap-1.5 rounded-lg text-sm font-bold text-texte-discret hover:text-encre [&::-webkit-details-marker]:hidden ${focus}`}>
            <span aria-hidden="true" className="transition group-open:rotate-90">
              ›
            </span>
            {past.length > 1 ? `Voir les ${past.length} sessions passées` : "Voir la session passée"}
          </summary>
          <div className="mt-3">
            <SessionList sessions={past} />
          </div>
        </details>
      )}
    </section>
  );
}

const shortDay = (iso: string) => {
  const text = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: TIMEZONE }).format(new Date(iso));
  return text.charAt(0).toUpperCase() + text.slice(1);
};
const hour = (iso: string) => new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: TIMEZONE }).format(new Date(iso));

function Next({ class_sessions: classSessions }: { class_sessions: NextClassSession[] }) {
  return (
    <section aria-labelledby="prochaines-titre">
      <h2 id="prochaines-titre" className="m-0 mb-3 text-[19px] font-black text-encre">
        Prochaines sessions
      </h2>
      <ul className={`${cardClass} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
        {classSessions.map((s) => (
          <li key={s.id}>
            <AppLink url={s.url} data-testid="prochaine" className={`flex min-h-11 items-center justify-between gap-3 px-4 py-2.5 text-encre no-underline hover:bg-survol-liste ${focus}`}>
              <span className="min-w-0">
                <span className="block text-sm font-bold [overflow-wrap:anywhere]">{s.titre}</span>
                <span className="block text-xs text-texte-discret [overflow-wrap:anywhere]">{s.session}</span>
              </span>
              <span className="flex-none rounded-lg bg-fond-vide px-2 py-1 text-center ring-1 ring-inset ring-encre/10">
                <span className="block text-xs font-bold text-prune">{shortDay(s.debut)}</span>
                {!s.journee && <span className="block text-xs text-texte-discret">{hour(s.debut)}</span>}
              </span>
            </AppLink>
          </li>
        ))}
      </ul>
    </section>
  );
}
