import { useEffect, useRef, useState, type RefObject } from "react";
import { useLocation, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { euros, usePageType, type PageType, type ProchaineSeance } from "../../api/academyTypes";
import { useMe } from "../../api/me";
import { FUSEAU } from "../../lib/dates";
import { ListeSessions } from "./Activites";
import { boutonCreer } from "./CadreAcademy";
import { AccesReserve, Ariane, carte, ErreurChargement, focus, Introuvable, Lien, OngletsAcademy } from "./Entete";

// La page d'une activité du catalogue, d'après l'écran v1 `/academio/activities/:id` :
// sa couleur, son nom et sa phrase, la page sur le site, la fiche, le workflow
// et le modèle de coûts ; « Organiser une session », qui ouvre « Ajouter une
// activité » sur ce type ; ses sessions, à venir puis passées (repliées) ; ses
// prochaines séances et les notes de l'équipe. Le catalogue, la création d'un
// type et la frise de l'accueil y mènent.

const lien = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;

export function TypeSessions() {
  const { id: brut } = useParams();
  const id = Number(brut);
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const page = usePageType(id, lentille === true && Number.isInteger(id));
  const titre = useRef<HTMLHeadingElement>(null);

  // Après la création du type, le formulaire arrive ici avec son annonce (v1 :
  // le flash « Type d'activité ajouté. ») : posée après coup dans une zone déjà
  // là, le focus au titre, puis l'état effacé pour qu'un retour ne la redise pas.
  const location = useLocation();
  const navigate = useNavigate();
  const annonce = (location.state as { annonce?: string } | null)?.annonce;
  const [dit, setDit] = useState("");
  const pret = page.data !== undefined;
  useEffect(() => {
    if (!annonce || !pret) return;
    setDit(annonce);
    titre.current?.focus();
    navigate(location.pathname + location.search, { replace: true, state: null });
  }, [annonce, pret, navigate, location.pathname, location.search]);

  const refuse = lentille === false || (page.error instanceof ApiError && page.error.status === 403);
  const absent = !Number.isInteger(id) || (page.error instanceof ApiError && page.error.status === 404);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <Ariane
        miettes={[
          { libelle: "Academy", vers: "/academy" },
          { libelle: "Types d'activité", vers: "/academy/types" },
          { libelle: page.data?.type.nom ?? "Type d'activité" },
        ]}
      />
      <p role="status" className="sr-only">
        {dit}
      </p>
      {refuse ? (
        <AccesReserve />
      ) : absent ? (
        <Introuvable retour="/academy/types" />
      ) : page.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du type d'activité…
        </p>
      ) : page.isError ? (
        <ErreurChargement quoi="le type d'activité" reessayer={() => void page.refetch()} />
      ) : (
        <Contenu page={page.data} titre={titre} />
      )}
    </div>
  );
}

function Contenu({ page, titre }: { page: PageType; titre: RefObject<HTMLHeadingElement | null> }) {
  const t = page.type;
  const prix = euros(page.modele_couts.prix_cents);
  return (
    <>
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex min-w-0 flex-col gap-1">
          <h1
            ref={titre}
            tabIndex={-1}
            className="m-0 flex items-center gap-3 break-words text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight focus:outline-none"
           
          >
            <span aria-hidden="true" className="inline-block size-3.5 flex-none rounded-full ring-1 ring-inset ring-encre/15" style={{ background: t.couleur }} />
            <span className="min-w-0 [overflow-wrap:anywhere]">{t.nom}</span>
          </h1>
          {t.description && <p className="m-0 max-w-2xl text-encre-douce [overflow-wrap:anywhere]">{t.description}</p>}
        </div>
        <Lien url={page.liens.organiser} className={boutonCreer}>
          <span aria-hidden="true">+</span>Organiser une session
        </Lien>
      </header>

      <ul aria-label="Autour du type d'activité" className="m-0 -mt-3 flex list-none flex-wrap gap-x-5 p-0 text-sm">
        {t.site_web && (
          <li>
            <a href={t.site_web} target="_blank" rel="noopener noreferrer" className={lien}>
              Page sur le site{" "}
              <span className="sr-only">(nouvel onglet)</span>
            </a>
          </li>
        )}
        <li>
          <Lien url={`${page.liens.fiche}?return_to=activite`} className={lien}>
            Modifier la fiche
          </Lien>
        </li>
        <li>
          <Lien url={page.liens.workflow} className={lien}>
            {t.etapes > 0 ? `Workflow, ${t.etapes} étape${t.etapes > 1 ? "s" : ""}` : "Workflow à définir"}
          </Lien>
        </li>
        <li>
          <Lien url={page.liens.modele_couts} className={lien}>
            {/* Un seul enfant : dans un lien inline-flex, chaque enfant devient
                un bloc, et le nom accessible gagnait une espace avant la virgule. */}
            <span>
              Modèle de coûts
              {prix && <span className="font-normal text-texte-discret">{`, ${prix} TVAC`}</span>}
            </span>
          </Lien>
        </li>
      </ul>

      <OngletsAcademy onglets={page.onglets} sous={page.sous_onglets} />

      <div className="grid items-start gap-8 lg:grid-cols-3">
        <div className="min-w-0 lg:col-span-2">
          <Sessions page={page} />
        </div>
        <aside aria-label="À côté des sessions" className="flex min-w-0 flex-col gap-8">
          {page.prochaines_seances.length > 0 && <Prochaines seances={page.prochaines_seances} />}
          {t.notes_html && (
            <section aria-labelledby="notes-titre" data-testid="notes">
              <h2 id="notes-titre" className="m-0 mb-3 text-[19px] font-black text-encre">
                Notes
              </h2>
              <div className={`${carte} prose-sm max-w-none p-4 text-sm text-encre [overflow-wrap:anywhere]`} dangerouslySetInnerHTML={{ __html: t.notes_html }} />
            </section>
          )}
        </aside>
      </div>
    </>
  );
}

function Sessions({ page }: { page: PageType }) {
  const { a_venir: aVenir, passees } = page;
  if (aVenir.length === 0 && passees.length === 0) {
    return (
      <section aria-labelledby="sessions-titre" className={`${carte} flex flex-col items-start gap-3 p-6`}>
        <h2 id="sessions-titre" className="m-0 text-xl font-black text-encre">
          Aucune session pour l'instant
        </h2>
        <p className="m-0 text-encre-douce">Organise la première : elle reprendra le gabarit de l'activité (checklist, prix, formateurs).</p>
        <Lien url={page.liens.organiser} className={boutonCreer}>
          <span aria-hidden="true">+</span>Organiser une session
        </Lien>
      </section>
    );
  }
  return (
    <section aria-labelledby="sessions-titre" className="flex flex-col gap-3">
      <h2 id="sessions-titre" className="m-0 flex items-baseline gap-2 text-[19px] font-black text-encre">
        Sessions {aVenir.length > 0 && <span className="text-sm font-bold text-texte-discret">{aVenir.length}</span>}
      </h2>
      {aVenir.length > 0 && <ListeSessions sessions={aVenir} />}
      {passees.length > 0 && (
        <details className="group" data-testid="sessions-passees">
          <summary className={`inline-flex min-h-11 cursor-pointer list-none items-center gap-1.5 rounded-lg text-sm font-bold text-texte-discret hover:text-encre [&::-webkit-details-marker]:hidden ${focus}`}>
            <span aria-hidden="true" className="transition group-open:rotate-90">
              ›
            </span>
            {passees.length > 1 ? `Voir les ${passees.length} sessions passées` : "Voir la session passée"}
          </summary>
          <div className="mt-3">
            <ListeSessions sessions={passees} />
          </div>
        </details>
      )}
    </section>
  );
}

const jourCourt = (iso: string) => {
  const texte = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: FUSEAU }).format(new Date(iso));
  return texte.charAt(0).toUpperCase() + texte.slice(1);
};
const heure = (iso: string) => new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: FUSEAU }).format(new Date(iso));

function Prochaines({ seances }: { seances: ProchaineSeance[] }) {
  return (
    <section aria-labelledby="prochaines-titre">
      <h2 id="prochaines-titre" className="m-0 mb-3 text-[19px] font-black text-encre">
        Prochaines sessions
      </h2>
      <ul className={`${carte} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`}>
        {seances.map((s) => (
          <li key={s.id}>
            <Lien url={s.url} data-testid="prochaine" className={`flex min-h-11 items-center justify-between gap-3 px-4 py-2.5 text-encre no-underline hover:bg-survol-liste ${focus}`}>
              <span className="min-w-0">
                <span className="block text-sm font-bold [overflow-wrap:anywhere]">{s.titre}</span>
                <span className="block text-xs text-texte-discret [overflow-wrap:anywhere]">{s.session}</span>
              </span>
              <span className="flex-none rounded-lg bg-fond-vide px-2 py-1 text-center ring-1 ring-inset ring-encre/10">
                <span className="block text-xs font-bold text-prune">{jourCourt(s.debut)}</span>
                {!s.journee && <span className="block text-xs text-texte-discret">{heure(s.debut)}</span>}
              </span>
            </Lien>
          </li>
        ))}
      </ul>
    </section>
  );
}
