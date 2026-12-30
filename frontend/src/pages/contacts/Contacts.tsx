import { useEffect, useId, useMemo, useRef, useState } from "react";
import { Link, useLocation, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { urlExport, useContacts, useCrmRecord, usePromoteContact, type ContactRow, type ContactList } from "../../api/contacts";
import { useMe } from "../../api/me";
import { gapInDays, itYa, dayOf } from "../../lib/dates";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Icon } from "../../ui/Icon";
import { SearchableList } from "../../ui/SearchableList";
import { SideDrawer } from "../../ui/Drawer";
import { SegmentedControl } from "../../ui/Fields";
import { OrganisationLogo } from "../../ui/OrganisationLogo";
import { Coordinates, Labels as RecordLabels, Linked, siteName } from "./Record";
import { createButton as createButtonClass } from "../academy/AcademyLayout";
import { button as buttonClass, card as cardClass, ContactCell, focus, AppLink, tableRow as tableRowClass, Pagination, plural, Table, EmptyState } from "../academy/directory/Layout";
import { FilterBar, Search, useFilters } from "../academy/directory/Filters";
import { ContactsLens } from "./LensNav";

// v2 (C1) : la liste de la lentille Contacts, d'après l'écran v1
// `/contacto/contacts` (`contacts/_list`) : Personnes ou Organisations, la
// recherche dans tous les champs, les filtres Étiquette et Accès (personnes),
// deux tris (Nom, Mise à jour), 60 par page, et l'export CSV du même filtre.
// Chaque rangée ouvre la fiche (v2) ou son aperçu dans un tiroir (?preview=) ;
// les doublons et la fusion ont leur écran React (`/doublons`, `/fusion`).

const NBSP = "\u00a0";

// « il y a 3 jours », puis la date au-delà d'un mois.
function from(iso: string) {
  if (-gapInDays(dayOf(iso), dayOf(new Date())) <= 31) return itYa(iso);
  return `le ${new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric" }).format(new Date(iso))}`;
}

export function Contacts() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("contacto") : null;
  const { params: address, set } = useFilters();
  // L'aperçu ouvert (?preview=) et l'affichage (?display=) ne relisent pas la liste et ne partent pas dans l'export.
  const withoutPreview = (() => {
    const p = new URLSearchParams(address);
    p.delete("preview");
    p.delete("display");
    return p.toString();
  })();
  const params = useMemo(() => new URLSearchParams(withoutPreview), [withoutPreview]);
  const preview = Number(address.get("preview"));
  const [, setAddress] = useSearchParams();
  // Ouvrir ou fermer l'aperçu garde la page, la recherche et les filtres.
  const setPreview = (id: number | null) =>
    setAddress(
      (before) => {
        const p = new URLSearchParams(before);
        if (id) p.set("preview", String(id));
        else p.delete("preview");
        return p;
      },
      { replace: true },
    );
  // The organisations open as cards, their logo first; `?display=list` is the table.
  const table = address.get("display") === "list";
  const setTable = (on: boolean) =>
    setAddress(
      (before) => {
        const p = new URLSearchParams(before);
        if (on) p.set("display", "list");
        else p.delete("display");
        return p;
      },
      { replace: true },
    );
  const query = useContacts(params, lens === true);
  const title = useRef<HTMLHeadingElement>(null);
  // Arriving after a deletion (the Shell shows the message): focus goes to the
  // page title once the list is read, never to the body.
  const location = useLocation();
  const [arrivalMessage] = useState(() => (location.state as { message?: string } | null)?.message ?? "");
  const arrivalFocused = useRef(false);
  useEffect(() => {
    if (!arrivalMessage || !query.data || arrivalFocused.current) return;
    arrivalFocused.current = true;
    title.current?.focus();
  }, [arrivalMessage, query.data]);
  const refuse = lens === false || (query.error instanceof ApiError && query.error.status === 403);
  const d = query.data;

  return (
    <ContactsLens>
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <div className="min-w-0">
          <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
            Contacts
          </h1>
        </div>
        {d && !refuse && (
          <div data-page-actions="" className="flex flex-wrap items-center gap-2">
            {d.total <= d.export_max ? (
              <a href={urlExport(params)} download className={`${buttonClass} border border-encre/20 text-encre`} data-testid="contacts-export">
                Exporter en CSV
              </a>
            ) : (
              <p className="m-0 max-w-xs text-xs text-texte-discret" data-testid="contacts-export-limite">
                L'export CSV est limité à {d.export_max.toLocaleString("fr-BE")} contacts : affine la recherche ou les filtres pour exporter.
              </p>
            )}
            <AppLink url={d.liens.doublons} className={`${buttonClass} border border-encre/20 text-encre`}>
              Doublons
            </AppLink>
            <AppLink url={d.liens.fusion} className={`${buttonClass} border border-encre/20 text-encre`}>
              Fusionner
            </AppLink>
            <AppLink url={d.liens.nouveau} className={createButtonClass} data-testid="contacts-nouveau">
              <span aria-hidden="true">+</span>Nouveau contact
            </AppLink>
          </div>
        )}
      </header>

      {refuse ? (
        <div role="alert" className={`${cardClass} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">Les Contacts sont réservés aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des contacts…
        </p>
      ) : query.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les contacts.</p>
          <button
            type="button"
            onClick={() => {
              void query.refetch().then(() => title.current?.focus());
            }}
            className={`${buttonClass} bg-encre text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : d ? (
        <Content d={d} params={params} set={set} chargement={query.isPlaceholderData} onPreview={setPreview} table={table} onTable={setTable} />
      ) : null}
      {lens === true && Number.isInteger(preview) && preview > 0 && <Preview id={preview} onClose={() => setPreview(null)} />}
    </div>
    </ContactsLens>
  );
}

// Les liens qui changent la famille ou le tri gardent la recherche et
// l'étiquette ; la page repart de 1, le filtre Accès (propre aux personnes)
// tombe en changeant de famille, comme en v1.
function withIt(params: URLSearchParams, changements: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  p.delete("page");
  Object.entries(changements).forEach(([key, value]) => (value ? p.set(key, value) : p.delete(key)));
  const s = p.toString();
  return s ? `?${s}` : "?";
}

function Content({
  d,
  params,
  set,
  chargement: loading,
  onPreview,
  table,
  onTable,
}: {
  d: ContactList;
  params: URLSearchParams;
  set: (key: string, value: string) => void;
  chargement: boolean;
  onPreview: (id: number) => void;
  table: boolean;
  onTable: (on: boolean) => void;
}) {
  const f = d.filtres;
  // Every link of the page keeps the chosen display.
  const link = (changements: Record<string, string | null>) => withIt(params, { ...changements, display: table ? "list" : null });
  const people = d.type === "person";
  const filter = Boolean(f.q || f.tag_id || f.acces);
  const promote = usePromoteContact();
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<{ texte: string; n: number } | null>(null);
  const [promoted, setPromoted] = useState<{ id: number; avant: ContactList } | null>(null);
  // La promotion se confirme dans la cellule (plus de `window.confirm`).
  const [toConfirm, setToConfirm] = useState<number | null>(null);
  const location = useLocation();
  const focusedFamily = useRef<string | null>(null);
  const status = useRef<HTMLParagraphElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);

  const announce = (text: string) => setAnnouncement((a) => (a === text ? `${text}${NBSP}` : text));

  // Après la promotion, une fois la liste relue, le focus va au nom de la
  // personne (la cellule Accès a changé) : jamais perdu sur la page.
  useEffect(() => {
    if (promoted === null || loading || d === promoted.avant) return;
    const link = document.querySelector<HTMLElement>(`[data-contact-id="${promoted.id}"] [data-testid=contact-nom]`);
    (link ?? status.current)?.focus();
    setPromoted(null);
  }, [promoted, loading, d]);

  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);

  // Après le lien « n organisations correspondent aussi », le lien disparaît :
  // le focus va à l'onglet de la famille ouverte, une fois la liste relue.
  useEffect(() => {
    const wanted = (location.state as { famille?: string } | null)?.famille;
    if (!wanted || loading || d.type !== wanted || focusedFamily.current === location.key) return;
    focusedFamily.current = location.key;
    document.querySelector<HTMLElement>(`[data-testid=contacts-type-${wanted}]`)?.focus();
  }, [location, loading, d.type]);

  const launchPromotion = (c: ContactRow) => {
    if (promote.isPending) return;
    setError(null);
    promote.mutate(c.id, {
      onSettled: () => setToConfirm(null),
      onSuccess: (r) => {
        announce(r.already_member ? `${c.nom} était déjà membre de l'ASBL.` : `${c.nom} est maintenant membre de l'ASBL.`);
        setPromoted({ id: c.id, avant: d });
      },
      onError: (e) => {
        const code = e instanceof ApiError ? e.code : "";
        const text =
          code === "email_required"
            ? `${c.nom} n'a pas d'e-mail : ajoute-le sur sa fiche pour ouvrir l'accès à My Semisto.`
            : e instanceof ApiError && e.status === 403
              ? "Seul·e un·e admin du hub peut promouvoir un contact."
              : "La promotion n'a pas abouti. Réessaie.";
        setError((before) => ({ texte: text, n: (before?.n ?? 0) + 1 }));
      },
    });
  };

  const sort = (key: "name" | "updated") => {
    const active = f.tri === key;
    const next = active && f.sens === "asc" ? "desc" : "asc";
    return {
      actif: active,
      aria: (active ? (f.sens === "asc" ? "ascending" : "descending") : "none") as "ascending" | "descending" | "none",
      url: link({ sort: key, direction: next }),
      arrow: active ? (f.sens === "desc" ? "▾" : "▴") : "",
    };
  };
  const header = (key: "name" | "updated", label: string) => {
    const t = sort(key);
    return (
      <Link
        to={t.url}
        className={`inline-flex min-h-11 items-center gap-1 uppercase no-underline hover:text-encre ${t.actif ? "text-prune" : ""} ${focus}`}
        data-testid={`contacts-tri-${key}`}
      >
        {label}
        <span aria-hidden="true">{t.arrow}</span>
        {t.actif && <span className="sr-only">{f.sens === "desc" ? ", tri décroissant" : ", tri croissant"}</span>}
      </Link>
    );
  };

  const cards = !people && !table;
  const other = people ? "organisation" : "person";
  const headers = [
    { libelle: header("name", "Contact"), tri: sort("name").aria },
    ...(people ? [{ libelle: "Organisations" }] : [{ libelle: "Site web" }, { libelle: "Personnes" }]),
    { libelle: "Étiquettes" },
    ...(people ? [{ libelle: "Accès My Semisto" }, { libelle: "Dernière connexion" }] : []),
    { libelle: header("updated", "Mise à jour"), tri: sort("updated").aria, right: true },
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
          ).map(([type, label]) => (
            <li key={type}>
              <Link
                to={link({ type: type === "person" ? null : type, access: null })}
                aria-current={d.type === type ? "page" : undefined}
                className={`inline-flex min-h-11 items-center rounded-full px-4 text-[15px] no-underline ${focus} ${
                  d.type === type ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
                data-testid={`contacts-type-${type}`}
              >
                {label}
              </Link>
            </li>
          ))}
        </ul>
      </nav>

      <FilterBar actifs={filter} keep={["type", "display"]}>
        <Search onSearch={(q) => set("q", q)} testId="contacts-q" />
        <SearchableList
          etiquette="Filtrer par étiquette"
          testId="contacts-etiquette"
          className="w-full sm:w-64"
          valeur={f.tag_id ? String(f.tag_id) : ""}
          options={[{ valeur: "", libelle: "Toutes les étiquettes" }, ...d.etiquettes.map((t) => ({ valeur: String(t.id), libelle: t.nom }))]}
          onChoose={(v) => set("tag_id", v)}
        />
        {people && (
          <SearchableList
            etiquette="Filtrer par accès à My Semisto"
            testId="contacts-acces"
            className="w-full sm:w-56"
            valeur={f.acces ?? ""}
            options={[
              { valeur: "", libelle: "Accès : tous" },
              { valeur: "on", libelle: "Accès activé" },
              { valeur: "off", libelle: "Accès désactivé" },
            ]}
            onChoose={(v) => set("access", v)}
          />
        )}
      </FilterBar>

      <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
        <p role="status" className="m-0 text-sm text-texte-discret" aria-busy={loading} data-testid="contacts-compte">
          {people ? plural(d.total, "personne", "personnes", "Aucune personne") : plural(d.total, "organisation", "organisations", "Aucune organisation")}
        </p>
        {d.autre_famille ? (
          <Link
            to={link({ type: other === "person" ? null : other, access: null })}
            state={{ famille: other }}
            className={`inline-flex min-h-11 items-center text-sm text-prune underline underline-offset-2 ${focus}`}
            data-testid="contacts-autre-famille"
          >
            {other === "organisation"
              ? d.autre_famille === 1
                ? `1 organisation correspond aussi à « ${f.q} »`
                : `${d.autre_famille} organisations correspondent aussi à « ${f.q} »`
              : d.autre_famille === 1
                ? `1 personne correspond aussi à « ${f.q} »`
                : `${d.autre_famille} personnes correspondent aussi à « ${f.q} »`}
          </Link>
        ) : null}
        {!people && (
          <div className="ml-auto flex flex-wrap items-center gap-x-4 gap-y-2 max-sm:w-full max-sm:justify-between">
            {cards && d.lignes.length > 1 && (
              <p className="m-0 flex items-center gap-3 text-sm text-texte-discret">
                Trier par
                {(
                  [
                    ["name", "nom", "asc"],
                    ["updated", "mise à jour", "desc"],
                  ] as const
                ).map(([key, label, direction]) => (
                  <Link
                    key={key}
                    to={link({ sort: key, direction: direction })}
                    aria-current={f.tri === key ? "true" : undefined}
                    className={`inline-flex min-h-11 items-center underline-offset-4 ${f.tri === key ? "font-bold text-encre underline decoration-2 decoration-prune" : "text-encre-douce no-underline hover:underline"} ${focus}`}
                    data-testid={`contacts-cartes-tri-${key}`}
                  >
                    {label}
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
        ref={status}
        tabIndex={-1}
        role="status"
        className={`m-0 text-sm font-semibold text-ton-succes focus:outline-none ${announcement ? "" : "sr-only"}`}
        data-testid="contacts-annonce"
      >
        {announcement}
      </p>
      {error && (
        <p
          key={error.n}
          ref={alert}
          tabIndex={-1}
          role="alert"
          className="m-0 text-sm font-semibold text-encre focus:outline-none"
          data-testid="contacts-erreur"
        >
          {error.texte}
        </p>
      )}

      {d.lignes.length > 0 ? (
        cards ? (
          <>
            <OrganisationCards contacts={d.lignes} onPreview={onPreview} />
            <Pagination page={d.page} pages={d.pages} />
          </>
        ) : (
        <>
          <Table nom={people ? "Personnes" : "Organisations"} testId="contacts-tableau" headers={headers}>
            {d.lignes.map((c) => (
              <tr key={c.id} className={tableRowClass} data-testid="contacts-ligne" data-contact-id={c.id}>
                <ContactCell
                  contact={c}
                  avant={people ? undefined : <OrganisationLogo name={c.nom} src={c.logo_url} size={44} />}
                  action={<PreviewButton name={c.nom} onClick={() => onPreview(c.id)} className="flex-none sm:hidden" testId="contact-apercu-mobile" />}
                />
                {people && (
                  <td className="px-3 py-2 align-middle text-sm text-encre-douce" data-testid="contact-organisations">
                    {c.organisations.length > 0 ? c.organisations.join(", ") : <No />}
                  </td>
                )}
                {!people && (
                  <>
                    <td className="px-3 py-2 align-middle text-sm" data-testid="organisation-site">
                      {c.site ? <SiteLink url={c.site} /> : <No says="aucun" />}
                    </td>
                    <td className="px-3 py-2 align-middle text-sm tabular-nums text-encre-douce">{c.personnes ? c.personnes : <No />}</td>
                  </>
                )}
                <td className="px-3 py-2 align-middle" data-testid="contact-etiquettes">
                  <Labels noms={c.etiquettes} />
                </td>
                {people && (
                  <>
                    <td className="px-3 py-2 align-middle" data-testid="contact-acces">
                      <Access
                        c={c}
                        inProgress={promote.isPending ? promote.variables : null}
                        ouvert={toConfirm === c.id}
                        onOpen={() => setToConfirm((o) => (o === c.id ? null : c.id))}
                        onCancel={() => {
                          setToConfirm(null);
                          document.querySelector<HTMLElement>(`[data-contact-id="${c.id}"] [data-testid=contact-promouvoir]`)?.focus();
                        }}
                        onPromote={() => launchPromotion(c)}
                      />
                    </td>
                    <td className="whitespace-nowrap px-3 py-2 align-middle text-xs" data-testid="contact-connexion">
                      {c.derniere_visite ? (
                        <time dateTime={c.derniere_visite} className="text-encre-douce">
                          {from(c.derniere_visite)}
                        </time>
                      ) : c.jamais_venu ? (
                        <span className="text-texte-discret">Jamais</span>
                      ) : (
                        <No says="pas d'accès" />
                      )}
                    </td>
                  </>
                )}
                <td className="whitespace-nowrap px-3 py-2 text-right align-middle text-xs text-texte-discret" data-testid="contact-maj">
                  <time dateTime={c.mis_a_jour}>{from(c.mis_a_jour)}</time>
                </td>
                <td className="px-1 py-1 text-right align-middle">
                  <PreviewButton name={c.nom} onClick={() => onPreview(c.id)} className="max-sm:hidden" testId="contact-apercu" />
                </td>
              </tr>
            ))}
          </Table>
          <Pagination page={d.page} pages={d.pages} />
        </>
        )
      ) : filter ? (
        <EmptyState
          titre="Aucun contact trouvé"
          texte={f.q ? `Aucun contact ne correspond à « ${f.q} ». Essaie un autre terme.` : "Aucun contact ne correspond à ces filtres."}
        />
      ) : (
        <EmptyState titre="Aucun contact" texte="Ajoute tes premiers contacts pour construire le carnet du hub." />
      )}
    </>
  );
}

// The wall of the organisations: the logo first, whole on white, then the name,
// the town, the people linked to it and the website. The whole card opens the
// record; the eye, its preview (not on a phone, where it would cover the logo).
function OrganisationCards({ contacts, onPreview }: { contacts: ContactRow[]; onPreview: (id: number) => void }) {
  return (
    <ul
      aria-label="Organisations"
      tabIndex={-1}
      data-pagination-target
      className="m-0 grid list-none grid-cols-2 gap-3 p-0 focus:outline-none sm:grid-cols-[repeat(auto-fill,minmax(210px,1fr))] sm:gap-4"
      data-testid="organisation-cards"
    >
      {contacts.map((c) => (
        <li
          key={c.id}
          className={`${cardClass} group relative flex min-w-0 flex-col overflow-hidden transition-shadow focus-within:shadow-[0_2px_4px_rgba(26,26,26,.06),0_14px_32px_rgba(43,40,64,.12)] hover:shadow-[0_2px_4px_rgba(26,26,26,.06),0_14px_32px_rgba(43,40,64,.12)] motion-reduce:transition-none`}
          data-contact-id={c.id}
          data-testid="organisation-card"
        >
          <OrganisationLogo name={c.nom} src={c.logo_url} size={128} shape="banner" />
          <div className="flex flex-1 flex-col gap-1 border-t border-encre/8 px-4 pb-4 pt-3">
            <AppLink
              url={c.url}
              className="line-clamp-2 font-black leading-snug text-encre no-underline [overflow-wrap:anywhere] after:absolute after:inset-0 after:rounded-[22px] after:content-[''] group-hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:-outline-offset-2 focus-visible:after:outline-prune"
              data-testid="contact-nom"
            >
              {c.nom}
            </AppLink>
            {(c.ville || !!c.personnes) && (
              <span className="text-sm text-encre-douce">{[c.ville, c.personnes ? plural(c.personnes, "personne", "personnes").replace(" ", "\u00a0") : null].filter(Boolean).join(" · ")}</span>
            )}
            {c.site && (
              <span className="relative z-10 min-w-0 self-start max-sm:hidden">
                <SiteLink url={c.site} />
              </span>
            )}
            {c.etiquettes.length > 0 && (
              <span className="mt-auto pt-2">
                <Labels noms={c.etiquettes} />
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
function No({ says = "aucune" }: { says?: string }) {
  return (
    <>
      <span aria-hidden="true" className="text-texte-discret">
        -
      </span>
      <span className="sr-only">{says}</span>
    </>
  );
}

// Deux étiquettes, puis « +n » (leur vraie maison est le filtre) ; le lecteur
// d'écran les entend toutes.
function Labels({ noms: names }: { noms: string[] }) {
  if (names.length === 0) return <No />;
  const remainder = names.slice(2);
  return (
    <span className="flex flex-wrap items-center gap-1">
      {names.slice(0, 2).map((e) => (
        <span key={e} className="rounded-full bg-encre/5 px-2 py-0.5 text-xs text-encre-douce">
          {e}
        </span>
      ))}
      {remainder.length > 0 && (
        <>
          <span aria-hidden="true" className="text-xs text-texte-discret">
            +{remainder.length}
          </span>
          <span className="sr-only">, {remainder.join(", ")}</span>
        </>
      )}
    </span>
  );
}

// La cellule « Accès My Semisto » (v1 `contacts/_portal_toggle`) : l'état
// d'adhésion, ou la promotion, pour les admins du hub seulement.
function Access({
  c,
  inProgress,
  ouvert: open,
  onOpen,
  onCancel,
  onPromote,
}: {
  c: ContactRow;
  inProgress: number | null | undefined;
  ouvert: boolean;
  onOpen: () => void;
  onCancel: () => void;
  onPromote: () => void;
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
    const during = inProgress === c.id;
    return (
      <div className="flex flex-col items-start gap-2">
        <button
          type="button"
          aria-disabled={inProgress != null}
          aria-expanded={open}
          onClick={() => {
            if (inProgress == null) onOpen();
          }}
          className={`inline-flex min-h-11 items-center gap-1.5 whitespace-nowrap rounded-full border border-encre/20 px-3 text-xs font-semibold text-encre-douce hover:border-prune hover:text-encre aria-disabled:opacity-60 ${focus}`}
          data-testid="contact-promouvoir"
        >
          <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full bg-texte-discret" />
          {during ? "Promotion…" : "Promouvoir en membre"}
          <span className="sr-only"> : {c.nom}</span>
        </button>
        {open && (
          <ConfirmationOnline
            texte={`Promouvoir ${c.nom} en membre adhérent ? L'adhésion est offerte et la personne reçoit l'e-mail de bienvenue avec l'accès à My Semisto.`}
            libelle="Promouvoir"
            envoi={during}
            onConfirm={onPromote}
            onCancel={onCancel}
            testId="contact-promouvoir-confirmer"
          />
        )}
      </div>
    );
  }
  return <No says="réservé aux admins du hub" />;
}

// L'aperçu d'une fiche, sans quitter la liste : coordonnées, étiquettes,
// organisations ou personnes liées, puis la fiche complète ou sa modification.
function Preview({ id, onClose }: { id: number; onClose: () => void }) {
  const query = useCrmRecord(id);
  const titleId = useId();
  const d = query.data;
  const notFound = query.error instanceof ApiError && (query.error.status === 404 || query.error.status === 403);
  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      <article className="flex flex-col gap-4 px-6 pb-6 pt-[max(1rem,env(safe-area-inset-top))]" data-testid="contacts-apercu">
        <div className="flex items-start justify-between gap-3">
          {d?.contact.organisation && <OrganisationLogo name={d.contact.nom} src={d.contact.logo_url} size={64} />}
          <div className="min-w-0 flex-1 self-center">
            <p className="m-0 text-xs font-semibold uppercase tracking-[0.13em] text-texte-discret">
              {d ? (d.contact.organisation ? "Organisation" : "Personne") : "Aperçu"}
            </p>
            <h2 id={titleId} className="m-0 text-xl font-black text-encre [overflow-wrap:anywhere]">
              {d?.contact.nom ?? "Aperçu du contact"}
            </h2>
          </div>
          <button
            type="button"
            onClick={onClose}
            className={`inline-flex min-h-11 min-w-11 flex-none items-center justify-center rounded-full border border-encre/20 text-encre ${focus}`}
            data-testid="contacts-apercu-fermer"
          >
            <span aria-hidden="true">×</span>
            <span className="sr-only">Fermer l'aperçu</span>
          </button>
        </div>
        {notFound ? (
          <p role="alert" className="m-0 text-encre-douce">
            Ce contact n'existe pas, ou plus, dans ce hub.
          </p>
        ) : query.isPending ? (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de l'aperçu…
          </p>
        ) : !d ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger l'aperçu.</p>
            <button type="button" onClick={() => void query.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <>
            <Coordinates c={d.contact} />
            <RecordLabels noms={d.contact.etiquettes} />
            <Linked liees={d.contact.liees} titleId={`${titleId}-liees`} organisations={!d.contact.organisation} />
            <div className="flex flex-wrap gap-2">
              <AppLink url={`/app/contacts/${d.contact.id}`} className={`${buttonClass} bg-encre text-white`} data-testid="contacts-apercu-fiche">
                Ouvrir la fiche
              </AppLink>
              <AppLink url={d.liens.modifier} className={`${buttonClass} border border-encre/20 text-encre`}>
                Modifier
              </AppLink>
            </div>
          </>
        )}
      </article>
    </SideDrawer>
  );
}

// The « Aperçu » eye. On phones it sits next to the name (the table scrolls
// sideways and the last column is out of reach); from `sm` up, in its column.
function PreviewButton({ name, onClick, className, testId }: { name: string; onClick: () => void; className: string; testId: string }) {
  return (
    <button
      type="button"
      data-opens-drawer
      onClick={onClick}
      aria-label={`Aperçu de ${name}`}
      title="Aperçu"
      className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-full text-texte-discret hover:bg-survol-liste hover:text-encre ${focus} ${className}`}
      data-testid={testId}
    >
      <Icon name="eye" />
    </button>
  );
}
