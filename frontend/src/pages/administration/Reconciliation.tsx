import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import {
  searchRecords,
  undoReconciliation,
  dismissTransaction,
  euros,
  reconciliationRefusalMessage,
  reconcile,
  reconcileRegistrations,
  refusalOf,
  useReconciliation,
  type FileReconciliation,
  type TransactionToReconcile,
  type ReconciliationProposal,
} from "../../api/administration";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";
import { Chevron, RegistrationShare, summary } from "./RegistrationShare";
import { Tabs, RECONCILIATION, withIt as withBase, day, link as linkClass, neighbourRecord, type Screen } from "./SharedRecords";

// v2 : le Rapprochement d'Administratif (v1 `administratio/reconciliation`, en
// deux volets). À traiter : la file des mouvements, les évidents d'abord, et
// le mouvement choisi avec les pièces que le moteur propose, notées et
// expliquées ; rapprocher, payer une note km, encaisser une inscription,
// écarter, chercher une autre pièce. Écartés : remettre dans la file.
// Rapprochés : défaire. Après un geste, l'écran passe au mouvement suivant et
// le dit ; le focus va à son titre.
//
// Les gardes du grand livre restent celles de l'API : une pièce du mauvais
// sens est refusée (une dépense attend une sortie), défaire remet le mouvement
// dans la file, un mouvement né d'une pièce en espèces ne se rapproche pas.

const SCREEN: Screen = {
  base: "/administration/reconciliation",
  singulier: "mouvement",
  plural: "mouvements",
  Name: "Mouvement",
  recherche: "Contrepartie ou communication",
  vide: "Les mouvements bancaires arriveront ici.",
  masculin: true,
};
const withIt = (params: URLSearchParams, changements: Record<string, string | null>) => withBase(SCREEN.base, params, changements);

const LEVELS: Record<string, string> = { sur: "sûr", probable: "probable", faible: "peu probable" };
const KINDS: Record<string, string> = { expense: "Dépense", revenue: "Recette", km: "Note km", payment: "Paiement", inscription: "Inscription", vat_declaration: "Déclaration TVA" };
const VERBS: Record<string, string> = { km: "Payer et rapprocher", payment: "Encaisser et rapprocher", inscription: "Encaisser et rapprocher" };
const nameOf = (m: { counterpart: string | null; memo: string | null }) => m.counterpart || m.memo || "Sans libellé";
const sign = (m: TransactionToReconcile) => `${m.amount_cents < 0 ? "−" : "+"}${euros(Math.abs(m.amount_cents))}`;
const month = (key: string) => {
  const [a, m] = key.split("-").map(Number);
  const text = new Intl.DateTimeFormat("fr-BE", { month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(Date.UTC(a!, m! - 1, 1)));
  return text.charAt(0).toUpperCase() + text.slice(1);
};

// L'écart de date entre la pièce et le mouvement, en clair (v1 `rapprochement_ecart`).
function gap(record: string | null, transaction: string) {
  if (!record) return null;
  const days = Math.round((Date.parse(transaction) - Date.parse(record)) / 86_400_000);
  if (days === 0) return "le même jour";
  const direction = days > 0 ? "avant" : "après";
  const n = Math.abs(days);
  if (n < 45) return `${n} jour${n > 1 ? "s" : ""} ${direction} le mouvement`;
  if (n < 365) return `${Math.round(n / 30.4)} mois ${direction} le mouvement`;
  const ans = Math.floor(n / 365);
  return ans === 1 ? `plus d'un an ${direction} le mouvement` : `${ans} ans ${direction} le mouvement`;
}

// La pièce d'une proposition : son tiroir React (dépense, recette), ou l'adresse que l'API donne (la TVA du trimestre).
function RecordLink({ kind, id, url, children, className }: { kind: string; id: number; url: string | null; children: ReactNode; className: string }) {
  if (kind === "expense") return <Link to={`/administration/expenses?record=${id}`} className={className}>{children}</Link>;
  if (kind === "revenue") return <Link to={`/administration/revenues?record=${id}`} className={className}>{children}</Link>;
  if (url) return <AppLink url={url} className={className}>{children}</AppLink>;
  return <span>{children}</span>;
}

export function Reconciliation() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const lens = useAdministrationLens();
  const query = useReconciliation(params, lens === true);
  const [announcement, setAnnouncement] = useState("");
  // Après un geste, ou un mouvement choisi dans la file, le focus va au titre
  // du mouvement affiché (ou au titre de l'écran quand il n'y en a plus).
  // Revenu d'une pièce créée depuis un mouvement : l'annonce vient de l'état de
  // navigation, le focus va au titre du mouvement suivant (ou au h1 si la liste est vide).
  const venue = useLocation();
  const received = (venue.state as { annonce?: string } | null)?.annonce;
  const aimDetail = useRef(Boolean(received));
  const dite = useRef<string | null>(null);
  const loaded = query.data !== undefined;
  useEffect(() => {
    if (!received || !loaded || dite.current === venue.key) return;
    dite.current = venue.key;
    setAnnouncement(received);
  }, [received, loaded, venue.key]);
  const status = params.get("status");

  const reread = () => client.invalidateQueries({ queryKey: ["administratif", "rapprochement"] });
  // Le mouvement traité quitte sa liste : on passe à son voisin.
  const processed = (l: FileReconciliation, id: number, text: string) => {
    const next = neighbourRecord(l.movements, id);
    aimDetail.current = true;
    setAnnouncement(text);
    navigate(withIt(params, { record: next === null ? null : String(next) }), { replace: true });
    return reread();
  };

  return (
    <AdministrationFrame
      titre="Rapprochement"
      screen="reconciliation"
      lentille={lens}
      query={query}
      subtitle={(l) =>
        l.counts.to_process === 0
          ? "Rien à traiter."
          : `${l.counts.to_process === 1 ? "1 mouvement" : `${l.counts.to_process.toLocaleString("fr-BE")} mouvements`} à traiter, ${euros(l.total_open_cents)} au total.`
      }
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {query.isPlaceholderData ? "Mise à jour de la liste…" : ""}
          </p>
          <p role="status" className="sr-only" data-testid="annonce">
            {announcement}
          </p>
          <Progress liste={l} statut={status} />
          <Filters liste={l} />
          {l.view === "to_process" ? (
            <ToProcess liste={l} aimDetail={aimDetail} processed={processed} announce={setAnnouncement} />
          ) : (
            <Processed liste={l} processed={processed} />
          )}
          <Pages liste={l} />
        </div>
      )}
    </AdministrationFrame>
  );
}

// ── Onglets, progression, filtres ────────────────────────────────────────────

function Progress({ liste: list, statut: status }: { liste: FileReconciliation; statut: string | null }) {
  const { to_process, ignored, reconciled } = list.counts;
  const total = to_process + ignored + reconciled;
  const pct = total === 0 ? 100 : Math.floor(((ignored + reconciled) * 100) / total);
  const tabs = [
    { cle: null, libelle: "À traiter", nombre: to_process },
    { cle: "ecartes", libelle: "Écartés", nombre: ignored },
    { cle: "rapproches", libelle: "Rapprochés", nombre: reconciled },
  ];
  return (
    <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
      <Tabs screen={SCREEN} liste={{ onglets: tabs, filtres: { status: status === "ecartes" || status === "rapproches" ? status : null } }} />
      <div className="flex min-w-44 flex-1 items-center gap-3">
        <div className="h-1.5 flex-1 overflow-hidden rounded-full bg-tuile-lavande" aria-hidden="true">
          <div className="h-full rounded-full bg-data-recettes" style={{ width: `${pct}%` }} />
        </div>
        <span className="text-xs font-bold tabular-nums text-encre-douce" data-testid="progression">
          {pct} % traités
        </span>
      </div>
    </div>
  );
}

const reinitialisation = { demandee: false };
const WITHOUT_FILTERS = { q: null, account: null, direction: null, month: null, page: null, record: null };

// Les filtres de la v1 (compte, sens, mois, recherche) s'appliquent au bouton
// « Filtrer » : rien ne part en changeant une liste.
function Filters({ liste: list }: { liste: FileReconciliation }) {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const location = useLocation();
  const initial = () => ({ q: params.get("q") ?? "", account: params.get("account") ?? "", direction: params.get("direction") ?? "", month: params.get("month") ?? "" });
  const [v, setV] = useState(initial);
  useEffect(() => setV(initial()), [location.search]); // eslint-disable-line react-hooks/exhaustive-deps
  const search = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (!reinitialisation.demandee || list.filtered) return;
    reinitialisation.demandee = false;
    (search.current ?? document.querySelector<HTMLElement>("main h1"))?.focus();
  }, [list.filtered]);
  const send = (e: FormEvent) => {
    e.preventDefault();
    navigate(withIt(params, { ...v, page: null, record: null }));
  };
  const c = `${fieldClass} border-filet-champ`;
  return (
    <form role="search" aria-label="Filtrer les mouvements" onSubmit={send} className={`${cardClass} grid gap-3 p-4 sm:grid-cols-2 xl:grid-cols-[minmax(0,1fr)_repeat(3,minmax(10.5rem,auto))_auto]`}>
      <label className={labelClass}>
        Recherche
        <input ref={search} type="search" value={v.q} onChange={(e) => setV({ ...v, q: e.target.value })} placeholder={SCREEN.recherche} className={c} />
      </label>
      {list.accounts.length > 1 && (
        <label className={labelClass}>
          Compte
          <select value={v.account} onChange={(e) => setV({ ...v, account: e.target.value })} className={c}>
            <option value="">Tous les comptes</option>
            {list.accounts.map((a) => (
              <option key={a.id} value={String(a.id)}>
                {a.name}
              </option>
            ))}
          </select>
        </label>
      )}
      <label className={labelClass}>
        Sens
        <select value={v.direction} onChange={(e) => setV({ ...v, direction: e.target.value })} className={c}>
          <option value="">Entrées et sorties</option>
          <option value="in">Entrées</option>
          <option value="out">Sorties</option>
        </select>
      </label>
      <label className={labelClass}>
        Mois
        <select value={v.month} onChange={(e) => setV({ ...v, month: e.target.value })} className={c}>
          <option value="">Tous les mois</option>
          {list.months.map((m) => (
            <option key={m} value={m}>
              {month(m)}
            </option>
          ))}
        </select>
      </label>
      <div className="flex flex-wrap items-end gap-2">
        <button type="submit" className={`${buttonClass} bg-encre text-white`}>
          Filtrer
        </button>
        {list.filtered && (
          <Link to={withIt(params, WITHOUT_FILTERS)} onClick={() => (reinitialisation.demandee = true)} className={`inline-flex min-h-11 items-center px-2 text-sm ${linkClass}`}>
            Réinitialiser les filtres
          </Link>
        )}
      </div>
    </form>
  );
}

function Pages({ liste: list }: { liste: FileReconciliation }) {
  const [params] = useSearchParams();
  if (list.pages <= 1) return null;
  const page = (n: number) => withIt(params, { page: n === 1 ? null : String(n), record: null });
  return (
    <nav aria-label="Pages" className="flex flex-wrap items-center gap-3 text-sm text-encre-douce">
      {list.page > 1 && (
        <Link to={page(list.page - 1)} className={`${secondaryClass}`}>
          Précédents
        </Link>
      )}
      <span>
        Page {list.page} sur {list.pages}
      </span>
      {list.page < list.pages && (
        <Link to={page(list.page + 1)} className={`${secondaryClass}`}>
          Suivants
        </Link>
      )}
    </nav>
  );
}

// ── À traiter : la file et le mouvement choisi ───────────────────────────────

const INDEXES: Record<string, string> = {
  sur: "bg-tuile-pousse text-ton-succes",
  piste: "bg-tuile-ble text-ton-attention",
  faible: "bg-encre/7 text-encre-douce",
  aucune: "bg-fond-vide text-texte-discret",
};
const index = (m: TransactionToReconcile) => {
  const h = m.hint;
  if (!h) return null;
  if (h.level === "sur") return "sûr";
  if (h.level === "piste") return h.leads === 1 ? "1 piste" : `${h.leads} pistes`;
  if (h.level === "faible") return "à vérifier";
  return "aucune piste";
};

// Le clavier du Rapprochement (v1 `rapprochement_controller`) : J et K parcourent la file, Entrée
// rapproche la meilleure proposition, E écarte, N crée la pièce. Jamais pendant une saisie, dans une
// fenêtre ouverte, ni avec un modificateur (les raccourcis globaux restent à eux).
export function freeKey(e: KeyboardEvent): boolean {
  if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey || e.defaultPrevented) return false;
  const target = e.target;
  if (target instanceof HTMLElement) {
    if (target.isContentEditable || ["INPUT", "TEXTAREA", "SELECT"].includes(target.tagName)) return false;
    if (target.closest("[contenteditable=true], .ProseMirror, lexxy-editor, trix-editor")) return false;
  }
  return !document.querySelector("[role=dialog], [role=alertdialog], dialog[open]");
}

function ToProcess({
  liste: list,
  aimDetail,
  processed,
  announce,
}: {
  liste: FileReconciliation;
  aimDetail: React.RefObject<boolean>;
  processed: (l: FileReconciliation, id: number, text: string) => Promise<unknown>;
  announce: (text: string) => void;
}) {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const chosen = list.movements.find((m) => String(m.id) === params.get("record")) ?? list.movements[0] ?? null;
  // J / K : le mouvement suivant ou précédent. Le focus va au titre du détail et l'écran le dit.
  const current = useRef({ liste: list, params, choisi: chosen });
  current.current = { liste: list, params, choisi: chosen };
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const k = e.key.toLowerCase();
      if (k !== "j" && k !== "k") return;
      if (!freeKey(e)) return;
      const { liste: l, params: p, choisi: c } = current.current;
      const i = l.movements.findIndex((m) => m.id === c?.id);
      if (i < 0) return;
      e.preventDefault();
      const j = Math.min(Math.max(i + (k === "j" ? 1 : -1), 0), l.movements.length - 1);
      if (j === i) {
        announce(k === "j" ? "Dernier mouvement de la liste." : "Premier mouvement de la liste.");
        return;
      }
      const target = l.movements[j]!;
      aimDetail.current = true;
      announce(`Mouvement ${j + 1} sur ${l.movements.length} : ${nameOf(target)}, ${sign(target)}.`);
      navigate(withIt(p, { record: String(target.id) }), { replace: true });
    };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [announce, navigate, aimDetail]);
  // Le dernier mouvement traité, plus de détail où aller : le titre de l'écran.
  const empty = list.movements.length === 0;
  useEffect(() => {
    if (!empty || !aimDetail.current) return;
    aimDetail.current = false;
    document.querySelector<HTMLElement>("main h1")?.focus();
  }, [empty, aimDetail]);

  if (empty)
    return (
      <div className={`${cardClass} p-6`} data-testid="liste-vide">
        {list.filtered ? (
          <p className="m-0 text-encre-douce">Aucun mouvement à traiter dans ce filtre.</p>
        ) : (
          <>
            <h2 className="m-0 text-xl font-black text-encre">Tout est rapproché</h2>
            <p className="mb-0 mt-2 text-encre-douce">{SCREEN.vide}</p>
          </>
        )}
      </div>
    );

  return (
    <>
    <p className="m-0 text-xs text-encre-douce" data-testid="raccourcis">
      Raccourcis : J et K pour parcourir la file, Entrée pour rapprocher la meilleure proposition, E pour écarter, N pour créer la pièce.
    </p>
    <div className={`${cardClass} grid min-w-0 overflow-hidden lg:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]`}>
      <section aria-label="Mouvements à traiter" className="min-w-0 border-b border-encre/7 lg:border-b-0 lg:border-r">
        <ul className="m-0 max-h-[50vh] list-none overflow-y-auto p-0 lg:max-h-[calc(100vh-16rem)]" data-testid="file">
          {list.movements.map((m) => {
            const current = m.id === chosen?.id;
            return (
              <li key={m.id}>
                <Link
                  to={withIt(params, { record: String(m.id) })}
                  replace
                  onClick={() => (aimDetail.current = true)}
                  aria-current={current ? "true" : undefined}
                  className={`flex min-h-16 w-full min-w-0 items-center gap-3 border-b border-encre/7 px-4 py-2 text-encre no-underline hover:bg-survol-liste aria-[current=true]:bg-encre/10 aria-[current=true]:shadow-[inset_3px_0_0_var(--color-pole-heroes)] ${focus}`}
                  data-testid="file-mouvement"
                >
                  <span className="flex min-w-0 flex-1 flex-col">
                    <span className="truncate text-sm font-bold">{nameOf(m)}</span>
                    <span className="truncate text-xs text-texte-discret">
                      <span className="tabular-nums">{day(m.date)}</span>
                      {m.memo && m.memo !== m.counterpart ? ` · ${m.memo}` : ""}
                    </span>
                  </span>
                  <span className="flex flex-none flex-col items-end gap-1">
                    <span className={`whitespace-nowrap text-sm font-bold tabular-nums ${m.amount_cents < 0 ? "text-encre" : "text-encre"}`}>{sign(m)}</span>
                    {index(m) && <span className={`whitespace-nowrap rounded-full px-2 text-xs font-bold leading-5 ${INDEXES[m.hint!.level]}`}>{index(m)}</span>}
                  </span>
                </Link>
              </li>
            );
          })}
        </ul>
      </section>
      {chosen && <Detail key={chosen.id} liste={list} mouvement={chosen} aimDetail={aimDetail} processed={processed} />}
    </div>
    </>
  );
}

function Detail({
  liste: list,
  mouvement: m,
  aimDetail,
  processed,
}: {
  liste: FileReconciliation;
  mouvement: TransactionToReconcile;
  aimDetail: React.RefObject<boolean>;
  processed: (l: FileReconciliation, id: number, text: string) => Promise<unknown>;
}) {
  const id = useId();
  const title = useRef<HTMLHeadingElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const [sending, setSending] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!aimDetail.current) return;
    aimDetail.current = false;
    title.current?.focus();
  }, []); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);

  // Exercice clôturé : le mouvement ne bouge plus, aucun geste ne part.
  const lock = m.fiscal_locked ? `${id}-verrou` : undefined;
  const gesture = (key: string, action: () => Promise<unknown>, text: string) => {
    if (sending || m.fiscal_locked) return;
    setSending(key);
    setError(null);
    action().then(
      () => processed(list, m.id, text),
      (err) => {
        setSending(null);
        setError(reconciliationRefusalMessage(refusalOf(err)));
      },
    );
  };
  const reconcileWith = (p: ReconciliationProposal) =>
    gesture(`${p.kind}-${p.id}`, () => reconcile(p), `Mouvement « ${nameOf(m)} » rapproché de « ${p.title} ». Mouvement suivant affiché.`);

  const proposals = m.propositions ?? [];
  const visible = proposals.filter((p) => p.level !== "faible");
  const low = proposals.filter((p) => p.level === "faible");
  const output = m.direction === "out";
  // Le tiroir de la dépense (ou de la recette) neuve s'ouvre préremplie de ce mouvement ;
  // à l'enregistrement la pièce s'y rapproche et l'écran revient ici.
  // `retour` : le Rapprochement tel qu'il est (compte, mois, recherche), relu au retour.
  const back = new URLSearchParams(useLocation().search);
  back.delete("record");
  const create = `/administration/${output ? "expenses" : "revenues"}?${new URLSearchParams({ record: "new", from: String(m.id), return_to: `${RECONCILIATION}${back.size ? `?${back}` : ""}` })}`;
  const navigate = useNavigate();
  // Entrée : la meilleure proposition, seulement quand elle est nette. E : écarter. N : créer la pièce.
  const keyboard = useRef<(e: KeyboardEvent) => void>(() => {});
  keyboard.current = (e) => {
    if (!freeKey(e)) return;
    if (e.key === "Enter") {
      // Entrée sur un lien, un bouton ou un résumé garde son sens natif.
      if (e.target instanceof HTMLElement && e.target.closest("a, button, summary")) return;
      // Entrée et E sont des gestes d'argent : une touche tenue (répétition
      // automatique) ne rapproche ni n'écarte le mouvement suivant à la volée.
      if (e.repeat) return;
      const best = visible.find((p) => p.obvious);
      if (!best || sending || m.fiscal_locked) return;
      e.preventDefault();
      reconcileWith(best);
    } else if (e.key === "e" || e.key === "E") {
      if (e.repeat || sending || m.fiscal_locked) return;
      e.preventDefault();
      gesture("ecarter", () => dismissTransaction(m.id, true), `Mouvement « ${nameOf(m)} » écarté. Mouvement suivant affiché.`);
    } else if (e.key === "n" || e.key === "N") {
      e.preventDefault();
      navigate(create);
    }
  };
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => keyboard.current(e);
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, []);

  return (
    <section aria-labelledby={`${id}-titre`} className="flex min-w-0 flex-col gap-5 px-4 pb-8 pt-5 sm:px-6" data-testid="detail">
      <div className="flex flex-col gap-1">
        <span className="text-xs text-encre-douce">{[m.cash_account?.name, day(m.date), output ? "Sortie" : "Entrée"].filter(Boolean).join(" · ")}</span>
        <h2 id={`${id}-titre`} ref={title} tabIndex={-1} className="m-0 flex flex-wrap items-baseline gap-x-3 gap-y-1 focus:outline-none">
          <span className={`text-3xl font-black tabular-nums ${output ? "text-encre" : "text-encre"}`}>{sign(m)}</span>
          <span className="min-w-0 break-words text-base font-bold text-encre">{nameOf(m)}</span>
        </h2>
        {m.memo && m.memo !== m.counterpart && (
          <p className="m-0 mt-1 whitespace-pre-line break-words rounded-xl bg-fond-vide px-3 py-2 text-sm text-encre-douce">
            <span className="font-bold text-encre-douce">Communication : </span>
            {m.memo}
          </p>
        )}
      </div>

      {lock && (
        <p id={lock} className="m-0 rounded-xl bg-fond-vide px-3 py-2 text-sm font-bold text-encre-douce">
          Exercice clôturé : ce mouvement ne bouge plus.
        </p>
      )}

      {error && (
        <p ref={alert} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
          {error}
        </p>
      )}

      <section className="flex flex-col gap-2.5" aria-labelledby={`${id}-pieces`} data-testid="propositions">
        <h3 id={`${id}-pieces`} className="m-0 text-sm font-black text-encre">
          Pièces qui correspondent
        </h3>
        {visible.length > 0 ? (
          <ul className="m-0 flex list-none flex-col gap-2.5 p-0">
            {visible.map((p) => (
              <li key={`${p.kind}-${p.id}`}>
                <Proposal p={p} mouvement={m} envoi={sending} verrou={lock} onReconcile={() => reconcileWith(p)} />
              </li>
            ))}
          </ul>
        ) : low.length > 0 ? (
          <p className="m-0 text-sm text-encre-douce">
            {low.length === 1 ? "Une seule pièce a ce montant, mais rien d'autre ne la relie à ce mouvement." : `${low.length} pièces ont ce montant, mais rien d'autre ne les relie à ce mouvement.`}
          </p>
        ) : (
          <p className="m-0 text-sm text-encre-douce">
            {output
              ? "Aucune pièce de ce montant. Crée-la depuis ce mouvement, cherche-la, ou écarte le mouvement."
              : "Aucune pièce de ce montant. Crée-la depuis ce mouvement, cherche-la, répartis le montant sur des inscriptions, ou écarte le mouvement."}
          </p>
        )}
        {low.length > 0 && (
          <details className="rounded-xl border border-dashed border-encre/10" open={visible.length === 0 && low.length <= 2}>
            <summary className={`flex min-h-11 cursor-pointer items-center px-4 text-sm text-encre-douce ${focus}`}>
              {visible.length > 0
                ? `${low.length === 1 ? "1 autre pièce" : `${low.length} autres pièces`} du même montant, peu probable${low.length > 1 ? "s" : ""}`
                : low.length === 1
                  ? "Voir la pièce"
                  : `Voir les ${low.length} pièces`}
            </summary>
            <ul className="m-0 flex list-none flex-col gap-2 p-2">
              {low.map((p) => (
                <li key={`${p.kind}-${p.id}`}>
                  <Proposal p={p} mouvement={m} envoi={sending} verrou={lock} onReconcile={() => reconcileWith(p)} />
                </li>
              ))}
            </ul>
          </details>
        )}
      </section>

      <section className="flex flex-col gap-2.5" aria-labelledby={`${id}-ou`}>
        <h3 id={`${id}-ou`} className="m-0 text-sm font-black text-encre">
          Ou bien
        </h3>
        <div className="flex flex-wrap gap-2">
          <Link to={create} className={secondaryClass}>
            {output ? "Créer la dépense depuis ce mouvement" : "Créer la recette depuis ce mouvement"}
          </Link>
          <button
            type="button"
            aria-disabled={sending !== null || Boolean(lock) || undefined}
            aria-describedby={lock}
            onClick={() => gesture("ecarter", () => dismissTransaction(m.id, true), `Mouvement « ${nameOf(m)} » écarté. Mouvement suivant affiché.`)}
            className={`${secondaryClass} aria-disabled:opacity-50`}
          >
            {sending === "ecarter" ? "Un instant…" : "Écarter (frais bancaires, transfert interne)"}
          </button>
        </div>
        {!output && (
          <RegistrationShare
            movement={m}
            sending={sending === "registrations"}
            blocked={sending !== null || Boolean(lock)}
            describedBy={lock}
            onConfirm={(parts) =>
              gesture(
                "registrations",
                () => reconcileRegistrations(m.id, parts),
                `Mouvement « ${nameOf(m)} » encaissé sur ${parts.length === 1 ? "1 inscription" : `${parts.length} inscriptions`}. Mouvement suivant affiché.`,
              )
            }
          />
        )}
        <Search mouvement={m} envoi={sending} verrou={lock} onReconcile={reconcileWith} />
      </section>
    </section>
  );
}

function Proposal({ p, mouvement: transaction, envoi: sending, verrou: lock, onReconcile }: { p: ReconciliationProposal; mouvement: TransactionToReconcile; envoi: string | null; verrou?: string; onReconcile: () => void }) {
  const key = `${p.kind}-${p.id}`;
  const best = Boolean(p.obvious);
  const meta = [day(p.date) && `${day(p.date)} (${gap(p.date, transaction.date)})`, p.counterparty, p.reference && `réf. ${p.reference}`, p.status].filter(Boolean);
  return (
    <article
      className={`flex flex-wrap items-center gap-x-4 gap-y-3 rounded-xl bg-white px-4 py-3.5 ${best ? "border-2 border-prune" : "border border-encre/10"}`}
      data-testid="proposition"
    >
      <div className="flex min-w-0 flex-[1_1_16rem] flex-col gap-1">
        {best && <span className="text-xs font-bold text-prune">Meilleure proposition</span>}
        <div className="flex min-w-0 flex-wrap items-center gap-x-2 gap-y-1">
          <span className="rounded bg-tuile-lavande px-1.5 text-xs font-bold leading-5 text-encre-douce">{KINDS[p.kind]}</span>
          <RecordLink kind={p.kind} id={p.id} url={p.url} className={`inline-flex min-h-11 min-w-0 items-center break-words text-sm font-bold text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}>
            {p.title}
          </RecordLink>
        </div>
        {meta.length > 0 && <p className="m-0 text-xs text-encre-douce">{meta.join(" · ")}</p>}
        {(p.reasons?.length || p.warnings?.length) ? (
          <ul className="m-0 mt-0.5 flex list-none flex-wrap gap-1.5 p-0">
            {p.reasons?.map((r) => (
              <li key={r} className="rounded-full bg-tuile-pousse px-2 text-xs font-bold leading-5 text-ton-succes">
                {r}
              </li>
            ))}
            {p.warnings?.map((a) => (
              <li key={a} className="rounded-full bg-tuile-ble px-2 text-xs font-bold leading-5 text-ton-attention">
                Attention : {a}
              </li>
            ))}
          </ul>
        ) : null}
      </div>
      <div className="flex flex-col items-end">
        <span className="text-base font-black tabular-nums text-encre">{euros(p.amount_cents)}</span>
        {p.amount_gap_cents !== 0 && (
          <span className="text-xs font-bold text-ton-attention">
            écart {p.amount_gap_cents > 0 ? "+" : "−"}
            {euros(Math.abs(p.amount_gap_cents))}
          </span>
        )}
        {p.level && <span className="text-xs font-bold text-encre-douce">{LEVELS[p.level]}</span>}
      </div>
      <button
        type="button"
        aria-disabled={sending !== null || Boolean(lock) || undefined}
        aria-describedby={lock}
        onClick={onReconcile}
        className={`inline-flex min-h-11 flex-none items-center rounded-full px-4 text-sm font-bold aria-disabled:opacity-50 ${focus} ${
          best ? "bg-encre text-white hover:bg-encre-douce" : "border border-encre/10 bg-white text-encre"
        }`}
      >
        {sending === key ? "Un instant…" : (VERBS[p.kind] ?? "Rapprocher")}
        <span className="sr-only"> : {p.title}</span>
      </button>
    </article>
  );
}

// « Chercher une autre pièce » : tous montants, le bon sens seulement.
function Search({ mouvement: transaction, envoi: sending, verrou: lock, onReconcile }: { mouvement: TransactionToReconcile; envoi: string | null; verrou?: string; onReconcile: (p: ReconciliationProposal) => void }) {
  const [q, setQ] = useState("");
  const [results, setResults] = useState<ReconciliationProposal[] | null>(null);
  const [searched, setSearched] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (!q.trim() || searched) return;
    setSearched(true);
    setError(null);
    searchRecords(transaction.id, q.trim()).then(
      (r) => {
        setSearched(false);
        setResults(r);
      },
      (err) => {
        setSearched(false);
        setError(reconciliationRefusalMessage(refusalOf(err)));
      },
    );
  };
  return (
    <details className="group rounded-xl border border-encre/10" data-testid="chercher">
      <summary className={`${summary} ${focus}`}>
        Chercher une autre pièce
        <Chevron />
      </summary>
      <div className="flex flex-col gap-3 px-4 pb-4">
        <p className="m-0 text-xs text-encre-douce">Les pièces ouvertes du bon sens, tous montants confondus. Un montant différent reste possible (paiement partiel, frais déduits).</p>
        <form role="search" aria-label="Chercher une autre pièce" onSubmit={send} className="flex flex-wrap items-end gap-2">
          <label className={`${labelClass} min-w-0 flex-[1_1_14rem]`}>
            Nom, fournisseur, client, référence, montant
            <input type="search" value={q} onChange={(e) => setQ(e.target.value)} className={`${fieldClass} border-filet-champ`} />
          </label>
          <button type="submit" aria-disabled={searched || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-50`}>
            Chercher
          </button>
        </form>
        <p role="status" className="m-0 text-sm text-encre-douce">
          {searched ? "Recherche…" : error ?? (results === null ? "" : results.length === 0 ? "Aucune pièce ouverte ne correspond." : `${results.length} pièce${results.length > 1 ? "s" : ""} trouvée${results.length > 1 ? "s" : ""}.`)}
        </p>
        {results && results.length > 0 && (
          <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="resultats">
            {results.map((p) => (
              <li key={`${p.kind}-${p.id}`}>
                <Proposal p={p} mouvement={transaction} envoi={sending} verrou={lock} onReconcile={() => onReconcile(p)} />
              </li>
            ))}
          </ul>
        )}
      </div>
    </details>
  );
}

// ── Écartés et rapprochés ────────────────────────────────────────────────────

function Processed({ liste: list, processed }: { liste: FileReconciliation; processed: (l: FileReconciliation, id: number, text: string) => Promise<unknown> }) {
  const dismissed = list.view === "ignored";
  const [sending, setSending] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  // Après un geste, le focus va au bouton de la rangée suivante, sinon au titre.
  const aim = useRef<number | null | undefined>(undefined);
  useEffect(() => {
    if (aim.current === undefined || sending !== null) return;
    const target = aim.current === null ? null : document.querySelector<HTMLElement>(`[data-line="${aim.current}"] button`);
    aim.current = undefined;
    (target ?? document.querySelector<HTMLElement>("main h1"))?.focus();
  }, [list, sending]);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);

  if (list.movements.length === 0)
    return (
      <div className={`${cardClass} p-6`} data-testid="liste-vide">
        <p className="m-0 text-encre-douce">
          {list.filtered ? "Aucun mouvement dans ce filtre." : dismissed ? "Aucun mouvement écarté." : "Aucun mouvement rapproché pour l'instant."}
        </p>
      </div>
    );

  const act = (m: TransactionToReconcile) => {
    if (m.fiscal_locked || sending !== null) return;
    setSending(m.id);
    setError(null);
    const action = dismissed ? dismissTransaction(m.id, false) : undoReconciliation(m.id);
    action.then(
      () => {
        aim.current = neighbourRecord(list.movements, m.id);
        return processed(list, m.id, dismissed ? `Mouvement « ${nameOf(m)} » remis dans la file à traiter.` : `Rapprochement de « ${nameOf(m)} » défait : le mouvement revient dans la file à traiter.`).then(() =>
          setSending(null),
        );
      },
      (err) => {
        setSending(null);
        setError(reconciliationRefusalMessage(refusalOf(err)));
      },
    );
  };

  return (
    <div className="flex flex-col gap-3">
      {error && (
        <p ref={alert} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
          {error}
        </p>
      )}
      <ul className={`${cardClass} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`} data-testid={dismissed ? "ecartes" : "rapproches"}>
        {list.movements.map((m) => {
          const doc = m.reconciled_document;
          return (
            <li key={m.id} data-line={m.id} className="flex flex-wrap items-center justify-between gap-3 px-4 py-3">
              <div className="min-w-0 flex-[1_1_14rem]">
                <p className="m-0 truncate text-sm font-bold text-encre">{nameOf(m)}</p>
                <p className="m-0 text-xs text-encre-douce">
                  <span className="tabular-nums">{day(m.date)}</span>
                  {m.cash_account ? ` · ${m.cash_account.name}` : ""}
                </p>
                {doc && (
                  <p className="m-0 text-xs text-encre-douce">
                    {"Rapproché de "}
                    <RecordLink kind={doc.type === "Expense" ? "expense" : doc.type === "Revenue" ? "revenue" : "autre"} id={doc.id} url={doc.url} className={`inline-flex min-h-11 items-center text-sm ${linkClass}`}>
                      {doc.name || "Sans libellé"}
                    </RecordLink>
                  </p>
                )}
              </div>
              <span className={`text-sm font-bold tabular-nums ${m.amount_cents < 0 ? "text-encre" : "text-encre"}`}>{sign(m)}</span>
              <button
                type="button"
                aria-disabled={sending !== null || m.fiscal_locked || undefined}
                aria-describedby={m.fiscal_locked ? `verrou-${m.id}` : undefined}
                onClick={() => act(m)}
                className={`${secondaryClass} aria-disabled:opacity-50`}
              >
                {sending === m.id ? "Un instant…" : dismissed ? "Remettre dans la file" : "Défaire le rapprochement"}
                <span className="sr-only"> : {nameOf(m)}</span>
              </button>
              {m.fiscal_locked && <p id={`verrou-${m.id}`} className="m-0 w-full text-xs text-encre-douce">Exercice clôturé : ce mouvement ne bouge plus.</p>}
            </li>
          );
        })}
      </ul>
    </div>
  );
}
