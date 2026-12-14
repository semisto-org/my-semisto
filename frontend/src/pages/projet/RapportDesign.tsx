import { type FormEvent, useEffect, useId, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { type Repartition, type RapportDesign as Donnees, useChampsDuDesign, useRapportDesign } from "../../api/projectDesignReporting";

// Le reporting d'un projet de DESIGN, d'après l'écran v1
// (reporting/_design_finances, ISC-1534/1535) : l'argent (offre acceptée,
// facturé, encaissé, contribution à Semisto, dépenses ventilées, ce que les
// prestations laissent à l'équipe, l'alerte de perte), puis le temps
// (facturable, hors forfait, Semos ; prévu à l'offre ; par heure ; par
// personne, par phase, par mois). Montants HT, arrondis à l'euro comme la v1.
//
// Deux gestes, pour qui a accès au projet comme en v1 : saisir le montant du
// devis, et cocher « Projet interne ». Les heures d'un projet de design se
// pointent dans Terranova (#1865) ; l'écran v1 ne le dit pas ici, la v2 non plus.

const carte = "rounded-2xl border border-encre/10 bg-white p-5";
const surtitre = "m-0 text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret";
const intertitre = "m-0 text-sm font-semibold uppercase tracking-[0.12em] text-texte-discret";
const lien = "font-semibold text-prune underline focus-visible:outline-2 focus-visible:outline-prune";
const focus = "focus-visible:outline-2 focus-visible:outline-prune";

// « 37 287 € » : sans centimes, comme `eur` de la v1 (le détail vit dans Administratif).
function eur(cents: number | null, signe = false): string {
  if (cents === null) return "–";
  const valeur = new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 0 }).format(Math.round(Math.abs(cents) / 100));
  const prefixe = cents < 0 ? "−" : signe && cents > 0 ? "+" : "";
  return `${prefixe}${valeur} €`;
}
const h = (heures: number) => `${new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 0 }).format(Math.round(heures))} h`;
const decimal = (n: number) => new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 1 }).format(n);
const pct = (part: number, tout: number) => Math.round((part / tout) * 100);
const largeur = (part: number, tout: number) => `${Math.min(100, Math.max(0, (part * 100) / Math.max(tout, 1e-9))).toFixed(1)}%`;
const enDate = (iso: string) => new Date(`${iso}T12:00:00Z`);
const dateLongueAnnee = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(enDate(iso));
const dateCourte = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(enDate(iso)).replace(".", "");
const mois = (aaaamm: string, long = false) =>
  new Intl.DateTimeFormat("fr-BE", long ? { month: "long", year: "numeric", timeZone: "UTC" } : { month: "short", timeZone: "UTC" })
    .format(enDate(`${aaaamm}-15`))
    .replace(".", "");

export function RapportDesign({ projetId }: { projetId: number }) {
  const requete = useRapportDesign(projetId);
  if (requete.isPending)
    return (
      <p role="status" className="m-0 text-texte-discret">
        Chargement du reporting du design…
      </p>
    );
  if (!requete.data)
    return (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de charger l'argent et le temps du projet.</p>
        <button
          type="button"
          onClick={() => void requete.refetch()}
          className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-[15px] font-bold text-white ${focus}`}
        >
          Réessayer
        </button>
      </div>
    );
  return (
    <>
      <Argent d={requete.data} />
      <Temps d={requete.data} />
    </>
  );
}

// ── L'argent ──────────────────────────────────────────────────────────────

function Argent({ d }: { d: Donnees }) {
  const a = d.argent;
  const base = Math.max(a.devis_cents ?? a.facture_cents, 1);
  return (
    <section aria-labelledby="design-argent" className="flex flex-col gap-3" data-testid="reporting-design-money">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <h2 id="design-argent" className={intertitre}>
          L'argent du projet
        </h2>
        <span className="flex-1" />
        <Interne d={d} />
      </div>

      {a.alerte && (
        <div
          role="note"
          data-testid="reporting-design-loss-alert"
          className={`flex items-start gap-3 rounded-2xl border px-4 py-3 text-sm ${a.alerte.niveau === "loss" ? "border-alerte/20 bg-tuile-rose text-ton-erreur" : "border-ton-attention/20 bg-tuile-ble text-ton-attention"}`}
        >
          <p className="m-0">
            <strong className="font-semibold">{a.alerte.niveau === "loss" ? "En perte" : "À surveiller"}</strong> ·{" "}
            {a.alerte.niveau === "loss"
              ? `Les dépenses ventilées dépassent l'offre : ${eur(a.alerte.depenses_cents)} pour ${eur(a.alerte.devis_cents)}, soit ${eur(Math.abs(a.alerte.devis_cents - a.alerte.depenses_cents))} de perte à ce stade.`
              : `Les dépenses ventilées atteignent déjà ${a.alerte.pourcentage} % de l'offre : ${eur(a.alerte.depenses_cents)} sur ${eur(a.alerte.devis_cents)}. Il reste ${eur(Math.abs(a.alerte.devis_cents - a.alerte.depenses_cents))} avant la perte.`}
          </p>
        </div>
      )}

      <div className="relative grid grid-cols-1 overflow-hidden rounded-2xl border border-encre/10 bg-white md:grid-cols-3">
        <Montant
          testid="reporting-design-quote"
          titre="Offre acceptée"
          valeur={a.devis_cents === null ? "–" : eur(a.devis_cents)}
          part={a.devis_cents !== null ? 100 : 0}
          barre="bg-data-prevu"
        >
          <OffreSousTitre d={d} />
          {d.projet.peut_ecrire && <SaisieDuDevis d={d} />}
        </Montant>
        <Montant
          testid="reporting-design-invoiced"
          titre="Facturé"
          valeur={a.recettes_rattachees ? eur(a.facture_cents) : "–"}
          part={a.devis_cents !== null ? (a.facture_cents * 100) / base : a.recettes_rattachees ? 100 : 0}
          barre="bg-data-recettes/60"
          bord
        >
          <p className="m-0 text-sm text-texte-discret">
            {a.recettes_rattachees
              ? `${a.nombre_recettes} ${a.nombre_recettes > 1 ? "recettes rattachées" : "recette rattachée"} au projet`
              : "Aucune recette rattachée au projet : les factures existent peut-être, sans lien vers lui."}
          </p>
          {a.recettes_rattachees && a.contribution_cents > 0 && a.contribution_taux !== null && (
            <p className="m-0 text-sm text-texte-discret" data-testid="reporting-design-contribution">
              {eur(a.prestations_cents)} de prestations + {eur(a.contribution_cents)} de contribution à Semisto ({decimal(a.contribution_taux)} %)
            </p>
          )}
        </Montant>
        <Montant
          testid="reporting-design-received"
          titre="Encaissé"
          valeur={a.recettes_rattachees ? eur(a.encaisse_cents) : "–"}
          part={(a.encaisse_cents * 100) / base}
          barre="bg-data-recettes"
          bord
        >
          {a.recettes_rattachees && <p className="m-0 text-sm text-texte-discret">Reste à encaisser : {eur(Math.max(a.facture_cents - a.encaisse_cents, 0))}</p>}
        </Montant>
      </div>

      <div className="grid grid-cols-1 gap-4 lg:grid-cols-5">
        <div className={`${carte} lg:col-span-3`} data-testid="reporting-design-expenses">
          <div className="flex flex-wrap items-baseline gap-x-3">
            <h3 className="m-0 text-base font-semibold text-encre">Dépenses ventilées sur le projet</h3>
            <span className="flex-1" />
            <span className="text-base font-semibold tabular-nums text-encre">{eur(a.depenses_cents)}</span>
          </div>
          {a.depenses.length > 0 ? (
            <ul className="m-0 mt-2 flex list-none flex-col divide-y divide-encre/7 p-0">
              {a.depenses.map((e) => (
                <li key={e.id} className="flex items-center gap-3 py-2 text-sm">
                  <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">
                    <span className="block text-encre">{e.nom ?? "–"}</span>
                    <span className="block text-xs text-texte-discret">{[e.fournisseur, e.date && dateCourte(e.date), e.note].filter(Boolean).join(" · ")}</span>
                  </span>
                  <span className="flex-none font-semibold tabular-nums text-encre">{eur(e.montant_cents)}</span>
                </li>
              ))}
            </ul>
          ) : (
            <p className="m-0 mt-2 text-sm text-texte-discret">Aucune dépense ventilée sur ce projet.</p>
          )}
        </div>
        <div className="flex flex-col gap-4 lg:col-span-2">
          {a.recettes_rattachees && (
            <div
              data-testid="reporting-design-brought"
              className={`flex flex-col gap-2 rounded-2xl border p-5 ${a.contribution_cents > 0 ? "border-ton-succes/20 bg-tuile-pousse" : "border-ton-attention/20 bg-tuile-ble"}`}
            >
              <h3 className={`m-0 text-xs font-bold uppercase tracking-[0.12em] ${a.contribution_cents > 0 ? "text-ton-succes" : "text-ton-attention"}`}>
                Ce que le projet apporte à Semisto
              </h3>
              {a.contribution_cents > 0 ? (
                <>
                  <span className="text-4xl font-semibold tabular-nums tracking-tight text-ton-succes">{eur(a.contribution_cents)}</span>
                  <p className="m-0 text-sm leading-relaxed text-encre-douce">
                    La contribution au fonctionnement de l'association ({a.contribution_taux !== null ? decimal(a.contribution_taux) : "–"} % des prestations),
                    en plus des prestations : rentable ou non, le projet l'a apportée.
                  </p>
                </>
              ) : (
                <p className="m-0 text-sm leading-relaxed text-ton-attention">Aucune contribution à Semisto saisie sur ces recettes.</p>
              )}
            </div>
          )}
          <div
            data-testid="reporting-design-margin"
            className={`flex flex-1 flex-col gap-2 rounded-2xl border p-5 ${a.marge_cents !== null ? "border-encre/10 bg-white" : "border-ton-attention/20 bg-tuile-ble"}`}
          >
            <h3 className={`m-0 text-xs font-bold uppercase tracking-[0.12em] ${a.marge_cents !== null ? "text-texte-discret" : "text-ton-attention"}`}>
              Ce que les prestations laissent à l'équipe
            </h3>
            {a.marge_cents !== null ? (
              <>
                <span className={`text-3xl font-semibold tabular-nums tracking-tight ${a.marge_cents < 0 ? "text-ton-erreur" : "text-encre"}`}>
                  {eur(a.marge_cents, a.marge_cents < 0)}
                </span>
                <p className="m-0 text-sm leading-relaxed text-encre-douce">
                  {a.devis_cents !== null ? "Prestations de l'offre" : "Prestations facturées"} ({eur(a.marge_base_cents)}) moins {eur(a.depenses_cents)} de
                  dépenses : ce qui rémunère le temps de l'équipe.
                </p>
              </>
            ) : (
              <p className="m-0 text-sm leading-relaxed text-ton-attention">
                Sans devis accepté ni recette rattachée, on ne peut pas dire ce que le projet laisse. Ce n'est pas une perte : c'est un lien qui manque.
              </p>
            )}
          </div>
        </div>
      </div>
    </section>
  );
}

function Montant({
  testid,
  titre,
  valeur,
  part,
  barre,
  bord = false,
  children,
}: {
  testid: string;
  titre: string;
  valeur: string;
  part: number;
  barre: string;
  bord?: boolean;
  children?: React.ReactNode;
}) {
  return (
    <div className={`flex min-w-0 flex-col gap-2 p-5 ${bord ? "border-t border-encre/7 md:border-l md:border-t-0" : ""}`} data-testid={testid}>
      <h3 className={surtitre}>{titre}</h3>
      <span className="text-3xl font-semibold tabular-nums tracking-tight text-encre [overflow-wrap:anywhere]">{valeur}</span>
      <div className="h-2 rounded-full bg-tuile-lavande" aria-hidden="true">
        <div className={`h-2 rounded-full ${barre}`} style={{ width: largeur(part, 100) }} />
      </div>
      {children}
    </div>
  );
}

function OffreSousTitre({ d }: { d: Donnees }) {
  const o = d.argent.offre;
  if (!o) return <p className="m-0 text-sm text-texte-discret">Aucune offre acceptée, ni dans le Designer ni dans My Semisto</p>;
  const date = o.acceptee_le ? dateLongueAnnee(o.acceptee_le) : "–";
  if (o.source === "manual") return <p className="m-0 text-sm text-texte-discret">Montant du devis saisi à la main</p>;
  if (o.source === "designer")
    return (
      <p className="m-0 text-sm text-texte-discret">
        Offre {o.version} du Designer, acceptée le {date}
        {o.url && (
          <>
            {" · "}
            <a href={o.url} target="_blank" rel="noopener" className={lien} data-testid="reporting-design-offer-link">
              Ouvrir l'offre
              <span className="sr-only"> (nouvel onglet)</span>
            </a>
          </>
        )}
      </p>
    );
  return (
    <p className="m-0 text-sm text-texte-discret">
      Devis My Semisto, version {o.version}, accepté le {date}
    </p>
  );
}

// « Saisir le montant du devis » : le montant saisi prime sur l'offre lue dans
// le Designer ; vide, il y revient (2026-10-24).
function SaisieDuDevis({ d }: { d: Donnees }) {
  const id = useId();
  const champ = useRef<HTMLInputElement>(null);
  const boite = useRef<HTMLDetailsElement>(null);
  const resume = useRef<HTMLElement>(null);
  const ecrire = useChampsDuDesign(d.projet);
  const initial =
    d.projet.devis_saisi_cents === null ? "" : new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 2 }).format(d.projet.devis_saisi_cents / 100);
  const [valeur, setValeur] = useState(initial);
  const [erreur, setErreur] = useState<{ texte: string; n: number } | null>(null);
  const [fait, setFait] = useState("");
  // Après l'enregistrement, le <details> (non contrôlé : un clic natif ne
  // court jamais contre un rendu) se referme, et le focus, qui était sur
  // « Enregistrer », revient au <summary> une fois le rendu fait, jamais au <body>.
  const [refermeTour, setRefermeTour] = useState(0);
  useEffect(() => {
    if (refermeTour === 0 || !boite.current) return;
    boite.current.open = false;
    resume.current?.focus();
  }, [refermeTour]);
  // Une erreur (nouvelle à chaque refus) rend le focus au champ APRÈS le rendu :
  // il porte alors aria-invalid et son message, que le lecteur d'écran annonce.
  useEffect(() => {
    if (erreur) champ.current?.focus();
  }, [erreur]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ecrire.isPending) return;
    setFait("");
    ecrire.mutate(
      { design_quote_euros: valeur },
      {
        onSuccess: () => {
          setErreur(null);
          setRefermeTour((n) => n + 1);
          setFait(valeur.trim() ? "Montant du devis enregistré." : "Montant effacé : l'offre du Designer reprend la main.");
        },
        onError: (err) => {
          setErreur((x) => ({
            texte:
              err instanceof ApiError && err.status === 422
                ? "Ce montant ne se lit pas : un nombre jusqu'à 20 millions, par exemple 4 250 ou 4250,50."
                : "Le montant n'a pas pu être enregistré. Réessaie dans un instant.",
            n: (x?.n ?? 0) + 1,
          }));
        },
      },
    );
  };

  return (
    <>
      <details ref={boite} className="text-sm" data-testid="reporting-design-quote-edit">
        <summary ref={resume} className={`inline-flex min-h-11 cursor-pointer items-center font-semibold text-ton-succes hover:underline ${focus}`}>
          {d.projet.devis_saisi_cents !== null ? "Modifier le montant" : "Saisir le montant du devis"}
        </summary>
        <form onSubmit={envoyer} noValidate className="mt-2 flex flex-col gap-2" data-testid="reporting-design-quote-form">
          <div className="flex flex-wrap items-center gap-2">
            <label htmlFor={`${id}-devis`} className="sr-only">
              Montant du devis, en euros HT
            </label>
            <input
              ref={champ}
              id={`${id}-devis`}
              value={valeur}
              onChange={(e) => {
                setValeur(e.target.value);
                setErreur(null);
              }}
              inputMode="decimal"
              autoComplete="off"
              placeholder="ex. 4 250"
              aria-invalid={erreur ? true : undefined}
              aria-describedby={`${id}-aide${erreur ? ` ${id}-erreur` : ""}`}
              className={`min-h-11 w-32 rounded-lg border border-filet-champ px-3 text-right tabular-nums ${focus}`}
            />
            <span className="text-texte-discret" aria-hidden="true">
              € HT
            </span>
            <button
              type="submit"
              aria-disabled={ecrire.isPending || undefined}
              className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 font-bold text-white hover:bg-encre-douce ${focus}`}
            >
              Enregistrer
            </button>
          </div>
          {erreur && (
            <p key={erreur.n} id={`${id}-erreur`} role="alert" className="m-0 font-bold text-alerte">
              {erreur.texte}
            </p>
          )}
          <p id={`${id}-aide`} className="m-0 text-xs text-texte-discret">
            Le montant saisi ici prime sur l'offre lue dans le Designer. Vide le champ pour y revenir.
          </p>
        </form>
      </details>
      <p role="status" className="sr-only">
        {fait}
      </p>
    </>
  );
}

// « Projet interne, sans client facturé » : il sort des chiffres clients du
// Reporting Design Labs (2026-10-28). Qui n'a pas accès au projet voit le badge.
function Interne({ d }: { d: Donnees }) {
  const ecrire = useChampsDuDesign(d.projet);
  const [erreur, setErreur] = useState(false);
  if (!d.projet.peut_ecrire)
    return d.projet.interne ? (
      <span className="rounded-full bg-tuile-lavande px-3 py-1 text-xs font-semibold text-encre-douce" data-testid="reporting-design-internal-badge">
        Projet interne
      </span>
    ) : null;
  const enCours = ecrire.isPending && ecrire.variables && "design_kind" in ecrire.variables ? ecrire.variables.design_kind : null;
  const coche = enCours ? enCours === "interne" : d.projet.interne;
  return (
    <div className="flex flex-col items-end gap-1">
      <label className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-sm text-encre-douce">
        <input
          type="checkbox"
          checked={Boolean(coche)}
          aria-describedby="design-interne-aide"
          onChange={(e) => {
            setErreur(false);
            ecrire.mutate({ design_kind: e.target.checked ? "interne" : "client" }, { onError: () => setErreur(true) });
          }}
          className={`h-5 w-5 rounded border-filet-champ text-ton-succes ${focus}`}
          data-testid="reporting-design-internal-toggle"
        />
        Projet interne, sans client facturé
      </label>
      <span id="design-interne-aide" className="sr-only">
        Il sort des chiffres clients du Reporting Design Labs et y a sa propre section.
      </span>
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          Le changement n'a pas pu être enregistré. Réessaie dans un instant.
        </p>
      )}
    </div>
  );
}

// ── Le temps ──────────────────────────────────────────────────────────────

const TONS = { facturable: "bg-data-recettes text-white", hors_forfait: "bg-data-prevu text-encre", semos: "bg-data-depenses text-encre" } as const;

function Temps({ d }: { d: Donnees }) {
  const t = d.temps;
  const s = t.heures;
  const offre = d.argent.offre;
  const prevu = offre && (offre.heures_max ?? 0) > 0 ? offre : null;
  return (
    <section aria-labelledby="design-temps" className="flex flex-col gap-3" data-testid="reporting-design-time">
      <h2 id="design-temps" className={intertitre}>
        Le temps du projet
      </h2>

      {prevu && (
        <div className={carte} data-testid="reporting-design-planned">
          <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
            <h3 className={surtitre}>Prévu à l'offre {prevu.version}</h3>
            <span className="flex-1" />
            <span className="text-2xl font-semibold tabular-nums text-encre">
              {Math.round(prevu.heures_min ?? 0) === Math.round(prevu.heures_max ?? 0)
                ? h(prevu.heures_max ?? 0)
                : `${h(prevu.heures_min ?? 0)} à ${h(prevu.heures_max ?? 0)}`}
            </span>
          </div>
          <div className="relative mt-3 h-2.5 rounded-full bg-tuile-lavande" aria-hidden="true">
            {(() => {
              const max = Math.max(prevu.heures_max ?? 0, s.total);
              return (
                <>
                  <div
                    className={`absolute inset-y-0 left-0 rounded-full ${(t.part_prevue ?? 0) > 100 ? "bg-ton-attention" : "bg-data-recettes"}`}
                    style={{ width: largeur(s.total, max) }}
                  />
                  <div className="absolute -top-1 h-[18px] w-0.5 bg-loam-900" style={{ left: largeur(prevu.heures_max ?? 0, max) }} />
                </>
              );
            })()}
          </div>
          <p className="m-0 mt-2 text-sm text-texte-discret">
            {t.part_prevue !== null
              ? `${h(s.total)} passées, Semos compris : ${t.part_prevue} % du maximum prévu (trait).`
              : "Aucune heure passée pour l'instant."}
          </p>
        </div>
      )}

      <div className={`${carte} sm:p-6`}>
        {s.total > 0 ? (
          <>
            <div
              className="flex h-11 gap-0.5 overflow-hidden rounded-lg"
              role="img"
              aria-label={`${h(s.facturable)} facturables, ${h(s.hors_forfait)} hors forfait, ${h(s.semos)} en Semos`}
            >
              {(["facturable", "hors_forfait", "semos"] as const)
                .filter((k) => s[k] > 0)
                .map((k) => (
                  <div
                    key={k}
                    className={`flex min-w-0 items-center overflow-hidden whitespace-nowrap px-3 text-sm font-bold ${TONS[k]}`}
                    style={{ flex: `${s[k]} 1 0%` }}
                  >
                    {h(s[k])}
                    <span className="hidden sm:inline"> · {pct(s[k], s.total)} %</span>
                  </div>
                ))}
            </div>
            <ul className="m-0 mt-3 flex list-none flex-wrap gap-x-5 gap-y-1.5 p-0 text-sm text-encre-douce" aria-hidden="true">
              <Legende ton="bg-data-recettes">Facturable, prévu au devis</Legende>
              <Legende ton="bg-data-prevu">Facturable, hors forfait</Legende>
              <Legende ton="bg-data-depenses">Semos : donné au projet</Legende>
            </ul>

            <div className="mt-5 grid grid-cols-1 gap-5 border-t border-encre/7 pt-5 md:grid-cols-3">
              <div data-testid="reporting-design-per-hour">
                <h3 className={surtitre}>Chaque heure a rapporté</h3>
                {t.par_heure_cents !== null ? (
                  <>
                    <span className="mt-1 block text-2xl font-semibold tabular-nums text-encre">{eur(t.par_heure_cents)}/h</span>
                    {t.taux_reference_cents !== null ? (
                      <>
                        {(() => {
                          const max = Math.max(t.taux_reference_cents * 1.25, t.par_heure_cents);
                          return (
                            <div className="relative mt-2 h-2.5 rounded-full bg-tuile-lavande" aria-hidden="true">
                              <div
                                className="absolute inset-y-0 left-0 rounded-full bg-brand-400"
                                style={{ width: largeur(Math.max(t.par_heure_cents, 0), max) }}
                              />
                              <div className="absolute -top-1 h-[18px] w-0.5 bg-brand-900" style={{ left: largeur(t.taux_reference_cents, max) }} />
                            </div>
                          );
                        })()}
                        <span className="mt-1.5 block text-sm text-texte-discret">Repère du Design Lab : {eur(t.taux_reference_cents)}/h (trait).</span>
                      </>
                    ) : (
                      <span className="mt-1 block text-sm text-texte-discret">Aucun taux de référence fixé pour le Design Lab.</span>
                    )}
                  </>
                ) : (
                  <span className="mt-1 block text-sm text-texte-discret">Pas calculable sans devis accepté ni recette rattachée.</span>
                )}
              </div>
              <div data-testid="reporting-design-beyond">
                <h3 className={surtitre}>Heures hors forfait</h3>
                <span className="mt-1 block text-2xl font-semibold tabular-nums text-encre">{h(s.hors_forfait)}</span>
                <span className="mt-1 block text-sm leading-snug text-texte-discret">
                  {t.valeur_hors_forfait_cents !== null
                    ? `${eur(t.valeur_hors_forfait_cents)} au taux de référence, si elles sont facturées.`
                    : "Sans taux de référence fixé, elles ne sont pas valorisées."}
                </span>
              </div>
              <div data-testid="reporting-design-semos">
                <h3 className={surtitre}>Part en Semos</h3>
                <span className="mt-1 block text-2xl font-semibold tabular-nums text-encre">{pct(s.semos, s.total)} %</span>
                <span className="mt-1 block text-sm leading-snug text-texte-discret">{h(s.semos)} données au projet</span>
              </div>
            </div>
          </>
        ) : (
          <p className="m-0 text-sm text-texte-discret">Aucune heure déclarée sur ce projet.</p>
        )}
      </div>

      {s.total > 0 && (
        <>
          <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
            <Ventilation titre="Par personne" testid="reporting-design-by_person" lignes={t.par_personne} sans="Personne inconnue" />
            <Ventilation titre="Par phase" testid="reporting-design-by_phase" lignes={t.par_phase} sans="Sans phase" />
          </div>
          <ParMois lignes={t.par_mois} />
        </>
      )}
    </section>
  );
}

function Legende({ ton, children }: { ton: string; children: React.ReactNode }) {
  return (
    <li className="inline-flex items-center gap-1.5">
      <span className={`h-2.5 w-2.5 rounded-sm ${ton}`} />
      {children}
    </li>
  );
}

function Ventilation({ titre, testid, lignes, sans }: { titre: string; testid: string; lignes: Repartition[]; sans: string }) {
  const max = Math.max(...lignes.map((l) => l.total), 1);
  return (
    <div className={carte} data-testid={testid}>
      <h3 className="m-0 text-base font-semibold text-encre">{titre}</h3>
      <ul className="m-0 mt-3 flex list-none flex-col gap-3 p-0">
        {lignes.map((l, i) => (
          <li key={`${l.label ?? ""}-${i}`}>
            <div className="flex flex-wrap items-baseline gap-x-2 text-sm">
              <span className="font-semibold text-encre [overflow-wrap:anywhere]">{l.label || sans}</span>
              <span className="flex-1" />
              <span className="text-texte-discret">
                {h(l.total)} · {h(l.facturable + l.hors_forfait)} fact. · {h(l.semos)} Semos
              </span>
            </div>
            <div className="mt-1 flex h-2 overflow-hidden rounded-full bg-tuile-lavande" style={{ width: largeur(l.total, max) }} aria-hidden="true">
              <div className="bg-data-recettes" style={{ width: largeur(l.facturable, l.total) }} />
              <div className="bg-data-prevu" style={{ width: largeur(l.hors_forfait, l.total) }} />
              <div className="bg-data-depenses" style={{ width: largeur(l.semos, l.total) }} />
            </div>
          </li>
        ))}
      </ul>
    </div>
  );
}

// « Mois par mois » : les barres de la v1, et la même chose en tableau pour
// qui ne voit pas le graphique.
function ParMois({ lignes }: { lignes: Repartition[] }) {
  const max = Math.max(...lignes.map((l) => l.total), 1);
  const hauteur = (v: number) => `${Math.round((v / max) * 120)}px`;
  return (
    <div className={carte} data-testid="reporting-design-by-month">
      <h3 className="m-0 text-base font-semibold text-encre">Mois par mois</h3>
      <div className="-mx-5 overflow-x-auto px-5" aria-hidden="true">
        <div className="mt-4 flex h-40 items-end gap-3 border-b border-encre/10" style={{ minWidth: `${lignes.length * 44}px` }}>
          {lignes.map((m) => (
            <div key={m.label} className="flex h-full flex-1 flex-col items-center justify-end gap-1" title={`${mois(m.label ?? "", true)} : ${h(m.total)}`}>
              <span className="text-xs font-semibold tabular-nums text-encre-douce">{Math.round(m.total)}</span>
              <div className="flex w-full max-w-12 flex-col overflow-hidden rounded-t">
                <div className="bg-data-depenses" style={{ height: hauteur(m.semos) }} />
                <div className="bg-data-prevu" style={{ height: hauteur(m.hors_forfait) }} />
                <div className="bg-data-recettes" style={{ height: hauteur(m.facturable) }} />
              </div>
            </div>
          ))}
        </div>
        <div className="mt-1.5 flex gap-3" style={{ minWidth: `${lignes.length * 44}px` }}>
          {lignes.map((m) => (
            <span key={m.label} className="flex-1 text-center text-xs text-texte-discret">
              {mois(m.label ?? "")}
            </span>
          ))}
        </div>
      </div>
      {/* sr-only sur un div : une table garde sa largeur propre malgré width: 1px et déborderait à 320 px. */}
      <div className="sr-only">
        <table>
          <caption>Heures par mois</caption>
          <thead>
            <tr>
              <th scope="col">Mois</th>
              <th scope="col">Total</th>
              <th scope="col">Facturables</th>
              <th scope="col">Hors forfait</th>
              <th scope="col">Semos</th>
            </tr>
          </thead>
          <tbody>
            {lignes.map((m) => (
              <tr key={m.label}>
                <th scope="row">{mois(m.label ?? "", true)}</th>
                <td>{h(m.total)}</td>
                <td>{h(m.facturable)}</td>
                <td>{h(m.hors_forfait)}</td>
                <td>{h(m.semos)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
