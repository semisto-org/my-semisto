import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  playbookPageKey,
  PLAYBOOK,
  useChapitrePlaybook,
  useDeplacerPage,
  useHistoriquePlaybook,
  useJaiLu,
  usePagePlaybook,
  usePlaybook,
  type ChapitrePlaybook,
  type PagePlaybook,
  type Personne,
  type Sommaire,
  type Statut,
} from "../../api/playbook";
import { htmlPlaybook } from "../../lib/htmlPlaybook";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Avatar } from "../../ui/Avatar";
import { Echec, echecInitial } from "../../ui/Echec";
import { useAnnonceDArrivee, useFocusALArrivee } from "../projet/annonceDArrivee";
import { bouton, boutonSecondaire, focus } from "../projet/ecriture";
import { Abonnes, Boosts, Commentaires, corpsRiche, type Cible } from "../projet/FilDuRecording";

// Le Playbook de Semisto, d'après la v1 (playbook/index, playbook_chapters/show,
// playbook_pages/show et historique) : le sommaire des chapitres et des pages à
// gauche, l'accueil et ses pages clés à lire, un chapitre et ses pages, une page
// (corps, auteurs, « J'ai lu », page précédente et suivante, discussion) et
// l'historique de ses versions. Écrire (chapitres, pages, co-auteurs, ordre,
// corbeille) : PlaybookEcrire.tsx.

// La phrase d'un refus du serveur (prise d'identité, droits), s'il en a une.
export const messageDuRefus = (e: unknown) => (e instanceof ApiError ? (e.details as { error?: { message?: string } } | undefined)?.error?.message : undefined);

const lienGestion = `inline-flex min-h-11 items-center rounded-lg px-3 text-sm font-bold text-prune underline ${focus}`;
export const surtitre = "m-0 text-xs font-bold uppercase tracking-wide text-texte-discret";
export const titreH1 = "m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none";
export const carte = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7";
const corpsPlaybook = `${corpsRiche} [&_.playbook-video]:my-3 [&_.playbook-video_iframe]:aspect-video [&_.playbook-video_iframe]:h-auto [&_.playbook-video_iframe]:w-full [&_.playbook-video_iframe]:rounded-lg`;

// Le HTML riche du serveur, repassé par la liste blanche de l'écran.
export function HtmlPlaybook({ html, className }: { html: string; className?: string }) {
  const propre = useMemo(() => htmlPlaybook(html), [html]);
  return <div className={className ?? corpsPlaybook} dangerouslySetInnerHTML={{ __html: propre }} />;
}

// Un lien de l'API : l'écran v2 par le routeur, l'écran v1 par un rechargement.
export function Lien({ url, className, children, ...reste }: { url: string; className?: string; children: ReactNode } & Record<string, unknown>) {
  if (url.startsWith("/app/"))
    return (
      <Link to={url.slice(4)} className={className} {...reste}>
        {children}
      </Link>
    );
  return (
    <a href={url} className={className} {...reste}>
      {children}
    </a>
  );
}

export function Pastille({ statut }: { statut: Statut }) {
  return (
    <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${statut.cle === "draft" ? "bg-encre/7 text-encre-douce" : "bg-tuile-ble text-ton-attention"}`}>
      {statut.libelle}
    </span>
  );
}

function Auteurs({ personnes }: { personnes: Personne[] }) {
  return (
    <ul className="m-0 flex list-none flex-wrap items-center gap-x-3 gap-y-1 p-0">
      {personnes.map((p) => (
        <li key={p.id} className="inline-flex items-center gap-2 text-sm">
          <span aria-hidden="true">
            {p.avatar_url ? <img src={p.avatar_url} alt="" width={28} height={28} className="h-7 w-7 rounded-full object-cover" /> : <Avatar name={p.nom} size={28} />}
          </span>
          <span className="font-bold text-encre [overflow-wrap:anywhere]">{p.nom}</span>
        </li>
      ))}
    </ul>
  );
}

// Le sommaire de gauche (v1 `playbook/_sommaire`) : chapitres et pages visibles,
// l'écran courant marqué.
function ColonneSommaire({ sommaire, courant }: { sommaire: Sommaire; courant: string }) {
  const actif = (lien: string) => (lien === courant ? { "aria-current": "page" as const } : {});
  return (
    <nav aria-label="Sommaire du Playbook" className="flex flex-col gap-2 text-sm">
      <Link to="/playbook" className={`inline-flex min-h-11 items-center font-black text-encre no-underline hover:underline ${focus}`} {...actif("/app/playbook")}>
        Playbook
      </Link>
      {sommaire.chapitres.length > 0 && (
        <ol className="m-0 flex list-none flex-col gap-2 p-0">
          {sommaire.chapitres.map((c) => (
            <li key={c.id}>
              <Lien url={c.lien} className={`inline-flex min-h-11 items-center font-bold text-encre no-underline hover:underline aria-[current=page]:text-prune ${focus}`} {...actif(c.lien)}>
                <span className="[overflow-wrap:anywhere]">{c.titre}</span>
              </Lien>
              {c.pages.length > 0 && (
                <ol className="m-0 flex list-none flex-col border-l border-encre/10 p-0 pl-3">
                  {c.pages.map((p) => (
                    <li key={p.id}>
                      <Lien
                        url={p.lien}
                        className={`inline-flex min-h-11 items-center gap-2 text-encre-douce no-underline hover:underline aria-[current=page]:font-bold aria-[current=page]:text-prune ${focus}`}
                        {...actif(p.lien)}
                      >
                        <span className="[overflow-wrap:anywhere]">{p.titre}</span>
                        {p.statut && <Pastille statut={p.statut} />}
                      </Lien>
                    </li>
                  ))}
                </ol>
              )}
            </li>
          ))}
        </ol>
      )}
      {sommaire.gestion && (
        <p className="m-0 flex flex-wrap gap-1">
          <Link to="/playbook/chapitres/nouveau" className={lienGestion}>
            Nouveau chapitre
          </Link>
          <Link to="/playbook/corbeille" className={lienGestion}>
            Corbeille du Playbook
          </Link>
        </p>
      )}
    </nav>
  );
}

// Le cadre commun : le contenu d'abord (pour le lecteur d'écran et le mobile),
// le sommaire à gauche sur grand écran.
export function Cadre({ sommaire, courant, children }: { sommaire?: Sommaire; courant: string; children: ReactNode }) {
  return (
    <div className="grid max-w-[1100px] gap-8 pb-10 lg:grid-cols-[240px_minmax(0,1fr)]">
      <div className="flex min-w-0 flex-col gap-5 lg:order-2">{children}</div>
      {sommaire && (
        <aside className="min-w-0 lg:order-1">
          <ColonneSommaire sommaire={sommaire} courant={courant} />
        </aside>
      )}
    </div>
  );
}

type Requete = { data: unknown; error: Error | null; errorUpdateCount: number; isFetching: boolean; refetch: () => Promise<unknown> };

// Ce qui s'affiche avant les données : introuvable (ou hors de portée), un
// échec et son « Réessayer », ou le chargement. Rien quand les données sont là.
export function Attente({ requete, quoi, titre, introuvable, h1 }: { requete: Requete; quoi: string; titre: string; introuvable: string; h1: React.RefObject<HTMLHeadingElement | null> }) {
  const perdu = requete.data === undefined && requete.error instanceof ApiError && [403, 404].includes(requete.error.status);
  useFocusALArrivee(perdu || echecInitial(requete) ? "attente" : null, h1);
  if (perdu)
    return (
      <>
        <h1 ref={h1} tabIndex={-1} className={titreH1}>
          {titre}
        </h1>
        <p className="m-0 text-encre-douce">
          {introuvable}{" "}
          <Link to="/playbook" className={`font-bold text-prune underline ${focus}`}>
            Revenir au Playbook
          </Link>
        </p>
      </>
    );
  if (echecInitial(requete))
    return (
      <>
        <h1 ref={h1} tabIndex={-1} className={titreH1}>
          Playbook
        </h1>
        <Echec quoi={quoi} requete={requete} />
      </>
    );
  return (
    <p role="status" className="m-0 text-texte-discret">
      Chargement…
    </p>
  );
}

export function Ariane({ children }: { children?: ReactNode }) {
  return (
    <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
      <Link to="/playbook" className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
        <span aria-hidden="true">←</span> Playbook
      </Link>
      {children}
    </nav>
  );
}

export const numero = (brut: string | undefined) => {
  const n = Number(brut);
  return Number.isInteger(n) && n > 0 ? n : 0;
};

// L'accueil

export function PlaybookAccueil() {
  const requete = usePlaybook();
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const [annonce, annoncer] = useAnnouncer();
  // « Chapitre supprimé. » : dit à l'arrivée, focus au titre.
  useAnnonceDArrivee(Boolean(d), h1, annoncer);
  useFocusALArrivee(d ? "accueil" : null, h1);
  if (!d)
    return (
      <Cadre courant="/app/playbook">
        <Attente requete={requete} quoi="le Playbook" titre="Playbook" introuvable="Ce hub n'a pas de Playbook, ou tu n'y as pas accès." h1={h1} />
      </Cadre>
    );
  return (
    <Cadre sommaire={d.sommaire} courant="/app/playbook">
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <header className="flex flex-col gap-2">
        <p className={surtitre}>Le manuel de Semisto</p>
        <h1 ref={h1} tabIndex={-1} className={titreH1}>
          Playbook
        </h1>
        <p className="m-0 max-w-[65ch] text-encre-douce">
          Notre vision, notre façon de travailler, notre stratégie et notre gouvernance : tout ce qu'il faut savoir pour agir chez Semisto. Une page t'interpelle ?
          Commente-la pour proposer une modification.
        </p>
      </header>

      {d.a_lire.length > 0 && (
        <section aria-labelledby="t-a-lire" className="rounded-2xl border border-ton-attention/20 bg-tuile-ble p-5" data-testid="playbook-a-lire">
          <h2 id="t-a-lire" className="m-0 text-lg font-black text-encre">
            {d.a_lire_titre}
          </h2>
          <ul className="m-0 mt-2 flex list-none flex-col p-0">
            {d.a_lire.map((p) => (
              <li key={p.id}>
                <Lien url={p.lien} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                  {p.titre}
                </Lien>
              </li>
            ))}
          </ul>
        </section>
      )}

      {d.sommaire.chapitres.length === 0 ? (
        <p className="m-0 text-texte-discret">Le Playbook n'a pas encore de chapitre.</p>
      ) : (
        <ul className="m-0 grid list-none gap-4 p-0 sm:grid-cols-2">
          {d.sommaire.chapitres.map((c) => (
            <li key={c.id} className={`${carte} flex flex-col gap-2`} data-testid="playbook-chapitre">
              <h2 className="m-0 text-lg font-black text-encre">
                <Lien url={c.lien} className={`inline-flex min-h-11 items-center text-encre no-underline hover:underline ${focus}`}>
                  {c.titre}
                </Lien>
              </h2>
              {c.pages.length === 0 ? (
                <p className="m-0 text-sm text-texte-discret">Aucune page pour l'instant.</p>
              ) : (
                <p className="m-0 text-sm text-encre-douce">{c.pages.length === 1 ? "Une page" : `${c.pages.length} pages`}</p>
              )}
            </li>
          ))}
        </ul>
      )}
    </Cadre>
  );
}

// Un chapitre

export function PlaybookChapitre() {
  const id = numero(useParams().id);
  const requete = useChapitrePlaybook(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const courant = `/app/playbook/chapitres/${id}`;
  const [annonce, annoncer] = useAnnouncer();
  useAnnonceDArrivee(Boolean(d), h1, annoncer);
  useFocusALArrivee(d ? `chapitre-${d.id}` : null, h1);
  if (!id || !d)
    return (
      <Cadre courant={courant}>
        <Ariane />
        <Attente
          requete={id ? requete : { ...requete, data: undefined, error: new ApiError(404, "not_found") }}
          quoi="le chapitre"
          titre="Chapitre introuvable"
          introuvable="Ce chapitre est introuvable, ou tu n'y as pas accès."
          h1={h1}
        />
      </Cadre>
    );
  return (
    <Cadre sommaire={d.sommaire} courant={courant}>
      <Ariane />
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <header className="flex flex-col gap-3">
        <p className={surtitre}>Chapitre</p>
        <h1 ref={h1} tabIndex={-1} className={titreH1}>
          {d.titre}
        </h1>
        {d.description_html && <HtmlPlaybook html={d.description_html} />}
        {d.coauteurs.length > 0 && (
          <div className="flex flex-wrap items-center gap-2 text-sm text-encre-douce">
            <span>Co-auteurs du chapitre :</span>
            <Auteurs personnes={d.coauteurs} />
          </div>
        )}
        {(d.gestes.ecrire || d.gestes.modifier) && (
          <p className="m-0 flex flex-wrap gap-2">
            {d.gestes.ecrire && (
              <Link to={`/playbook/chapitres/${d.id}/pages/nouvelle`} className={`${bouton} bg-encre text-white`}>
                Nouvelle page
              </Link>
            )}
            {d.gestes.modifier && (
              <Link to={`/playbook/chapitres/${d.id}/modifier`} className={boutonSecondaire}>
                Modifier le chapitre
              </Link>
            )}
          </p>
        )}
      </header>

      {d.pages.length === 0 ? (
        <p className="m-0 text-texte-discret">Aucune page pour l'instant.</p>
      ) : (
        <PagesDuChapitre chapitre={d} annoncer={annoncer} />
      )}
    </Cadre>
  );
}

// Les pages du chapitre, dans leur ordre ; qui écrit ici les monte et les
// descend d'un cran (v1 `playbook_chapters/show`). Après un geste, le focus
// reste sur le bouton de la même page, ou passe à l'autre quand la page arrive
// en haut ou en bas.
function PagesDuChapitre({ chapitre, annoncer }: { chapitre: ChapitrePlaybook; annoncer: (t: string) => void }) {
  const deplacer = useDeplacerPage(chapitre.id);
  const liste = useRef<HTMLOListElement>(null);
  const [apres, setApres] = useState<{ id: number; sens: "up" | "down"; n: number } | null>(null);
  const [alerte, setAlerte, nAlerte] = useAlertText();
  const alerteRef = useRef<HTMLParagraphElement>(null);

  useEffect(() => {
    if (!apres) return;
    const voulu = liste.current?.querySelector<HTMLElement>(`[data-deplacer="${apres.id}-${apres.sens}"]`);
    const autre = liste.current?.querySelector<HTMLElement>(`[data-deplacer="${apres.id}-${apres.sens === "up" ? "down" : "up"}"]`);
    (voulu ?? autre)?.focus();
  }, [apres, chapitre.pages]);
  useEffect(() => {
    if (nAlerte > 0) alerteRef.current?.focus();
  }, [nAlerte]);

  const bouger = (id: number, sens: "up" | "down") => {
    if (deplacer.isPending) return;
    setAlerte(null);
    deplacer.mutate(
      { id, sens },
      {
        onSuccess: (r) => {
          annoncer(r.notice);
          setApres((a) => ({ id, sens, n: (a?.n ?? 0) + 1 }));
        },
        onError: (err) => setAlerte(messageDuRefus(err) ?? "L'ordre n'a pas pu être enregistré. Réessaie."),
      },
    );
  };
  const n = chapitre.pages.length;
  return (
    <>
      <ol ref={liste} className="m-0 flex list-none flex-col gap-3 p-0">
        {chapitre.pages.map((p, i) => (
          <li key={p.id} className="flex items-center gap-2 rounded-xl border border-encre/10 bg-white px-4 py-2" data-testid="playbook-page">
            <div className="min-w-0 flex-1">
              <h2 className="m-0 flex flex-wrap items-center gap-2 text-base font-bold">
                <Lien url={p.lien} className={`inline-flex min-h-11 items-center text-prune underline ${focus}`}>
                  {p.titre}
                </Lien>
                {p.cle && (
                  <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre">
                    <span className="sr-only"> · </span>Page clé
                  </span>
                )}
                {p.statut && (
                  <>
                    <span className="sr-only"> · </span>
                    <Pastille statut={p.statut} />
                  </>
                )}
              </h2>
              {p.auteurs && <p className="m-0 pb-1 text-sm text-texte-discret">{p.auteurs}</p>}
            </div>
            {chapitre.gestes.ecrire && n > 1 && (
              <div className="flex flex-none gap-1">
                {i > 0 && (
                  <button
                    type="button"
                    data-deplacer={`${p.id}-up`}
                    aria-label={`Monter « ${p.titre} »`}
                    aria-disabled={deplacer.isPending || undefined}
                    onClick={() => bouger(p.id, "up")}
                    className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-encre-douce ring-1 ring-inset ring-encre/10 hover:bg-survol-liste ${focus}`}
                  >
                    <span aria-hidden="true">↑</span>
                  </button>
                )}
                {i < n - 1 && (
                  <button
                    type="button"
                    data-deplacer={`${p.id}-down`}
                    aria-label={`Descendre « ${p.titre} »`}
                    aria-disabled={deplacer.isPending || undefined}
                    onClick={() => bouger(p.id, "down")}
                    className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-encre-douce ring-1 ring-inset ring-encre/10 hover:bg-survol-liste ${focus}`}
                  >
                    <span aria-hidden="true">↓</span>
                  </button>
                )}
              </div>
            )}
          </li>
        ))}
      </ol>
      {alerte && (
        <p key={nAlerte} ref={alerteRef} tabIndex={-1} role="alert" className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {alerte}
        </p>
      )}
    </>
  );
}

// Une page

export function PlaybookPage() {
  const id = numero(useParams().id);
  const requete = usePagePlaybook(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const courant = `/app/playbook/pages/${id}`;
  // Le commentaire en cours vit ici : un rechargement raté ne l'efface pas.
  const [texte, setTexte] = useState("");
  const [annonce, annoncer] = useAnnouncer();
  // « Page créée. », « Page enregistrée. » : dit à l'arrivée, focus au titre.
  useAnnonceDArrivee(Boolean(d), h1, annoncer);
  useFocusALArrivee(d ? `page-${d.id}` : null, h1);
  if (!id || !d)
    return (
      <Cadre courant={courant}>
        <Ariane />
        <Attente
          requete={id ? requete : { ...requete, data: undefined, error: new ApiError(404, "not_found") }}
          quoi="la page"
          titre="Page introuvable"
          introuvable="Cette page est introuvable, ou elle n'est pas encore publiée."
          h1={h1}
        />
      </Cadre>
    );
  const cible: Cible = {
    ...d.fil,
    projet: { hub_id: d.hub_id, writable: d.fil_ouvert },
    recordingId: d.id,
    genre: "page",
    cles: [playbookPageKey(d.id), PLAYBOOK],
  };
  return (
    <Cadre sommaire={d.sommaire} courant={courant}>
      <Ariane>
        <Lien url={d.chapitre.lien} className={`inline-flex min-h-11 items-center text-encre-douce underline ${focus}`}>
          {d.chapitre.titre}
        </Lien>
      </Ariane>
      <p role="status" className="sr-only">
        {annonce}
      </p>

      <article className={`${carte} flex flex-col gap-4`}>
        <header className="flex flex-col gap-3">
          {d.statut && (
            <p className="m-0">
              <Pastille statut={d.statut} />
            </p>
          )}
          <h1 ref={h1} tabIndex={-1} className={titreH1}>
            {d.titre}
          </h1>
          <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-texte-discret" data-testid="playbook-auteurs">
            <span className="sr-only">Auteurs :</span>
            <Auteurs personnes={d.auteurs} />
            <span>{d.mis_a_jour}</span>
            {d.historique && (
              <Lien url={d.historique.lien} className={`inline-flex min-h-11 items-center underline ${focus}`}>
                {d.historique.libelle}
              </Lien>
            )}
          </div>
          {d.revision && <p className={`m-0 text-sm font-bold ${d.revision.echue ? "text-alerte" : "text-encre-douce"}`}>{d.revision.texte}</p>}
          {d.gestes.modifier && (
            <p className="m-0">
              <Link to={`/playbook/pages/${d.id}/modifier`} className={boutonSecondaire}>
                Modifier la page
              </Link>
            </p>
          )}
        </header>

        {d.corps_html ? (
          <HtmlPlaybook html={d.corps_html} />
        ) : (
          <p className="m-0 italic text-texte-discret">Cette page n'a pas encore de contenu.</p>
        )}

        {d.page_cle && <PageCle page={d} annoncer={annoncer} />}

        <Boosts boosts={d.fil.boosts} />
        <Abonnes cible={cible} annoncer={annoncer} />
      </article>

      {(d.precedente || d.suivante) && (
        <nav aria-label="Pages du chapitre" className="flex flex-wrap justify-between gap-3">
          {d.precedente ? (
            <Lien url={d.precedente.lien} rel="prev" className={`${boutonSecondaire} max-w-full`}>
              <span aria-hidden="true">←</span>&nbsp;<span className="sr-only">Page précédente : </span>
              <span className="[overflow-wrap:anywhere]">{d.precedente.titre}</span>
            </Lien>
          ) : (
            <span />
          )}
          {d.suivante && (
            <Lien url={d.suivante.lien} rel="next" className={`${boutonSecondaire} max-w-full`}>
              <span className="sr-only">Page suivante : </span>
              <span className="[overflow-wrap:anywhere]">{d.suivante.titre}</span>&nbsp;<span aria-hidden="true">→</span>
            </Lien>
          )}
        </nav>
      )}

      <section aria-labelledby="t-discussion" className="flex flex-col gap-3">
        <h2 id="t-discussion" className="m-0 text-xl font-black text-encre">
          Discussion
        </h2>
        <p className="m-0 text-encre-douce" data-testid="playbook-invite-commentaire">
          {d.invite_commentaire}
        </p>
        <Commentaires cible={cible} annoncer={annoncer} texte={texte} setTexte={setTexte} />
      </section>
    </Cadre>
  );
}

// « C'est une page clé : confirme que tu l'as lue. » Une fois lue, la phrase
// « Tu as lu cette page le … » prend la place du bouton, et le focus.
function PageCle({ page, annoncer }: { page: PagePlaybook; annoncer: (t: string) => void }) {
  const cle = page.page_cle!;
  const lu = useJaiLu(page.id);
  const [alerte, setAlerte, nAlerte] = useAlertText();
  const phraseLue = useRef<HTMLParagraphElement>(null);
  const alerteRef = useRef<HTMLParagraphElement>(null);
  const [vientDeLire, setVientDeLire] = useState(false);

  useEffect(() => {
    if (vientDeLire && cle.lue) phraseLue.current?.focus();
  }, [vientDeLire, cle.lue]);
  useEffect(() => {
    if (nAlerte > 0) alerteRef.current?.focus();
  }, [nAlerte]);

  const confirmer = () => {
    if (lu.isPending) return;
    setAlerte(null);
    lu.mutate(undefined, {
      onSuccess: (r) => {
        annoncer(r.notice);
        setVientDeLire(true);
      },
      onError: (e) => {
        const message = e instanceof ApiError ? (e.details as { error?: { message?: string } }).error?.message : undefined;
        setAlerte(message ?? "Ta lecture n'a pas pu être notée. Réessaie.");
      },
    });
  };

  return (
    <section aria-label="Page clé" className="flex flex-col gap-2 rounded-xl border border-prune/20 bg-tuile-lavande p-4" data-testid="playbook-page-cle">
      {cle.lue ? (
        <p ref={phraseLue} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
          {cle.lue}
        </p>
      ) : (
        <>
          <p className="m-0 text-encre">{cle.invite}</p>
          <div>
            <button type="button" onClick={confirmer} aria-disabled={lu.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
              {lu.isPending ? "Enregistrement…" : "J'ai lu"}
            </button>
          </div>
        </>
      )}
      {alerte && (
        <p key={nAlerte} ref={alerteRef} tabIndex={-1} role="alert" className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {alerte}
        </p>
      )}
      {cle.lecteurs && (
        <details className="text-sm text-encre-douce">
          <summary className={`inline-flex min-h-11 cursor-pointer items-center font-bold ${focus}`}>{cle.lecteurs.titre}</summary>
          {cle.lecteurs.noms && <p className="m-0">{cle.lecteurs.noms}</p>}
        </details>
      )}
    </section>
  );
}

// L'historique d'une page

export function PlaybookHistorique() {
  const id = numero(useParams().id);
  const requete = useHistoriquePlaybook(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const courant = `/app/playbook/pages/${id}`;
  useFocusALArrivee(d ? `historique-${d.id}` : null, h1);
  if (!id || !d)
    return (
      <Cadre courant={courant}>
        <Ariane />
        <Attente
          requete={id ? requete : { ...requete, data: undefined, error: new ApiError(404, "not_found") }}
          quoi="l'historique"
          titre="Page introuvable"
          introuvable="Cette page est introuvable, ou elle n'est pas encore publiée."
          h1={h1}
        />
      </Cadre>
    );
  return (
    <Cadre sommaire={d.sommaire} courant={courant}>
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Lien url={d.lien} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span> <span className="[overflow-wrap:anywhere]">{d.titre}</span>
        </Lien>
      </nav>
      <header className="flex flex-col gap-2">
        <h1 ref={h1} tabIndex={-1} className={titreH1}>
          Historique des versions
        </h1>
        <p className="m-0 max-w-[65ch] text-encre-douce">{d.intro}</p>
      </header>
      {d.versions.length === 0 ? (
        <p className="m-0 text-texte-discret">{d.vide}</p>
      ) : (
        <ol className="m-0 flex list-none flex-col gap-4 p-0">
          {d.versions.map((v, i) => (
            <li key={i} className={`${carte} flex flex-col gap-3`} data-testid="playbook-version">
              <h2 className="m-0 flex flex-wrap items-center gap-2 text-base font-bold text-encre">
                <span aria-hidden="true">{v.auteur.avatar_url ? <img src={v.auteur.avatar_url} alt="" className="h-7 w-7 rounded-full object-cover" /> : <Avatar name={v.auteur.nom} size={28} />}</span>
                <span className="[overflow-wrap:anywhere]">{v.libelle}</span>
              </h2>
              {v.titre && (
                <p className="m-0 text-sm">
                  Titre : <del className="bg-tuile-rose text-ton-erreur">{v.titre.avant}</del> <span aria-hidden="true">→</span>
                  <span className="sr-only">devient</span> <ins className="bg-tuile-lavande text-encre no-underline">{v.titre.apres}</ins>
                </p>
              )}
              {v.morceaux.length > 0 && (
                <p className="m-0 whitespace-pre-wrap text-[15px] leading-relaxed text-encre [overflow-wrap:anywhere]">
                  {v.morceaux.map((m, j) =>
                    m.genre === "retire" ? (
                      <del key={j} className="bg-tuile-rose text-ton-erreur">
                        <span className="sr-only">[retiré : </span>
                        {m.texte}
                        <span className="sr-only">]</span>
                      </del>
                    ) : m.genre === "ajoute" ? (
                      <ins key={j} className="bg-tuile-lavande text-encre no-underline">
                        <span className="sr-only">[ajouté : </span>
                        {m.texte}
                        <span className="sr-only">]</span>
                      </ins>
                    ) : (
                      <span key={j}>{m.texte}</span>
                    ),
                  )}
                </p>
              )}
            </li>
          ))}
        </ol>
      )}
    </Cadre>
  );
}
