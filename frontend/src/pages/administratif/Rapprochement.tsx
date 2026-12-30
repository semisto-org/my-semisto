import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import {
  chercherPieces,
  defaireRapprochement,
  ecarterMouvement,
  euros,
  messageRefusRapprochement,
  rapprocher,
  reconcileRegistrations,
  refusDe,
  useRapprochement,
  type FileRapprochement,
  type MouvementARapprocher,
  type PropositionRapprochement,
} from "../../api/administratif";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { champ, etiquette, secondaire } from "./FormulaireDepense";
import { Chevron, RegistrationShare, summary } from "./RegistrationShare";
import { Onglets, RAPPROCHEMENT, avec as avecBase, jour, lien, voisine, type Ecran } from "./PiecesCommunes";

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

const ECRAN: Ecran = {
  base: "/administration/reconciliation",
  singulier: "mouvement",
  pluriel: "mouvements",
  Nom: "Mouvement",
  recherche: "Contrepartie ou communication",
  vide: "Les mouvements bancaires arriveront ici.",
  masculin: true,
};
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(ECRAN.base, params, changements);

const NIVEAUX: Record<string, string> = { sur: "sûr", probable: "probable", faible: "peu probable" };
const SORTES: Record<string, string> = { expense: "Dépense", revenue: "Recette", km: "Note km", payment: "Paiement", inscription: "Inscription", vat_declaration: "Déclaration TVA" };
const VERBES: Record<string, string> = { km: "Payer et rapprocher", payment: "Encaisser et rapprocher", inscription: "Encaisser et rapprocher" };
const nomDe = (m: { counterpart: string | null; memo: string | null }) => m.counterpart || m.memo || "Sans libellé";
const signe = (m: MouvementARapprocher) => `${m.amount_cents < 0 ? "−" : "+"}${euros(Math.abs(m.amount_cents))}`;
const mois = (cle: string) => {
  const [a, m] = cle.split("-").map(Number);
  const texte = new Intl.DateTimeFormat("fr-BE", { month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(Date.UTC(a!, m! - 1, 1)));
  return texte.charAt(0).toUpperCase() + texte.slice(1);
};

// L'écart de date entre la pièce et le mouvement, en clair (v1 `rapprochement_ecart`).
function ecart(piece: string | null, mouvement: string) {
  if (!piece) return null;
  const jours = Math.round((Date.parse(mouvement) - Date.parse(piece)) / 86_400_000);
  if (jours === 0) return "le même jour";
  const sens = jours > 0 ? "avant" : "après";
  const n = Math.abs(jours);
  if (n < 45) return `${n} jour${n > 1 ? "s" : ""} ${sens} le mouvement`;
  if (n < 365) return `${Math.round(n / 30.4)} mois ${sens} le mouvement`;
  const ans = Math.floor(n / 365);
  return ans === 1 ? `plus d'un an ${sens} le mouvement` : `${ans} ans ${sens} le mouvement`;
}

// La pièce d'une proposition : son tiroir React (dépense, recette), ou l'adresse que l'API donne (la TVA du trimestre).
function LienPiece({ kind, id, url, children, className }: { kind: string; id: number; url: string | null; children: ReactNode; className: string }) {
  if (kind === "expense") return <Link to={`/administration/expenses?record=${id}`} className={className}>{children}</Link>;
  if (kind === "revenue") return <Link to={`/administration/revenues?record=${id}`} className={className}>{children}</Link>;
  if (url) return <Lien url={url} className={className}>{children}</Lien>;
  return <span>{children}</span>;
}

export function Rapprochement() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const client = useQueryClient();
  const lentille = useLentilleAdministratif();
  const requete = useRapprochement(params, lentille === true);
  const [annonce, setAnnonce] = useState("");
  // Après un geste, ou un mouvement choisi dans la file, le focus va au titre
  // du mouvement affiché (ou au titre de l'écran quand il n'y en a plus).
  // Revenu d'une pièce créée depuis un mouvement : l'annonce vient de l'état de
  // navigation, le focus va au titre du mouvement suivant (ou au h1 si la liste est vide).
  const lieu = useLocation();
  const recue = (lieu.state as { annonce?: string } | null)?.annonce;
  const viserDetail = useRef(Boolean(recue));
  const dite = useRef<string | null>(null);
  const chargee = requete.data !== undefined;
  useEffect(() => {
    if (!recue || !chargee || dite.current === lieu.key) return;
    dite.current = lieu.key;
    setAnnonce(recue);
  }, [recue, chargee, lieu.key]);
  const statut = params.get("status");

  const relire = () => client.invalidateQueries({ queryKey: ["administratif", "rapprochement"] });
  // Le mouvement traité quitte sa liste : on passe à son voisin.
  const traite = (l: FileRapprochement, id: number, texte: string) => {
    const suivant = voisine(l.movements, id);
    viserDetail.current = true;
    setAnnonce(texte);
    naviguer(avec(params, { record: suivant === null ? null : String(suivant) }), { replace: true });
    return relire();
  };

  return (
    <CadreAdministratif
      titre="Rapprochement"
      ecran="reconciliation"
      lentille={lentille}
      requete={requete}
      sousTitre={(l) =>
        l.counts.to_process === 0
          ? "Rien à traiter."
          : `${l.counts.to_process === 1 ? "1 mouvement" : `${l.counts.to_process.toLocaleString("fr-BE")} mouvements`} à traiter, ${euros(l.total_open_cents)} au total.`
      }
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {requete.isPlaceholderData ? "Mise à jour de la liste…" : ""}
          </p>
          <p role="status" className="sr-only" data-testid="annonce">
            {annonce}
          </p>
          <Progression liste={l} statut={statut} />
          <Filtres liste={l} />
          {l.view === "to_process" ? (
            <ATraiter liste={l} viserDetail={viserDetail} traite={traite} annoncer={setAnnonce} />
          ) : (
            <Traites liste={l} traite={traite} />
          )}
          <Pages liste={l} />
        </div>
      )}
    </CadreAdministratif>
  );
}

// ── Onglets, progression, filtres ────────────────────────────────────────────

function Progression({ liste, statut }: { liste: FileRapprochement; statut: string | null }) {
  const { to_process, ignored, reconciled } = liste.counts;
  const total = to_process + ignored + reconciled;
  const pct = total === 0 ? 100 : Math.floor(((ignored + reconciled) * 100) / total);
  const onglets = [
    { cle: null, libelle: "À traiter", nombre: to_process },
    { cle: "ecartes", libelle: "Écartés", nombre: ignored },
    { cle: "rapproches", libelle: "Rapprochés", nombre: reconciled },
  ];
  return (
    <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
      <Onglets ecran={ECRAN} liste={{ onglets, filtres: { status: statut === "ecartes" || statut === "rapproches" ? statut : null } }} />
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
const SANS_FILTRES = { q: null, account: null, direction: null, month: null, page: null, record: null };

// Les filtres de la v1 (compte, sens, mois, recherche) s'appliquent au bouton
// « Filtrer » : rien ne part en changeant une liste.
function Filtres({ liste }: { liste: FileRapprochement }) {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const location = useLocation();
  const initial = () => ({ q: params.get("q") ?? "", account: params.get("account") ?? "", direction: params.get("direction") ?? "", month: params.get("month") ?? "" });
  const [v, setV] = useState(initial);
  useEffect(() => setV(initial()), [location.search]); // eslint-disable-line react-hooks/exhaustive-deps
  const recherche = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (!reinitialisation.demandee || liste.filtered) return;
    reinitialisation.demandee = false;
    (recherche.current ?? document.querySelector<HTMLElement>("main h1"))?.focus();
  }, [liste.filtered]);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    naviguer(avec(params, { ...v, page: null, record: null }));
  };
  const c = `${champ} border-filet-champ`;
  return (
    <form role="search" aria-label="Filtrer les mouvements" onSubmit={envoyer} className={`${carte} grid gap-3 p-4 sm:grid-cols-2 xl:grid-cols-[minmax(0,1fr)_repeat(3,minmax(10.5rem,auto))_auto]`}>
      <label className={etiquette}>
        Recherche
        <input ref={recherche} type="search" value={v.q} onChange={(e) => setV({ ...v, q: e.target.value })} placeholder={ECRAN.recherche} className={c} />
      </label>
      {liste.accounts.length > 1 && (
        <label className={etiquette}>
          Compte
          <select value={v.account} onChange={(e) => setV({ ...v, account: e.target.value })} className={c}>
            <option value="">Tous les comptes</option>
            {liste.accounts.map((a) => (
              <option key={a.id} value={String(a.id)}>
                {a.name}
              </option>
            ))}
          </select>
        </label>
      )}
      <label className={etiquette}>
        Sens
        <select value={v.direction} onChange={(e) => setV({ ...v, direction: e.target.value })} className={c}>
          <option value="">Entrées et sorties</option>
          <option value="in">Entrées</option>
          <option value="out">Sorties</option>
        </select>
      </label>
      <label className={etiquette}>
        Mois
        <select value={v.month} onChange={(e) => setV({ ...v, month: e.target.value })} className={c}>
          <option value="">Tous les mois</option>
          {liste.months.map((m) => (
            <option key={m} value={m}>
              {mois(m)}
            </option>
          ))}
        </select>
      </label>
      <div className="flex flex-wrap items-end gap-2">
        <button type="submit" className={`${bouton} bg-encre text-white`}>
          Filtrer
        </button>
        {liste.filtered && (
          <Link to={avec(params, SANS_FILTRES)} onClick={() => (reinitialisation.demandee = true)} className={`inline-flex min-h-11 items-center px-2 text-sm ${lien}`}>
            Réinitialiser les filtres
          </Link>
        )}
      </div>
    </form>
  );
}

function Pages({ liste }: { liste: FileRapprochement }) {
  const [params] = useSearchParams();
  if (liste.pages <= 1) return null;
  const page = (n: number) => avec(params, { page: n === 1 ? null : String(n), record: null });
  return (
    <nav aria-label="Pages" className="flex flex-wrap items-center gap-3 text-sm text-encre-douce">
      {liste.page > 1 && (
        <Link to={page(liste.page - 1)} className={`${secondaire}`}>
          Précédents
        </Link>
      )}
      <span>
        Page {liste.page} sur {liste.pages}
      </span>
      {liste.page < liste.pages && (
        <Link to={page(liste.page + 1)} className={`${secondaire}`}>
          Suivants
        </Link>
      )}
    </nav>
  );
}

// ── À traiter : la file et le mouvement choisi ───────────────────────────────

const INDICES: Record<string, string> = {
  sur: "bg-tuile-pousse text-ton-succes",
  piste: "bg-tuile-ble text-ton-attention",
  faible: "bg-encre/7 text-encre-douce",
  aucune: "bg-fond-vide text-texte-discret",
};
const indice = (m: MouvementARapprocher) => {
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
export function toucheLibre(e: KeyboardEvent): boolean {
  if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey || e.defaultPrevented) return false;
  const cible = e.target;
  if (cible instanceof HTMLElement) {
    if (cible.isContentEditable || ["INPUT", "TEXTAREA", "SELECT"].includes(cible.tagName)) return false;
    if (cible.closest("[contenteditable=true], .ProseMirror, lexxy-editor, trix-editor")) return false;
  }
  return !document.querySelector("[role=dialog], [role=alertdialog], dialog[open]");
}

function ATraiter({
  liste,
  viserDetail,
  traite,
  annoncer,
}: {
  liste: FileRapprochement;
  viserDetail: React.RefObject<boolean>;
  traite: (l: FileRapprochement, id: number, texte: string) => Promise<unknown>;
  annoncer: (texte: string) => void;
}) {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const choisi = liste.movements.find((m) => String(m.id) === params.get("record")) ?? liste.movements[0] ?? null;
  // J / K : le mouvement suivant ou précédent. Le focus va au titre du détail et l'écran le dit.
  const courant = useRef({ liste, params, choisi });
  courant.current = { liste, params, choisi };
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const k = e.key.toLowerCase();
      if (k !== "j" && k !== "k") return;
      if (!toucheLibre(e)) return;
      const { liste: l, params: p, choisi: c } = courant.current;
      const i = l.movements.findIndex((m) => m.id === c?.id);
      if (i < 0) return;
      e.preventDefault();
      const j = Math.min(Math.max(i + (k === "j" ? 1 : -1), 0), l.movements.length - 1);
      if (j === i) {
        annoncer(k === "j" ? "Dernier mouvement de la liste." : "Premier mouvement de la liste.");
        return;
      }
      const cible = l.movements[j]!;
      viserDetail.current = true;
      annoncer(`Mouvement ${j + 1} sur ${l.movements.length} : ${nomDe(cible)}, ${signe(cible)}.`);
      naviguer(avec(p, { record: String(cible.id) }), { replace: true });
    };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [annoncer, naviguer, viserDetail]);
  // Le dernier mouvement traité, plus de détail où aller : le titre de l'écran.
  const vide = liste.movements.length === 0;
  useEffect(() => {
    if (!vide || !viserDetail.current) return;
    viserDetail.current = false;
    document.querySelector<HTMLElement>("main h1")?.focus();
  }, [vide, viserDetail]);

  if (vide)
    return (
      <div className={`${carte} p-6`} data-testid="liste-vide">
        {liste.filtered ? (
          <p className="m-0 text-encre-douce">Aucun mouvement à traiter dans ce filtre.</p>
        ) : (
          <>
            <h2 className="m-0 text-xl font-black text-encre">Tout est rapproché</h2>
            <p className="mb-0 mt-2 text-encre-douce">{ECRAN.vide}</p>
          </>
        )}
      </div>
    );

  return (
    <>
    <p className="m-0 text-xs text-encre-douce" data-testid="raccourcis">
      Raccourcis : J et K pour parcourir la file, Entrée pour rapprocher la meilleure proposition, E pour écarter, N pour créer la pièce.
    </p>
    <div className={`${carte} grid min-w-0 overflow-hidden lg:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]`}>
      <section aria-label="Mouvements à traiter" className="min-w-0 border-b border-encre/7 lg:border-b-0 lg:border-r">
        <ul className="m-0 max-h-[50vh] list-none overflow-y-auto p-0 lg:max-h-[calc(100vh-16rem)]" data-testid="file">
          {liste.movements.map((m) => {
            const courant = m.id === choisi?.id;
            return (
              <li key={m.id}>
                <Link
                  to={avec(params, { record: String(m.id) })}
                  replace
                  onClick={() => (viserDetail.current = true)}
                  aria-current={courant ? "true" : undefined}
                  className={`flex min-h-16 w-full min-w-0 items-center gap-3 border-b border-encre/7 px-4 py-2 text-encre no-underline hover:bg-survol-liste aria-[current=true]:bg-encre/10 aria-[current=true]:shadow-[inset_3px_0_0_var(--color-pole-heroes)] ${focus}`}
                  data-testid="file-mouvement"
                >
                  <span className="flex min-w-0 flex-1 flex-col">
                    <span className="truncate text-sm font-bold">{nomDe(m)}</span>
                    <span className="truncate text-xs text-texte-discret">
                      <span className="tabular-nums">{jour(m.date)}</span>
                      {m.memo && m.memo !== m.counterpart ? ` · ${m.memo}` : ""}
                    </span>
                  </span>
                  <span className="flex flex-none flex-col items-end gap-1">
                    <span className={`whitespace-nowrap text-sm font-bold tabular-nums ${m.amount_cents < 0 ? "text-encre" : "text-encre"}`}>{signe(m)}</span>
                    {indice(m) && <span className={`whitespace-nowrap rounded-full px-2 text-xs font-bold leading-5 ${INDICES[m.hint!.level]}`}>{indice(m)}</span>}
                  </span>
                </Link>
              </li>
            );
          })}
        </ul>
      </section>
      {choisi && <Detail key={choisi.id} liste={liste} mouvement={choisi} viserDetail={viserDetail} traite={traite} />}
    </div>
    </>
  );
}

function Detail({
  liste,
  mouvement: m,
  viserDetail,
  traite,
}: {
  liste: FileRapprochement;
  mouvement: MouvementARapprocher;
  viserDetail: React.RefObject<boolean>;
  traite: (l: FileRapprochement, id: number, texte: string) => Promise<unknown>;
}) {
  const id = useId();
  const titre = useRef<HTMLHeadingElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const [envoi, setEnvoi] = useState<string | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);

  useEffect(() => {
    if (!viserDetail.current) return;
    viserDetail.current = false;
    titre.current?.focus();
  }, []); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);

  // Exercice clôturé : le mouvement ne bouge plus, aucun geste ne part.
  const verrou = m.fiscal_locked ? `${id}-verrou` : undefined;
  const geste = (cle: string, action: () => Promise<unknown>, texte: string) => {
    if (envoi || m.fiscal_locked) return;
    setEnvoi(cle);
    setErreur(null);
    action().then(
      () => traite(liste, m.id, texte),
      (err) => {
        setEnvoi(null);
        setErreur(messageRefusRapprochement(refusDe(err)));
      },
    );
  };
  const rapprocherAvec = (p: PropositionRapprochement) =>
    geste(`${p.kind}-${p.id}`, () => rapprocher(p), `Mouvement « ${nomDe(m)} » rapproché de « ${p.title} ». Mouvement suivant affiché.`);

  const propositions = m.propositions ?? [];
  const visibles = propositions.filter((p) => p.level !== "faible");
  const faibles = propositions.filter((p) => p.level === "faible");
  const sortie = m.direction === "out";
  // Le tiroir de la dépense (ou de la recette) neuve s'ouvre préremplie de ce mouvement ;
  // à l'enregistrement la pièce s'y rapproche et l'écran revient ici.
  // `retour` : le Rapprochement tel qu'il est (compte, mois, recherche), relu au retour.
  const retour = new URLSearchParams(useLocation().search);
  retour.delete("record");
  const creer = `/administration/${sortie ? "expenses" : "revenues"}?${new URLSearchParams({ record: "new", from: String(m.id), return_to: `${RAPPROCHEMENT}${retour.size ? `?${retour}` : ""}` })}`;
  const naviguer = useNavigate();
  // Entrée : la meilleure proposition, seulement quand elle est nette. E : écarter. N : créer la pièce.
  const clavier = useRef<(e: KeyboardEvent) => void>(() => {});
  clavier.current = (e) => {
    if (!toucheLibre(e)) return;
    if (e.key === "Enter") {
      // Entrée sur un lien, un bouton ou un résumé garde son sens natif.
      if (e.target instanceof HTMLElement && e.target.closest("a, button, summary")) return;
      // Entrée et E sont des gestes d'argent : une touche tenue (répétition
      // automatique) ne rapproche ni n'écarte le mouvement suivant à la volée.
      if (e.repeat) return;
      const meilleure = visibles.find((p) => p.obvious);
      if (!meilleure || envoi || m.fiscal_locked) return;
      e.preventDefault();
      rapprocherAvec(meilleure);
    } else if (e.key === "e" || e.key === "E") {
      if (e.repeat || envoi || m.fiscal_locked) return;
      e.preventDefault();
      geste("ecarter", () => ecarterMouvement(m.id, true), `Mouvement « ${nomDe(m)} » écarté. Mouvement suivant affiché.`);
    } else if (e.key === "n" || e.key === "N") {
      e.preventDefault();
      naviguer(creer);
    }
  };
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => clavier.current(e);
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, []);

  return (
    <section aria-labelledby={`${id}-titre`} className="flex min-w-0 flex-col gap-5 px-4 pb-8 pt-5 sm:px-6" data-testid="detail">
      <div className="flex flex-col gap-1">
        <span className="text-xs text-encre-douce">{[m.cash_account?.name, jour(m.date), sortie ? "Sortie" : "Entrée"].filter(Boolean).join(" · ")}</span>
        <h2 id={`${id}-titre`} ref={titre} tabIndex={-1} className="m-0 flex flex-wrap items-baseline gap-x-3 gap-y-1 focus:outline-none">
          <span className={`text-3xl font-black tabular-nums ${sortie ? "text-encre" : "text-encre"}`}>{signe(m)}</span>
          <span className="min-w-0 break-words text-base font-bold text-encre">{nomDe(m)}</span>
        </h2>
        {m.memo && m.memo !== m.counterpart && (
          <p className="m-0 mt-1 whitespace-pre-line break-words rounded-xl bg-fond-vide px-3 py-2 text-sm text-encre-douce">
            <span className="font-bold text-encre-douce">Communication : </span>
            {m.memo}
          </p>
        )}
      </div>

      {verrou && (
        <p id={verrou} className="m-0 rounded-xl bg-fond-vide px-3 py-2 text-sm font-bold text-encre-douce">
          Exercice clôturé : ce mouvement ne bouge plus.
        </p>
      )}

      {erreur && (
        <p ref={alerte} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
          {erreur}
        </p>
      )}

      <section className="flex flex-col gap-2.5" aria-labelledby={`${id}-pieces`} data-testid="propositions">
        <h3 id={`${id}-pieces`} className="m-0 text-sm font-black text-encre">
          Pièces qui correspondent
        </h3>
        {visibles.length > 0 ? (
          <ul className="m-0 flex list-none flex-col gap-2.5 p-0">
            {visibles.map((p) => (
              <li key={`${p.kind}-${p.id}`}>
                <Proposition p={p} mouvement={m} envoi={envoi} verrou={verrou} onRapprocher={() => rapprocherAvec(p)} />
              </li>
            ))}
          </ul>
        ) : faibles.length > 0 ? (
          <p className="m-0 text-sm text-encre-douce">
            {faibles.length === 1 ? "Une seule pièce a ce montant, mais rien d'autre ne la relie à ce mouvement." : `${faibles.length} pièces ont ce montant, mais rien d'autre ne les relie à ce mouvement.`}
          </p>
        ) : (
          <p className="m-0 text-sm text-encre-douce">
            {sortie
              ? "Aucune pièce de ce montant. Crée-la depuis ce mouvement, cherche-la, ou écarte le mouvement."
              : "Aucune pièce de ce montant. Crée-la depuis ce mouvement, cherche-la, répartis le montant sur des inscriptions, ou écarte le mouvement."}
          </p>
        )}
        {faibles.length > 0 && (
          <details className="rounded-xl border border-dashed border-encre/10" open={visibles.length === 0 && faibles.length <= 2}>
            <summary className={`flex min-h-11 cursor-pointer items-center px-4 text-sm text-encre-douce ${focus}`}>
              {visibles.length > 0
                ? `${faibles.length === 1 ? "1 autre pièce" : `${faibles.length} autres pièces`} du même montant, peu probable${faibles.length > 1 ? "s" : ""}`
                : faibles.length === 1
                  ? "Voir la pièce"
                  : `Voir les ${faibles.length} pièces`}
            </summary>
            <ul className="m-0 flex list-none flex-col gap-2 p-2">
              {faibles.map((p) => (
                <li key={`${p.kind}-${p.id}`}>
                  <Proposition p={p} mouvement={m} envoi={envoi} verrou={verrou} onRapprocher={() => rapprocherAvec(p)} />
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
          <Link to={creer} className={secondaire}>
            {sortie ? "Créer la dépense depuis ce mouvement" : "Créer la recette depuis ce mouvement"}
          </Link>
          <button
            type="button"
            aria-disabled={envoi !== null || Boolean(verrou) || undefined}
            aria-describedby={verrou}
            onClick={() => geste("ecarter", () => ecarterMouvement(m.id, true), `Mouvement « ${nomDe(m)} » écarté. Mouvement suivant affiché.`)}
            className={`${secondaire} aria-disabled:opacity-50`}
          >
            {envoi === "ecarter" ? "Un instant…" : "Écarter (frais bancaires, transfert interne)"}
          </button>
        </div>
        {!sortie && (
          <RegistrationShare
            movement={m}
            sending={envoi === "registrations"}
            blocked={envoi !== null || Boolean(verrou)}
            describedBy={verrou}
            onConfirm={(parts) =>
              geste(
                "registrations",
                () => reconcileRegistrations(m.id, parts),
                `Mouvement « ${nomDe(m)} » encaissé sur ${parts.length === 1 ? "1 inscription" : `${parts.length} inscriptions`}. Mouvement suivant affiché.`,
              )
            }
          />
        )}
        <Chercher mouvement={m} envoi={envoi} verrou={verrou} onRapprocher={rapprocherAvec} />
      </section>
    </section>
  );
}

function Proposition({ p, mouvement, envoi, verrou, onRapprocher }: { p: PropositionRapprochement; mouvement: MouvementARapprocher; envoi: string | null; verrou?: string; onRapprocher: () => void }) {
  const cle = `${p.kind}-${p.id}`;
  const meilleure = Boolean(p.obvious);
  const meta = [jour(p.date) && `${jour(p.date)} (${ecart(p.date, mouvement.date)})`, p.counterparty, p.reference && `réf. ${p.reference}`, p.status].filter(Boolean);
  return (
    <article
      className={`flex flex-wrap items-center gap-x-4 gap-y-3 rounded-xl bg-white px-4 py-3.5 ${meilleure ? "border-2 border-prune" : "border border-encre/10"}`}
      data-testid="proposition"
    >
      <div className="flex min-w-0 flex-[1_1_16rem] flex-col gap-1">
        {meilleure && <span className="text-xs font-bold text-prune">Meilleure proposition</span>}
        <div className="flex min-w-0 flex-wrap items-center gap-x-2 gap-y-1">
          <span className="rounded bg-tuile-lavande px-1.5 text-xs font-bold leading-5 text-encre-douce">{SORTES[p.kind]}</span>
          <LienPiece kind={p.kind} id={p.id} url={p.url} className={`inline-flex min-h-11 min-w-0 items-center break-words text-sm font-bold text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}>
            {p.title}
          </LienPiece>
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
        {p.level && <span className="text-xs font-bold text-encre-douce">{NIVEAUX[p.level]}</span>}
      </div>
      <button
        type="button"
        aria-disabled={envoi !== null || Boolean(verrou) || undefined}
        aria-describedby={verrou}
        onClick={onRapprocher}
        className={`inline-flex min-h-11 flex-none items-center rounded-full px-4 text-sm font-bold aria-disabled:opacity-50 ${focus} ${
          meilleure ? "bg-encre text-white hover:bg-encre-douce" : "border border-encre/10 bg-white text-encre"
        }`}
      >
        {envoi === cle ? "Un instant…" : (VERBES[p.kind] ?? "Rapprocher")}
        <span className="sr-only"> : {p.title}</span>
      </button>
    </article>
  );
}

// « Chercher une autre pièce » : tous montants, le bon sens seulement.
function Chercher({ mouvement, envoi, verrou, onRapprocher }: { mouvement: MouvementARapprocher; envoi: string | null; verrou?: string; onRapprocher: (p: PropositionRapprochement) => void }) {
  const [q, setQ] = useState("");
  const [resultats, setResultats] = useState<PropositionRapprochement[] | null>(null);
  const [cherche, setCherche] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (!q.trim() || cherche) return;
    setCherche(true);
    setErreur(null);
    chercherPieces(mouvement.id, q.trim()).then(
      (r) => {
        setCherche(false);
        setResultats(r);
      },
      (err) => {
        setCherche(false);
        setErreur(messageRefusRapprochement(refusDe(err)));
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
        <form role="search" aria-label="Chercher une autre pièce" onSubmit={envoyer} className="flex flex-wrap items-end gap-2">
          <label className={`${etiquette} min-w-0 flex-[1_1_14rem]`}>
            Nom, fournisseur, client, référence, montant
            <input type="search" value={q} onChange={(e) => setQ(e.target.value)} className={`${champ} border-filet-champ`} />
          </label>
          <button type="submit" aria-disabled={cherche || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-50`}>
            Chercher
          </button>
        </form>
        <p role="status" className="m-0 text-sm text-encre-douce">
          {cherche ? "Recherche…" : erreur ?? (resultats === null ? "" : resultats.length === 0 ? "Aucune pièce ouverte ne correspond." : `${resultats.length} pièce${resultats.length > 1 ? "s" : ""} trouvée${resultats.length > 1 ? "s" : ""}.`)}
        </p>
        {resultats && resultats.length > 0 && (
          <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="resultats">
            {resultats.map((p) => (
              <li key={`${p.kind}-${p.id}`}>
                <Proposition p={p} mouvement={mouvement} envoi={envoi} verrou={verrou} onRapprocher={() => onRapprocher(p)} />
              </li>
            ))}
          </ul>
        )}
      </div>
    </details>
  );
}

// ── Écartés et rapprochés ────────────────────────────────────────────────────

function Traites({ liste, traite }: { liste: FileRapprochement; traite: (l: FileRapprochement, id: number, texte: string) => Promise<unknown> }) {
  const ecartes = liste.view === "ignored";
  const [envoi, setEnvoi] = useState<number | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  // Après un geste, le focus va au bouton de la rangée suivante, sinon au titre.
  const viser = useRef<number | null | undefined>(undefined);
  useEffect(() => {
    if (viser.current === undefined || envoi !== null) return;
    const cible = viser.current === null ? null : document.querySelector<HTMLElement>(`[data-rangee="${viser.current}"] button`);
    viser.current = undefined;
    (cible ?? document.querySelector<HTMLElement>("main h1"))?.focus();
  }, [liste, envoi]);
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);

  if (liste.movements.length === 0)
    return (
      <div className={`${carte} p-6`} data-testid="liste-vide">
        <p className="m-0 text-encre-douce">
          {liste.filtered ? "Aucun mouvement dans ce filtre." : ecartes ? "Aucun mouvement écarté." : "Aucun mouvement rapproché pour l'instant."}
        </p>
      </div>
    );

  const agir = (m: MouvementARapprocher) => {
    if (m.fiscal_locked || envoi !== null) return;
    setEnvoi(m.id);
    setErreur(null);
    const action = ecartes ? ecarterMouvement(m.id, false) : defaireRapprochement(m.id);
    action.then(
      () => {
        viser.current = voisine(liste.movements, m.id);
        return traite(liste, m.id, ecartes ? `Mouvement « ${nomDe(m)} » remis dans la file à traiter.` : `Rapprochement de « ${nomDe(m)} » défait : le mouvement revient dans la file à traiter.`).then(() =>
          setEnvoi(null),
        );
      },
      (err) => {
        setEnvoi(null);
        setErreur(messageRefusRapprochement(refusDe(err)));
      },
    );
  };

  return (
    <div className="flex flex-col gap-3">
      {erreur && (
        <p ref={alerte} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
          {erreur}
        </p>
      )}
      <ul className={`${carte} m-0 list-none divide-y divide-encre/7 overflow-hidden p-0`} data-testid={ecartes ? "ecartes" : "rapproches"}>
        {liste.movements.map((m) => {
          const doc = m.reconciled_document;
          return (
            <li key={m.id} data-rangee={m.id} className="flex flex-wrap items-center justify-between gap-3 px-4 py-3">
              <div className="min-w-0 flex-[1_1_14rem]">
                <p className="m-0 truncate text-sm font-bold text-encre">{nomDe(m)}</p>
                <p className="m-0 text-xs text-encre-douce">
                  <span className="tabular-nums">{jour(m.date)}</span>
                  {m.cash_account ? ` · ${m.cash_account.name}` : ""}
                </p>
                {doc && (
                  <p className="m-0 text-xs text-encre-douce">
                    {"Rapproché de "}
                    <LienPiece kind={doc.type === "Expense" ? "expense" : doc.type === "Revenue" ? "revenue" : "autre"} id={doc.id} url={doc.url} className={`inline-flex min-h-11 items-center text-sm ${lien}`}>
                      {doc.name || "Sans libellé"}
                    </LienPiece>
                  </p>
                )}
              </div>
              <span className={`text-sm font-bold tabular-nums ${m.amount_cents < 0 ? "text-encre" : "text-encre"}`}>{signe(m)}</span>
              <button
                type="button"
                aria-disabled={envoi !== null || m.fiscal_locked || undefined}
                aria-describedby={m.fiscal_locked ? `verrou-${m.id}` : undefined}
                onClick={() => agir(m)}
                className={`${secondaire} aria-disabled:opacity-50`}
              >
                {envoi === m.id ? "Un instant…" : ecartes ? "Remettre dans la file" : "Défaire le rapprochement"}
                <span className="sr-only"> : {nomDe(m)}</span>
              </button>
              {m.fiscal_locked && <p id={`verrou-${m.id}`} className="m-0 w-full text-xs text-encre-douce">Exercice clôturé : ce mouvement ne bouge plus.</p>}
            </li>
          );
        })}
      </ul>
    </div>
  );
}
