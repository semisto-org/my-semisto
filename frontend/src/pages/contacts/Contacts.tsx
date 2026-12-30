import { useEffect, useId, useMemo, useRef, useState } from "react";
import { Link, useLocation, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { urlExport, useContacts, useFicheCrm, usePromouvoirContact, type LigneContact, type ListeContacts } from "../../api/contacts";
import { useMe } from "../../api/me";
import { ecartEnJours, ilYa, jourDe } from "../../lib/dates";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Icon } from "../../ui/Icon";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { Tiroir } from "../../ui/Tiroir";
import { SegmentedControl } from "../../ui/Champs";
import { OrganisationLogo } from "../../ui/OrganisationLogo";
import { Coordonnees, Etiquettes as EtiquettesFiche, Liees, siteName } from "./Fiche";
import { boutonCreer } from "../academy/CadreAcademy";
import { bouton, carte, CelluleContact, focus, Lien, ligneTableau, Pagination, pluriel, Tableau, Vide } from "../academy/annuaire/Cadre";
import { BarreFiltres, Recherche, useFiltres } from "../academy/annuaire/Filtres";
import { ContactsLens } from "./LensNav";

// v2 (C1) : la liste de la lentille Contacts, d'après l'écran v1
// `/contacto/contacts` (`contacts/_list`) : Personnes ou Organisations, la
// recherche dans tous les champs, les filtres Étiquette et Accès (personnes),
// deux tris (Nom, Mise à jour), 60 par page, et l'export CSV du même filtre.
// Chaque rangée ouvre la fiche (v2) ou son aperçu dans un tiroir (?preview=) ;
// les doublons et la fusion ont leur écran React (`/doublons`, `/fusion`).

const NBSP = "\u00a0";

// « il y a 3 jours », puis la date au-delà d'un mois.
function depuis(iso: string) {
  if (-ecartEnJours(jourDe(iso), jourDe(new Date())) <= 31) return ilYa(iso);
  return `le ${new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric" }).format(new Date(iso))}`;
}

export function Contacts() {
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("contacto") : null;
  const { params: adresse, poser } = useFiltres();
  // L'aperçu ouvert (?preview=) et l'affichage (?display=) ne relisent pas la liste et ne partent pas dans l'export.
  const sansApercu = (() => {
    const p = new URLSearchParams(adresse);
    p.delete("preview");
    p.delete("display");
    return p.toString();
  })();
  const params = useMemo(() => new URLSearchParams(sansApercu), [sansApercu]);
  const apercu = Number(adresse.get("preview"));
  const [, setAdresse] = useSearchParams();
  // Ouvrir ou fermer l'aperçu garde la page, la recherche et les filtres.
  const poserApercu = (id: number | null) =>
    setAdresse(
      (avant) => {
        const p = new URLSearchParams(avant);
        if (id) p.set("preview", String(id));
        else p.delete("preview");
        return p;
      },
      { replace: true },
    );
  // The organisations open as cards, their logo first; `?display=list` is the table.
  const table = adresse.get("display") === "list";
  const poserTable = (on: boolean) =>
    setAdresse(
      (avant) => {
        const p = new URLSearchParams(avant);
        if (on) p.set("display", "list");
        else p.delete("display");
        return p;
      },
      { replace: true },
    );
  const requete = useContacts(params, lentille === true);
  const titre = useRef<HTMLHeadingElement>(null);
  // Arriving after a deletion (the Shell shows the message): focus goes to the
  // page title once the list is read, never to the body.
  const location = useLocation();
  const [arrivalMessage] = useState(() => (location.state as { message?: string } | null)?.message ?? "");
  const arrivalFocused = useRef(false);
  useEffect(() => {
    if (!arrivalMessage || !requete.data || arrivalFocused.current) return;
    arrivalFocused.current = true;
    titre.current?.focus();
  }, [arrivalMessage, requete.data]);
  const refuse = lentille === false || (requete.error instanceof ApiError && requete.error.status === 403);
  const d = requete.data;

  return (
    <ContactsLens>
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <div className="min-w-0">
          <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
            Contacts
          </h1>
        </div>
        {d && !refuse && (
          <div data-page-actions="" className="flex flex-wrap items-center gap-2">
            {d.total <= d.export_max ? (
              <a href={urlExport(params)} download className={`${bouton} border border-encre/20 text-encre`} data-testid="contacts-export">
                Exporter en CSV
              </a>
            ) : (
              <p className="m-0 max-w-xs text-xs text-texte-discret" data-testid="contacts-export-limite">
                L'export CSV est limité à {d.export_max.toLocaleString("fr-BE")} contacts : affine la recherche ou les filtres pour exporter.
              </p>
            )}
            <Lien url={d.liens.doublons} className={`${bouton} border border-encre/20 text-encre`}>
              Doublons
            </Lien>
            <Lien url={d.liens.fusion} className={`${bouton} border border-encre/20 text-encre`}>
              Fusionner
            </Lien>
            <Lien url={d.liens.nouveau} className={boutonCreer} data-testid="contacts-nouveau">
              <span aria-hidden="true">+</span>Nouveau contact
            </Lien>
          </div>
        )}
      </header>

      {refuse ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">Les Contacts sont réservés aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des contacts…
        </p>
      ) : requete.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les contacts.</p>
          <button
            type="button"
            onClick={() => {
              void requete.refetch().then(() => titre.current?.focus());
            }}
            className={`${bouton} bg-encre text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : d ? (
        <Contenu d={d} params={params} poser={poser} chargement={requete.isPlaceholderData} onApercu={poserApercu} table={table} onTable={poserTable} />
      ) : null}
      {lentille === true && Number.isInteger(apercu) && apercu > 0 && <Apercu id={apercu} onFermer={() => poserApercu(null)} />}
    </div>
    </ContactsLens>
  );
}

// Les liens qui changent la famille ou le tri gardent la recherche et
// l'étiquette ; la page repart de 1, le filtre Accès (propre aux personnes)
// tombe en changeant de famille, comme en v1.
function avec(params: URLSearchParams, changements: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  p.delete("page");
  Object.entries(changements).forEach(([cle, valeur]) => (valeur ? p.set(cle, valeur) : p.delete(cle)));
  const s = p.toString();
  return s ? `?${s}` : "?";
}

function Contenu({
  d,
  params,
  poser,
  chargement,
  onApercu,
  table,
  onTable,
}: {
  d: ListeContacts;
  params: URLSearchParams;
  poser: (cle: string, valeur: string) => void;
  chargement: boolean;
  onApercu: (id: number) => void;
  table: boolean;
  onTable: (on: boolean) => void;
}) {
  const f = d.filtres;
  // Every link of the page keeps the chosen display.
  const lien = (changements: Record<string, string | null>) => avec(params, { ...changements, display: table ? "list" : null });
  const personnes = d.type === "person";
  const filtre = Boolean(f.q || f.tag_id || f.acces);
  const promouvoir = usePromouvoirContact();
  const [annonce, setAnnonce] = useState("");
  const [erreur, setErreur] = useState<{ texte: string; n: number } | null>(null);
  const [promu, setPromu] = useState<{ id: number; avant: ListeContacts } | null>(null);
  // La promotion se confirme dans la cellule (plus de `window.confirm`).
  const [aConfirmer, setAConfirmer] = useState<number | null>(null);
  const location = useLocation();
  const familleFocalisee = useRef<string | null>(null);
  const statut = useRef<HTMLParagraphElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);

  const annoncer = (texte: string) => setAnnonce((a) => (a === texte ? `${texte}${NBSP}` : texte));

  // Après la promotion, une fois la liste relue, le focus va au nom de la
  // personne (la cellule Accès a changé) : jamais perdu sur la page.
  useEffect(() => {
    if (promu === null || chargement || d === promu.avant) return;
    const lien = document.querySelector<HTMLElement>(`[data-contact-id="${promu.id}"] [data-testid=contact-nom]`);
    (lien ?? statut.current)?.focus();
    setPromu(null);
  }, [promu, chargement, d]);

  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);

  // Après le lien « n organisations correspondent aussi », le lien disparaît :
  // le focus va à l'onglet de la famille ouverte, une fois la liste relue.
  useEffect(() => {
    const voulu = (location.state as { famille?: string } | null)?.famille;
    if (!voulu || chargement || d.type !== voulu || familleFocalisee.current === location.key) return;
    familleFocalisee.current = location.key;
    document.querySelector<HTMLElement>(`[data-testid=contacts-type-${voulu}]`)?.focus();
  }, [location, chargement, d.type]);

  const lancerPromotion = (c: LigneContact) => {
    if (promouvoir.isPending) return;
    setErreur(null);
    promouvoir.mutate(c.id, {
      onSettled: () => setAConfirmer(null),
      onSuccess: (r) => {
        annoncer(r.already_member ? `${c.nom} était déjà membre de l'ASBL.` : `${c.nom} est maintenant membre de l'ASBL.`);
        setPromu({ id: c.id, avant: d });
      },
      onError: (e) => {
        const code = e instanceof ApiError ? e.code : "";
        const texte =
          code === "email_required"
            ? `${c.nom} n'a pas d'e-mail : ajoute-le sur sa fiche pour ouvrir l'accès à My Semisto.`
            : e instanceof ApiError && e.status === 403
              ? "Seul·e un·e admin du hub peut promouvoir un contact."
              : "La promotion n'a pas abouti. Réessaie.";
        setErreur((avant) => ({ texte, n: (avant?.n ?? 0) + 1 }));
      },
    });
  };

  const tri = (cle: "nom" | "maj") => {
    const actif = f.tri === cle;
    const prochain = actif && f.sens === "asc" ? "desc" : "asc";
    return {
      actif,
      aria: (actif ? (f.sens === "asc" ? "ascending" : "descending") : "none") as "ascending" | "descending" | "none",
      url: lien({ sort: cle, direction: prochain }),
      fleche: actif ? (f.sens === "desc" ? "▾" : "▴") : "",
    };
  };
  const enTete = (cle: "nom" | "maj", libelle: string) => {
    const t = tri(cle);
    return (
      <Link
        to={t.url}
        className={`inline-flex min-h-11 items-center gap-1 uppercase no-underline hover:text-encre ${t.actif ? "text-prune" : ""} ${focus}`}
        data-testid={`contacts-tri-${cle}`}
      >
        {libelle}
        <span aria-hidden="true">{t.fleche}</span>
        {t.actif && <span className="sr-only">{f.sens === "desc" ? ", tri décroissant" : ", tri croissant"}</span>}
      </Link>
    );
  };

  const cards = !personnes && !table;
  const autre = personnes ? "organisation" : "person";
  const entetes = [
    { libelle: enTete("nom", "Contact"), tri: tri("nom").aria },
    ...(personnes ? [{ libelle: "Organisations" }] : [{ libelle: "Site web" }, { libelle: "Personnes" }]),
    { libelle: "Étiquettes" },
    ...(personnes ? [{ libelle: "Accès My Semisto" }, { libelle: "Dernière connexion" }] : []),
    { libelle: enTete("maj", "Mise à jour"), tri: tri("maj").aria, droite: true },
    { libelle: <span className="sr-only">Aperçu</span> },
  ];

  return (
    <>
      <nav aria-label="Type de contact" className="-mt-2">
        <ul className="m-0 inline-flex list-none gap-1 rounded-full bg-encre/5 p-1">
          {(
            [
              ["person", "Personnes"],
              ["organisation", "Organisations"],
            ] as const
          ).map(([type, libelle]) => (
            <li key={type}>
              <Link
                to={lien({ type: type === "person" ? null : type, access: null })}
                aria-current={d.type === type ? "page" : undefined}
                className={`inline-flex min-h-11 items-center rounded-full px-4 text-[15px] no-underline ${focus} ${
                  d.type === type ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
                data-testid={`contacts-type-${type}`}
              >
                {libelle}
              </Link>
            </li>
          ))}
        </ul>
      </nav>

      <BarreFiltres actifs={filtre} garder={["type", "display"]}>
        <Recherche onChercher={(q) => poser("q", q)} testId="contacts-q" />
        <ListeCherchable
          etiquette="Filtrer par étiquette"
          testId="contacts-etiquette"
          className="w-full sm:w-64"
          valeur={f.tag_id ? String(f.tag_id) : ""}
          options={[{ valeur: "", libelle: "Toutes les étiquettes" }, ...d.etiquettes.map((t) => ({ valeur: String(t.id), libelle: t.nom }))]}
          onChoisir={(v) => poser("tag_id", v)}
        />
        {personnes && (
          <ListeCherchable
            etiquette="Filtrer par accès à My Semisto"
            testId="contacts-acces"
            className="w-full sm:w-56"
            valeur={f.acces ?? ""}
            options={[
              { valeur: "", libelle: "Accès : tous" },
              { valeur: "on", libelle: "Accès activé" },
              { valeur: "off", libelle: "Accès désactivé" },
            ]}
            onChoisir={(v) => poser("access", v)}
          />
        )}
      </BarreFiltres>

      <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
        <p role="status" className="m-0 text-sm text-texte-discret" aria-busy={chargement} data-testid="contacts-compte">
          {personnes ? pluriel(d.total, "personne", "personnes", "Aucune personne") : pluriel(d.total, "organisation", "organisations", "Aucune organisation")}
        </p>
        {d.autre_famille ? (
          <Link
            to={lien({ type: autre === "person" ? null : autre, access: null })}
            state={{ famille: autre }}
            className={`inline-flex min-h-11 items-center text-sm text-prune underline underline-offset-2 ${focus}`}
            data-testid="contacts-autre-famille"
          >
            {autre === "organisation"
              ? d.autre_famille === 1
                ? `1 organisation correspond aussi à « ${f.q} »`
                : `${d.autre_famille} organisations correspondent aussi à « ${f.q} »`
              : d.autre_famille === 1
                ? `1 personne correspond aussi à « ${f.q} »`
                : `${d.autre_famille} personnes correspondent aussi à « ${f.q} »`}
          </Link>
        ) : null}
        {!personnes && (
          <div className="ml-auto flex flex-wrap items-center gap-x-4 gap-y-2 max-sm:w-full max-sm:justify-between">
            {cards && d.lignes.length > 1 && (
              <p className="m-0 flex items-center gap-3 text-sm text-texte-discret">
                Trier par
                {(
                  [
                    ["nom", "nom", "asc"],
                    ["maj", "mise à jour", "desc"],
                  ] as const
                ).map(([cle, libelle, sens]) => (
                  <Link
                    key={cle}
                    to={lien({ sort: cle, direction: sens })}
                    aria-current={f.tri === cle ? "true" : undefined}
                    className={`inline-flex min-h-11 items-center underline-offset-4 ${f.tri === cle ? "font-bold text-encre underline decoration-2 decoration-prune" : "text-encre-douce no-underline hover:underline"} ${focus}`}
                    data-testid={`contacts-cartes-tri-${cle}`}
                  >
                    {libelle}
                  </Link>
                ))}
              </p>
            )}
            <SegmentedControl
              label="Affichage"
              choix={[
                { valeur: "cards", libelle: "Cartes" },
                { valeur: "list", libelle: "Liste" },
              ]}
              valeur={table ? "list" : "cards"}
              onChange={(v) => onTable(v === "list")}
            />
          </div>
        )}
      </div>
      <p
        ref={statut}
        tabIndex={-1}
        role="status"
        className={`m-0 text-sm font-semibold text-ton-succes focus:outline-none ${annonce ? "" : "sr-only"}`}
        data-testid="contacts-annonce"
      >
        {annonce}
      </p>
      {erreur && (
        <p
          key={erreur.n}
          ref={alerte}
          tabIndex={-1}
          role="alert"
          className="m-0 text-sm font-semibold text-encre focus:outline-none"
          data-testid="contacts-erreur"
        >
          {erreur.texte}
        </p>
      )}

      {d.lignes.length > 0 ? (
        cards ? (
          <>
            <OrganisationCards contacts={d.lignes} onPreview={onApercu} />
            <Pagination page={d.page} pages={d.pages} />
          </>
        ) : (
        <>
          <Tableau nom={personnes ? "Personnes" : "Organisations"} testId="contacts-tableau" entetes={entetes}>
            {d.lignes.map((c) => (
              <tr key={c.id} className={ligneTableau} data-testid="contacts-ligne" data-contact-id={c.id}>
                <CelluleContact
                  contact={c}
                  avant={personnes ? undefined : <OrganisationLogo name={c.nom} src={c.logo_url} size={44} />}
                  action={<PreviewButton name={c.nom} onClick={() => onApercu(c.id)} className="flex-none sm:hidden" testId="contact-apercu-mobile" />}
                />
                {personnes && (
                  <td className="px-3 py-2 align-middle text-sm text-encre-douce" data-testid="contact-organisations">
                    {c.organisations.length > 0 ? c.organisations.join(", ") : <Aucun />}
                  </td>
                )}
                {!personnes && (
                  <>
                    <td className="px-3 py-2 align-middle text-sm" data-testid="organisation-site">
                      {c.site ? <SiteLink url={c.site} /> : <Aucun dit="aucun" />}
                    </td>
                    <td className="px-3 py-2 align-middle text-sm tabular-nums text-encre-douce">{c.personnes ? c.personnes : <Aucun />}</td>
                  </>
                )}
                <td className="px-3 py-2 align-middle" data-testid="contact-etiquettes">
                  <Etiquettes noms={c.etiquettes} />
                </td>
                {personnes && (
                  <>
                    <td className="px-3 py-2 align-middle" data-testid="contact-acces">
                      <Acces
                        c={c}
                        enCours={promouvoir.isPending ? promouvoir.variables : null}
                        ouvert={aConfirmer === c.id}
                        onOuvrir={() => setAConfirmer((o) => (o === c.id ? null : c.id))}
                        onAnnuler={() => {
                          setAConfirmer(null);
                          document.querySelector<HTMLElement>(`[data-contact-id="${c.id}"] [data-testid=contact-promouvoir]`)?.focus();
                        }}
                        onPromouvoir={() => lancerPromotion(c)}
                      />
                    </td>
                    <td className="whitespace-nowrap px-3 py-2 align-middle text-xs" data-testid="contact-connexion">
                      {c.derniere_visite ? (
                        <time dateTime={c.derniere_visite} className="text-encre-douce">
                          {depuis(c.derniere_visite)}
                        </time>
                      ) : c.jamais_venu ? (
                        <span className="text-texte-discret">Jamais</span>
                      ) : (
                        <Aucun dit="pas d'accès" />
                      )}
                    </td>
                  </>
                )}
                <td className="whitespace-nowrap px-3 py-2 text-right align-middle text-xs text-texte-discret" data-testid="contact-maj">
                  <time dateTime={c.mis_a_jour}>{depuis(c.mis_a_jour)}</time>
                </td>
                <td className="px-1 py-1 text-right align-middle">
                  <PreviewButton name={c.nom} onClick={() => onApercu(c.id)} className="max-sm:hidden" testId="contact-apercu" />
                </td>
              </tr>
            ))}
          </Tableau>
          <Pagination page={d.page} pages={d.pages} />
        </>
        )
      ) : filtre ? (
        <Vide
          titre="Aucun contact trouvé"
          texte={f.q ? `Aucun contact ne correspond à « ${f.q} ». Essaie un autre terme.` : "Aucun contact ne correspond à ces filtres."}
        />
      ) : (
        <Vide titre="Aucun contact" texte="Ajoute tes premiers contacts pour construire le carnet du hub." />
      )}
    </>
  );
}

// The wall of the organisations: the logo first, whole on white, then the name,
// the town, the people linked to it and the website. The whole card opens the
// record; the eye, its preview (not on a phone, where it would cover the logo).
function OrganisationCards({ contacts, onPreview }: { contacts: LigneContact[]; onPreview: (id: number) => void }) {
  return (
    <ul
      aria-label="Organisations"
      tabIndex={-1}
      data-pagination-cible
      className="m-0 grid list-none grid-cols-2 gap-3 p-0 focus:outline-none sm:grid-cols-[repeat(auto-fill,minmax(210px,1fr))] sm:gap-4"
      data-testid="organisation-cards"
    >
      {contacts.map((c) => (
        <li
          key={c.id}
          className={`${carte} group relative flex min-w-0 flex-col overflow-hidden transition-shadow focus-within:shadow-[0_2px_4px_rgba(26,26,26,.06),0_14px_32px_rgba(43,40,64,.12)] hover:shadow-[0_2px_4px_rgba(26,26,26,.06),0_14px_32px_rgba(43,40,64,.12)] motion-reduce:transition-none`}
          data-contact-id={c.id}
          data-testid="organisation-card"
        >
          <OrganisationLogo name={c.nom} src={c.logo_url} size={128} shape="banner" />
          <div className="flex flex-1 flex-col gap-1 border-t border-encre/8 px-4 pb-4 pt-3">
            <Lien
              url={c.url}
              className="line-clamp-2 font-black leading-snug text-encre no-underline [overflow-wrap:anywhere] after:absolute after:inset-0 after:rounded-[22px] after:content-[''] group-hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:-outline-offset-2 focus-visible:after:outline-prune"
              data-testid="contact-nom"
            >
              {c.nom}
            </Lien>
            {(c.ville || !!c.personnes) && (
              <span className="text-sm text-encre-douce">{[c.ville, c.personnes ? pluriel(c.personnes, "personne", "personnes").replace(" ", "\u00a0") : null].filter(Boolean).join(" · ")}</span>
            )}
            {c.site && (
              <span className="relative z-10 min-w-0 self-start max-sm:hidden">
                <SiteLink url={c.site} />
              </span>
            )}
            {c.etiquettes.length > 0 && (
              <span className="mt-auto pt-2">
                <Etiquettes noms={c.etiquettes} />
              </span>
            )}
          </div>
          <PreviewButton
            name={c.nom}
            onClick={() => onPreview(c.id)}
            className="absolute right-1.5 top-1.5 z-10 bg-white/85 max-sm:hidden sm:opacity-0 sm:group-focus-within:opacity-100 sm:group-hover:opacity-100"
            testId="contact-apercu"
          />
        </li>
      ))}
    </ul>
  );
}

const SiteLink = ({ url }: { url: string }) => (
  <a
    href={url}
    target="_blank"
    rel="noopener noreferrer"
    title={url}
    className={`block max-w-[26ch] truncate text-sm text-prune underline decoration-prune/40 underline-offset-2 hover:decoration-prune ${focus}`}
  >
    {siteName(url)}
  </a>
);

// Une cellule vide : un tiret pour l'œil, une phrase pour le lecteur d'écran.
function Aucun({ dit = "aucune" }: { dit?: string }) {
  return (
    <>
      <span aria-hidden="true" className="text-texte-discret">
        -
      </span>
      <span className="sr-only">{dit}</span>
    </>
  );
}

// Deux étiquettes, puis « +n » (leur vraie maison est le filtre) ; le lecteur
// d'écran les entend toutes.
function Etiquettes({ noms }: { noms: string[] }) {
  if (noms.length === 0) return <Aucun />;
  const reste = noms.slice(2);
  return (
    <span className="flex flex-wrap items-center gap-1">
      {noms.slice(0, 2).map((e) => (
        <span key={e} className="rounded-full bg-encre/5 px-2 py-0.5 text-xs text-encre-douce">
          {e}
        </span>
      ))}
      {reste.length > 0 && (
        <>
          <span aria-hidden="true" className="text-xs text-texte-discret">
            +{reste.length}
          </span>
          <span className="sr-only">, {reste.join(", ")}</span>
        </>
      )}
    </span>
  );
}

// La cellule « Accès My Semisto » (v1 `contacts/_portal_toggle`) : l'état
// d'adhésion, ou la promotion, pour les admins du hub seulement.
function Acces({
  c,
  enCours,
  ouvert,
  onOuvrir,
  onAnnuler,
  onPromouvoir,
}: {
  c: LigneContact;
  enCours: number | null | undefined;
  ouvert: boolean;
  onOuvrir: () => void;
  onAnnuler: () => void;
  onPromouvoir: () => void;
}) {
  if (c.acces === "membre") {
    return (
      <span className="inline-flex items-center gap-1.5 rounded-full border border-ton-succes/20 bg-tuile-pousse px-2.5 py-0.5 text-xs font-semibold text-ton-succes">
        <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full bg-ton-succes" />
        Membre ASBL
      </span>
    );
  }
  if (c.acces === "sans_email") {
    return (
      <span className="inline-flex flex-col">
        <span className="text-xs text-texte-discret">Pas d'e-mail</span>
        <span className="text-xs text-texte-discret">Ajoute un e-mail au contact pour ouvrir l'accès.</span>
      </span>
    );
  }
  if (c.acces === "promouvoir") {
    const pendant = enCours === c.id;
    return (
      <div className="flex flex-col items-start gap-2">
        <button
          type="button"
          aria-disabled={enCours != null}
          aria-expanded={ouvert}
          onClick={() => {
            if (enCours == null) onOuvrir();
          }}
          className={`inline-flex min-h-11 items-center gap-1.5 whitespace-nowrap rounded-full border border-encre/20 px-3 text-xs font-semibold text-encre-douce hover:border-prune hover:text-encre aria-disabled:opacity-60 ${focus}`}
          data-testid="contact-promouvoir"
        >
          <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full bg-texte-discret" />
          {pendant ? "Promotion…" : "Promouvoir en membre"}
          <span className="sr-only"> : {c.nom}</span>
        </button>
        {ouvert && (
          <ConfirmationEnLigne
            texte={`Promouvoir ${c.nom} en membre adhérent ? L'adhésion est offerte et la personne reçoit l'e-mail de bienvenue avec l'accès à My Semisto.`}
            libelle="Promouvoir"
            envoi={pendant}
            onConfirmer={onPromouvoir}
            onAnnuler={onAnnuler}
            testId="contact-promouvoir-confirmer"
          />
        )}
      </div>
    );
  }
  return <Aucun dit="réservé aux admins du hub" />;
}

// L'aperçu d'une fiche, sans quitter la liste : coordonnées, étiquettes,
// organisations ou personnes liées, puis la fiche complète ou sa modification.
function Apercu({ id, onFermer }: { id: number; onFermer: () => void }) {
  const requete = useFicheCrm(id);
  const titreId = useId();
  const d = requete.data;
  const introuvable = requete.error instanceof ApiError && (requete.error.status === 404 || requete.error.status === 403);
  return (
    <Tiroir titreId={titreId} onFermer={onFermer}>
      <article className="flex flex-col gap-4 px-6 pb-6 pt-[max(1rem,env(safe-area-inset-top))]" data-testid="contacts-apercu">
        <div className="flex items-start justify-between gap-3">
          {d?.contact.organisation && <OrganisationLogo name={d.contact.nom} src={d.contact.logo_url} size={64} />}
          <div className="min-w-0 flex-1 self-center">
            <p className="m-0 text-xs font-semibold uppercase tracking-[0.13em] text-texte-discret">
              {d ? (d.contact.organisation ? "Organisation" : "Personne") : "Aperçu"}
            </p>
            <h2 id={titreId} className="m-0 text-xl font-black text-encre [overflow-wrap:anywhere]">
              {d?.contact.nom ?? "Aperçu du contact"}
            </h2>
          </div>
          <button
            type="button"
            onClick={onFermer}
            className={`inline-flex min-h-11 min-w-11 flex-none items-center justify-center rounded-full border border-encre/20 text-encre ${focus}`}
            data-testid="contacts-apercu-fermer"
          >
            <span aria-hidden="true">×</span>
            <span className="sr-only">Fermer l'aperçu</span>
          </button>
        </div>
        {introuvable ? (
          <p role="alert" className="m-0 text-encre-douce">
            Ce contact n'existe pas, ou plus, dans ce hub.
          </p>
        ) : requete.isPending ? (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de l'aperçu…
          </p>
        ) : !d ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger l'aperçu.</p>
            <button type="button" onClick={() => void requete.refetch()} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <>
            <Coordonnees c={d.contact} />
            <EtiquettesFiche noms={d.contact.etiquettes} />
            <Liees liees={d.contact.liees} titreId={`${titreId}-liees`} organisations={!d.contact.organisation} />
            <div className="flex flex-wrap gap-2">
              <Lien url={`/app/contacts/${d.contact.id}`} className={`${bouton} bg-encre text-white`} data-testid="contacts-apercu-fiche">
                Ouvrir la fiche
              </Lien>
              <Lien url={d.liens.modifier} className={`${bouton} border border-encre/20 text-encre`}>
                Modifier
              </Lien>
            </div>
          </>
        )}
      </article>
    </Tiroir>
  );
}

// The « Aperçu » eye. On phones it sits next to the name (the table scrolls
// sideways and the last column is out of reach); from `sm` up, in its column.
function PreviewButton({ name, onClick, className, testId }: { name: string; onClick: () => void; className: string; testId: string }) {
  return (
    <button
      type="button"
      data-ouvre-tiroir
      onClick={onClick}
      aria-label={`Aperçu de ${name}`}
      title="Aperçu"
      className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-full text-texte-discret hover:bg-survol-liste hover:text-encre ${focus} ${className}`}
      data-testid={testId}
    >
      <Icon name="oeil" />
    </button>
  );
}
