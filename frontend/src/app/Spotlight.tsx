import { useEffect, useId, useLayoutEffect, useRef, useState, type KeyboardEvent as ReactKey, type ReactNode } from "react";
import { Link, useLocation, useSearchParams } from "react-router";
import { useMe } from "../api/me";
import { rubriqueDe, visitesRecentes } from "../lib/visites";
import { useRecherche, type Conversation, type Criteres, type Outil, type Periode, type Resultat, type Segment, type Tri } from "../api/mySearch";
import { FUSEAU } from "../lib/dates";
import { ouvrirProjet, ouvrirRecording } from "../lib/v1";
import { Icon } from "../ui/Icon";

// Spotlight over the current screen (team shell). Same search as the old page
// (`GET /api/v1/my/search`), without leaving the route the person was on.
// `/recherche` is only a deep link: the shell opens this overlay and the query
// stays in the address (`?q=` and the filters a shared link already carried).

const ATTENTE_FRAPPE = 250;
// A close restores focus on the next frame. A spotlight opened in between
// (the rail, right after Escape) must not be overwritten by that late frame.
let generationSpotlight = 0;
const OUTILS: readonly Outil[] = ["messages", "todos", "cards", "files", "events", "checkins", "chats", "comments"];

const fmt = (options: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("fr-BE", { timeZone: FUSEAU, ...options });
const jourMois = fmt({ day: "numeric", month: "short" });
const heures = fmt({ hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
const jourLong = fmt({ day: "numeric", month: "long", year: "numeric" });

function dateHeure(iso: string): string {
  const parties = heures.formatToParts(new Date(iso));
  const h = parties.find((p) => p.type === "hour")?.value ?? "";
  const m = parties.find((p) => p.type === "minute")?.value ?? "";
  return `${jourMois.format(new Date(iso))} ${h}h${m}`;
}

// An event says its full date, year included (« 19 mai 2026 · 09h30 », Michael 2026-12-16):
// a search spans years, « 19 mai » alone does not say which one.
function quand(e: NonNullable<Resultat["evenement"]>): string | null {
  if (!e.debut) return null;
  const jour = jourLong.format(new Date(e.debut));
  if (e.toute_la_journee) return `${jour} · Toute la journée`;
  const parties = heures.formatToParts(new Date(e.debut));
  const h = parties.find((p) => p.type === "hour")?.value ?? "";
  const m = parties.find((p) => p.type === "minute")?.value ?? "";
  return `${jour} · ${h}h${m}`;
}

const ids = (valeur: string | null) => (valeur ?? "").split(",").filter((v) => /^\d{1,12}$/.test(v)).slice(0, 20);

function estOutil(v: string | null): v is Outil {
  return !!v && (OUTILS as readonly string[]).includes(v);
}

function useValeurDifferee(valeur: string, delai: number) {
  const [differee, setDifferee] = useState(valeur);
  useEffect(() => {
    const t = window.setTimeout(() => setDifferee(valeur), delai);
    return () => window.clearTimeout(t);
  }, [valeur, delai]);
  return differee;
}

// The address wins for a deep link. A spotlight opened from the rail keeps
// its own query and never rewrites the page the person is reading.
function criteresDe(q: string, params: URLSearchParams | null, periodeLocale: Periode | null): Criteres {
  if (!params) {
    return { q, outil: null, tri: "best_match", periode: periodeLocale ?? "last_12_months", personne: "", sansChats: false, archives: false, projets: [], hub: "" };
  }
  const outil = params.get("outil");
  const tri: Tri = params.get("tri") === "most_recent" ? "most_recent" : "best_match";
  const periode: Periode = params.get("periode") === "all_time" ? "all_time" : "last_12_months";
  const personne = /^\d{1,12}$/.test(params.get("personne") ?? "") ? (params.get("personne") ?? "") : "";
  const hub = /^\d{1,12}$/.test(params.get("hub") ?? "") ? (params.get("hub") ?? "") : "";
  return {
    q,
    outil: estOutil(outil) ? outil : null,
    tri,
    periode,
    personne,
    sansChats: params.get("sans_chats") === "1",
    archives: params.get("archives") === "1",
    projets: ids(params.get("projets")),
    hub,
  };
}

function filtresActifs(c: Criteres) {
  return !!c.outil || !!c.personne || c.sansChats || c.archives || c.projets.length > 0 || !!c.hub || c.tri !== "best_match" || c.periode !== "last_12_months";
}

type Lien = {
  cle: string;
  id: string;
  href: string;
  interne: string | null;
  titre: string;
  noeud: ReactNode;
};

type Groupe = { titre: string; liens: Lien[] };

function cheminConversation(url: string) {
  const sansBase = url.replace(/^\/app(?=\/)/, "");
  return sansBase.startsWith("/") ? sansBase : `/${sansBase}`;
}

export function SpotlightRecherche({
  lierAdresse,
  onFermer,
  onRelacher,
}: {
  lierAdresse: boolean;
  onFermer: () => void;
  // A result that navigates inside the app: drop the overlay, let the link move.
  onRelacher: () => void;
}) {
  const [params, setParams] = useSearchParams();
  const base = useId();
  const dialogue = useRef<HTMLDialogElement>(null);
  const champ = useRef<HTMLInputElement>(null);
  const [saisie, setSaisie] = useState(() => (lierAdresse ? (params.get("q") ?? "") : ""));
  const [periodeLocale, setPeriodeLocale] = useState<Periode | null>(null);
  const [typeChoisi, setTypeChoisi] = useState<string | null>(null);
  const differee = useValeurDifferee(saisie, ATTENTE_FRAPPE);
  const q = differee.trim();
  const criteres = criteresDe(q, lierAdresse ? params : null, periodeLocale);
  const requete = useRecherche(criteres);
  const donnees = q ? requete.data : undefined;
  const moi = useMe().data?.id;
  const { pathname, search } = useLocation();
  const ici = `${pathname}${search}`;
  const fermer = useRef(onFermer);
  fermer.current = onFermer;

  useEffect(() => {
    if (!lierAdresse) return;
    const actuel = params.get("q") ?? "";
    if (q === actuel) return;
    setParams(
      (prev) => {
        const next = new URLSearchParams(prev);
        if (q) next.set("q", q);
        else next.delete("q");
        return next;
      },
      { replace: true },
    );
  }, [q, lierAdresse, params, setParams]);

  useLayoutEffect(() => {
    const d = dialogue.current;
    const moi = ++generationSpotlight;
    const avant = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    if (d) {
      try {
        if (typeof d.showModal === "function") {
          if (!d.open) d.showModal();
        } else d.setAttribute("open", "");
      } catch {
        d.setAttribute("open", "");
      }
    }
    champ.current?.focus();
    const garde = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = garde;
      if (d?.open && typeof d.close === "function") d.close();
      requestAnimationFrame(() => {
        if (generationSpotlight !== moi) return;
        const ici = document.activeElement;
        if (ici && ici !== document.body && ici !== document.documentElement) return;
        if (avant?.isConnected && avant !== document.body) avant.focus();
      });
    };
  }, []);

  useEffect(() => {
    const d = dialogue.current;
    if (!d) return;
    const annuler = (e: Event) => {
      e.preventDefault();
      fermer.current();
    };
    d.addEventListener("cancel", annuler);
    return () => d.removeEventListener("cancel", annuler);
  }, []);

  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  const nomDuHub = (id: number) => (plusieursHubs && !donnees?.hub_id ? (donnees?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const resultats = donnees?.resultats ?? [];
  const projets = donnees?.projets_trouves ?? [];
  const conversations = donnees?.conversations ?? [];
  const contacts = donnees?.contacts ?? [];
  const total = resultats.length + projets.length + conversations.length + contacts.length;
  const cite = `«\u00a0${q}\u00a0»`;
  const filtres = filtresActifs(criteres);
  const annonce =
    !q || (!donnees && !requete.isError)
      ? ""
      : requete.isError && !donnees
        ? "Impossible de lancer la recherche."
        : donnees?.tronque
          ? `${resultats.length} premiers résultats pour ${cite}, précise ta recherche.`
          : total === 0
            ? `Aucun résultat pour ${cite}.`
            : `${total} résultat${total > 1 ? "s" : ""} pour ${cite}.`;

  const idDe = (cle: string) => `${base}-${cle}`;
  // Champ vide : les dernières pages ouvertes, pour y revenir sans chercher.
  const recentes = q ? [] : visitesRecentes(moi, ici);
  const groupes: Groupe[] = [
    {
      titre: "Récemment visités",
      liens: recentes.map((v) => ({
        cle: `visite-${v.chemin}`,
        id: idDe(`visite-${v.chemin}`),
        href: v.chemin,
        interne: v.chemin,
        titre: v.titre,
        noeud: <Corps titre={v.titre} badges={[rubriqueDe(v.chemin) === v.titre ? null : rubriqueDe(v.chemin)]} />,
      })),
    },
    {
      titre: "Projets",
      liens: projets.map((p) => ({
        cle: `projet-${p.id}`,
        id: idDe(`projet-${p.id}`),
        href: ouvrirProjet(p.id),
        interne: null,
        titre: p.name,
        noeud: <Corps titre={p.name} badges={[nomDuHub(p.hub_id)]} />,
      })),
    },
    {
      titre: "Contenus",
      liens: resultats.map((r) => ({
        cle: `contenu-${r.id}`,
        id: idDe(`contenu-${r.id}`),
        href: ouvrirRecording(r.id),
        interne: null,
        titre: r.title || "Sans titre",
        noeud: <CorpsResultat r={r} hub={nomDuHub(r.hub_id)} />,
      })),
    },
    {
      titre: "Conversations",
      liens: conversations.map((c) => ({
        cle: `conversation-${c.url}`,
        id: idDe(`conversation-${c.url}`),
        href: cheminConversation(c.url),
        interne: cheminConversation(c.url),
        titre: c.lieu,
        noeud: <CorpsConversation c={c} hub={nomDuHub(c.hub_id)} />,
      })),
    },
    {
      titre: "Contacts",
      liens: contacts.map((c) => ({
        cle: `contact-${c.hub_id}-${c.id}`,
        id: idDe(`contact-${c.hub_id}-${c.id}`),
        href: "",
        interne: null,
        titre: c.nom,
        noeud: (
          <span className="flex flex-wrap items-baseline gap-x-2">
            <span className="font-bold text-encre [overflow-wrap:anywhere]">{c.nom}</span>
            {c.email && <span className="text-sm text-encre-douce [overflow-wrap:anywhere]">{c.email}</span>}
            {nomDuHub(c.hub_id) && <Pastille>{nomDuHub(c.hub_id)}</Pastille>}
          </span>
        ),
      })),
    },
  ].filter((g) => g.liens.length > 0);
  // Show only one kind of result (Michael 2026-12-16): « Tout » by default, then one chip per kind present
  // (Projets, each content type, Conversations, Contacts). Filtered here, on what the search returned.
  const types: { cle: string; libelle: string; n: number }[] = [];
  const compter = (cle: string, libelle: string) => {
    const t = types.find((x) => x.cle === cle);
    if (t) t.n += 1;
    else types.push({ cle, libelle, n: 1 });
  };
  if (q) {
    projets.forEach(() => compter("projets", "Projets"));
    resultats.forEach((r) => compter(`contenu:${r.type}`, r.type_label));
    conversations.forEach(() => compter("conversations", "Conversations"));
    contacts.forEach(() => compter("contacts", "Contacts"));
  }
  const typeRetenu = typeChoisi && types.some((t) => t.cle === typeChoisi) ? typeChoisi : null;
  const groupesVus = !typeRetenu
    ? groupes
    : typeRetenu.startsWith("contenu:")
      ? groupes
          .filter((g) => g.titre === "Contenus")
          .map((g) => {
            const garde = new Set(resultats.filter((r) => `contenu:${r.type}` === typeRetenu).map((r) => `contenu-${r.id}`));
            return { ...g, liens: g.liens.filter((l) => garde.has(l.cle)) };
          })
      : groupes.filter((g) => g.titre.toLowerCase() === typeRetenu);
  const liens = groupesVus.flatMap((g) => g.liens);
  const signature = liens.map((l) => l.cle).join("\n");
  const [suivi, setSuivi] = useState({ signature, index: 0 });
  if (signature !== suivi.signature) setSuivi({ signature, index: 0 });
  const index = liens.length === 0 ? -1 : Math.min(signature === suivi.signature ? suivi.index : 0, liens.length - 1);
  const actifId = index >= 0 ? liens[index]?.id : undefined;

  useEffect(() => {
    if (!actifId) return;
    const el = document.getElementById(actifId);
    if (typeof el?.scrollIntoView === "function") el.scrollIntoView({ block: "nearest" });
  }, [actifId]);

  const choisir = (i: number) => setSuivi({ signature, index: i });

  const etendrePeriode = () => {
    if (lierAdresse) {
      setParams(
        (prev) => {
          const next = new URLSearchParams(prev);
          next.set("periode", "all_time");
          return next;
        },
        { replace: true },
      );
    } else setPeriodeLocale("all_time");
    champ.current?.focus();
  };

  const effacerFiltres = () => {
    setPeriodeLocale(null);
    setParams(
      (prev) => {
        const garde = prev.get("q");
        const next = new URLSearchParams();
        if (garde) next.set("q", garde);
        return next;
      },
      { replace: true },
    );
    champ.current?.focus();
  };

  const suivreModificateur = (e: { metaKey: boolean; ctrlKey: boolean; shiftKey: boolean; altKey: boolean; button: number }) =>
    e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0;

  const touche = (e: ReactKey<HTMLDialogElement>) => {
    if (e.key === "ArrowDown" || e.key === "ArrowUp" || e.key === "Home" || e.key === "End") {
      if (liens.length === 0) return;
      e.preventDefault();
      const cur = index < 0 ? 0 : index;
      if (e.key === "ArrowDown") choisir(Math.min(cur + 1, liens.length - 1));
      else if (e.key === "ArrowUp") choisir(Math.max(cur - 1, 0));
      else if (e.key === "Home") choisir(0);
      else choisir(liens.length - 1);
      return;
    }
    if (e.key === "Enter" && (e.target as HTMLElement).tagName !== "BUTTON") {
      e.preventDefault();
      if (actifId) document.getElementById(actifId)?.click();
      return;
    }
    if (e.key !== "Tab") return;
    const root = dialogue.current;
    if (!root) return;
    const items = [...root.querySelectorAll<HTMLElement>("a[href], button, input, textarea, select")].filter((el) => !el.hasAttribute("disabled") && el.tabIndex !== -1);
    if (items.length === 0) return;
    const first = items[0]!;
    const last = items[items.length - 1]!;
    const ici = document.activeElement;
    if (e.shiftKey && (ici === first || !root.contains(ici))) {
      e.preventDefault();
      last.focus();
    } else if (!e.shiftKey && (ici === last || !root.contains(ici))) {
      e.preventDefault();
      first.focus();
    }
  };

  const enAttente = !!q && !donnees && !requete.isError;
  const optionCls = (actif: boolean) =>
    `flex min-h-11 w-full scroll-my-2 flex-col items-start gap-0.5 rounded-xl px-3 py-2 text-left no-underline outline-none ${actif ? "bg-fond-vide" : "hover:bg-fond-vide/70"}`;

  return (
    <dialog
      ref={dialogue}
      id="recherche-spotlight"
      aria-label="Recherche"
      aria-modal="true"
      onKeyDown={touche}
      onClick={(e) => {
        if (e.target === dialogue.current) onFermer();
      }}
      className="mx-auto mt-[8vh] mb-auto flex h-fit max-h-[min(36rem,calc(100dvh-4rem))] w-[min(40rem,calc(100vw-1.5rem))] flex-col overflow-hidden rounded-2xl border border-encre/10 bg-surface p-0 text-encre shadow-tiroir backdrop:bg-encre/40 focus:outline-none print:hidden"
    >
      <div className="flex items-center gap-2 border-b border-encre/10 p-3">
        <form role="search" onSubmit={(e) => e.preventDefault()} className="relative min-w-0 flex-1">
          <label htmlFor={`${base}-q`} className="sr-only">
            Chercher dans tous tes hubs
          </label>
          <span aria-hidden="true" className="pointer-events-none absolute top-1/2 left-3 -translate-y-1/2 text-texte-discret">
            <Icon name="recherche" size={18} />
          </span>
          <input
            ref={champ}
            id={`${base}-q`}
            type="search"
            role="combobox"
            aria-expanded={liens.length > 0}
            aria-controls={liens.length > 0 ? `${base}-liste` : undefined}
            aria-activedescendant={actifId}
            aria-autocomplete="list"
            aria-haspopup="listbox"
            value={saisie}
            onChange={(e) => setSaisie(e.target.value)}
            placeholder="Une tâche, un message, un document…"
            autoComplete="off"
            spellCheck={false}
            className="min-h-11 w-full rounded-lg border border-filet-champ bg-white py-2 pr-3 pl-10 text-base text-encre placeholder:text-texte-discret focus-visible:outline-2 focus-visible:outline-prune sm:text-[15px]"
          />
        </form>
        <button
          type="button"
          onClick={onFermer}
          className="inline-flex min-h-11 shrink-0 items-center rounded-full px-3 text-sm font-bold text-encre-douce hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
        >
          Fermer
        </button>
      </div>

      <p role="status" className="sr-only">
        {annonce}
      </p>

      {types.length > 1 && (
        <div role="group" aria-label="Type de résultat" className="flex gap-1.5 overflow-x-auto border-b border-encre/10 px-3 py-2 [scrollbar-width:none]" data-testid="recherche-types">
          {[{ cle: null as string | null, libelle: "Tout", n: total }, ...types].map((t) => {
            const actif = typeRetenu === t.cle;
            return (
              <button
                key={t.cle ?? "tout"}
                type="button"
                aria-pressed={actif}
                onClick={() => {
                  setTypeChoisi(t.cle);
                  champ.current?.focus();
                }}
                className={`inline-flex h-8 shrink-0 items-center gap-1 whitespace-nowrap rounded-full px-3 text-sm font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune max-md:h-11 ${
                  actif ? "bg-prune text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/14 hover:text-encre"
                }`}
              >
                {t.libelle}
                <span className={`tabular-nums ${actif ? "text-white/80" : "text-texte-discret"}`}>{t.n}</span>
              </button>
            );
          })}
        </div>
      )}

      <div className="min-h-0 flex-1 overflow-y-auto px-2 py-2" aria-busy={requete.isFetching || undefined}>
        {!q && liens.length === 0 ? (
          <p className="m-0 px-3 py-6 text-sm text-encre-douce">
            Tape un mot pour chercher dans les tâches, messages, documents, fichiers et événements de tous tes hubs.
          </p>
        ) : enAttente ? (
          <p className="m-0 px-3 py-6 text-sm text-texte-discret">Recherche en cours…</p>
        ) : requete.isError && !donnees ? (
          <div role="alert" className="flex flex-wrap items-center gap-3 px-3 py-6">
            <p className="m-0 text-sm">Impossible de lancer la recherche.</p>
            <button
              type="button"
              onClick={() => void requete.refetch()}
              className="inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-bold text-white focus-visible:outline-2 focus-visible:outline-prune"
            >
              Réessayer
            </button>
          </div>
        ) : q && total === 0 ? (
          <div className="flex flex-wrap items-center gap-3 px-3 py-6">
            <p className="m-0 text-sm text-encre-douce [overflow-wrap:anywhere]">
              Aucun résultat pour «{"\u00a0"}
              {q}
              {"\u00a0"}»{filtres || criteres.periode === "last_12_months" ? " avec ces filtres." : "."}
            </p>
            {criteres.periode === "last_12_months" && (
              <button
                type="button"
                onClick={etendrePeriode}
                className="inline-flex min-h-11 items-center rounded-full border border-encre/14 bg-white px-3 text-sm font-bold text-prune focus-visible:outline-2 focus-visible:outline-prune"
              >
                Chercher sur toute la période
              </button>
            )}
          </div>
        ) : (
          <ul id={`${base}-liste`} role="listbox" aria-label="Résultats" className="m-0 flex list-none flex-col gap-1 p-0">
            {groupesVus.map((g) => (
              <li key={g.titre} role="presentation">
                <h2 className="m-0 px-3 pt-2 pb-1 text-sm font-semibold text-encre-douce">
                  {q ? `${g.titre} (${g.liens.length})` : g.titre}
                </h2>
                <ul role="group" aria-label={q ? `${g.titre} (${g.liens.length})` : g.titre} className="m-0 flex list-none flex-col p-0">
                  {g.liens.map((lien) => {
                    const i = liens.findIndex((l) => l.cle === lien.cle);
                    const actif = i === index;
                    const commun = {
                      id: lien.id,
                      role: "option" as const,
                      "aria-selected": actif,
                      tabIndex: -1 as const,
                      className: optionCls(actif),
                      onMouseEnter: () => choisir(i),
                    };
                    return (
                      <li key={lien.cle} role="presentation">
                        {lien.interne ? (
                          <Link
                            to={lien.interne}
                            {...commun}
                            onClick={(e) => {
                              if (suivreModificateur(e)) return;
                              onRelacher();
                            }}
                          >
                            {lien.noeud}
                          </Link>
                        ) : lien.href ? (
                          <a href={lien.href} {...commun}>
                            {lien.noeud}
                          </a>
                        ) : (
                          <div {...commun}>{lien.noeud}</div>
                        )}
                      </li>
                    );
                  })}
                </ul>
              </li>
            ))}
          </ul>
        )}
        {donnees?.tronque && <p className="m-0 px-3 pt-2 text-sm text-encre-douce">{resultats.length} premiers résultats, précise ta recherche.</p>}
        {donnees?.personne_ignoree && (
          <p className="m-0 px-3 pt-2 text-sm text-encre-douce">Cette personne n'est pas dans les hubs de la recherche : le filtre par auteur est ignoré.</p>
        )}
        {lierAdresse && filtres && (
          <p className="m-0 flex flex-wrap items-center gap-2 px-3 pt-2 text-sm text-encre-douce">
            Filtres de l'adresse appliqués.
            <button type="button" onClick={effacerFiltres} className="font-bold text-prune underline underline-offset-2 focus-visible:outline-2 focus-visible:outline-prune">
              Effacer les filtres
            </button>
          </p>
        )}
      </div>

      <p className="m-0 flex flex-wrap items-center justify-between gap-2 border-t border-encre/10 px-4 py-2 text-xs text-texte-discret">
        <span>Flèches pour parcourir, Entrée pour ouvrir, Échap pour fermer</span>
        <span>
          <kbd className="font-bold text-encre-douce">⌘J</kbd>
          {" · "}
          <kbd className="font-bold text-encre-douce">Ctrl+J</kbd>
        </span>
      </p>
    </dialog>
  );
}

function Pastille({ children }: { children: ReactNode }) {
  return <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune">{children}</span>;
}

function Corps({ titre, badges }: { titre: string; badges: (string | null)[] }) {
  return (
    <span className="flex flex-wrap items-center gap-2">
      <span className="text-[15px] font-bold text-encre [overflow-wrap:anywhere]">{titre}</span>
      {badges.filter(Boolean).map((b) => (
        <Pastille key={b}>{b}</Pastille>
      ))}
    </span>
  );
}

function Extrait({ segments }: { segments: Segment[] }) {
  return (
    <span className="line-clamp-2 text-sm text-encre-douce [overflow-wrap:anywhere]">
      {segments.map((m, i) =>
        m.trouve ? (
          <mark key={i} className="rounded bg-tuile-ble px-0.5 font-bold text-encre">
            {m.texte}
          </mark>
        ) : (
          <span key={i}>{m.texte}</span>
        ),
      )}
    </span>
  );
}

function CorpsResultat({ r, hub }: { r: Resultat; hub: string | null }) {
  return (
    <span className="flex w-full flex-col gap-0.5">
      <span className="flex flex-wrap items-center gap-2">
        <span className="rounded-full bg-encre/7 px-2 py-0.5 text-xs font-bold text-encre-douce">{r.type_label}</span>
        {hub && <Pastille>{hub}</Pastille>}
        {r.annule && <span className="rounded-full bg-encre/7 px-2 py-0.5 text-xs font-bold tracking-wide text-encre-douce uppercase">Annulé</span>}
      </span>
      <span className={`text-[15px] font-bold [overflow-wrap:anywhere] ${r.annule ? "text-texte-discret line-through" : "text-encre"}`}>
        {r.title || "Sans titre"}
        {r.annule && <span className="sr-only"> (annulé)</span>}
      </span>
      {r.extrait && <Extrait segments={r.extrait} />}
      {r.evenement && quand(r.evenement) && <span className="text-sm text-encre-douce">{quand(r.evenement)}</span>}
      {r.tache && (
        <span className="text-sm text-encre-douce [overflow-wrap:anywhere]">
          {r.tache.faite ? "Faite" : "À faire"}
          {r.tache.assignes.length > 0 && ` · ${r.tache.assignes.join(", ")}`}
        </span>
      )}
      <span className="text-xs text-texte-discret [overflow-wrap:anywhere]">
        {r.projet.name}
        {r.contenant && ` · ${r.contenant}`}
        {r.auteur && ` · ${r.auteur}`}
        {" · "}
        <time dateTime={r.date}>{dateHeure(r.date)}</time>
      </span>
    </span>
  );
}

function CorpsConversation({ c, hub }: { c: Conversation; hub: string | null }) {
  return (
    <span className="flex w-full flex-col gap-0.5">
      <span className="flex flex-wrap items-center gap-2">
        <span className="rounded-full bg-encre/7 px-2 py-0.5 text-xs font-bold text-encre-douce">{c.label}</span>
        {hub && <Pastille>{hub}</Pastille>}
      </span>
      <span className="text-[15px] font-bold text-encre [overflow-wrap:anywhere]">{c.lieu}</span>
      <Extrait segments={c.extrait} />
      <span className="text-xs text-texte-discret">
        {c.auteur && `${c.auteur} · `}
        <time dateTime={c.date}>{dateHeure(c.date)}</time>
      </span>
    </span>
  );
}
