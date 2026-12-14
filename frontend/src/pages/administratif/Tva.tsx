import { useEffect, useId, useRef, useState, type FormEvent, type KeyboardEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { lireMontantPositif } from "../../lib/montantSaisi";
import { euros, type Colonnes } from "../../api/administratif";
import {
  ajouterRegularisation,
  corrigerPiece,
  inscrireDepot,
  noterPaiementDepot,
  requeteTva,
  retirerDepot,
  retirerRegularisation,
  useTva,
  type Choix,
  type Grille,
  type Piece,
  type PieceDepense,
  type PieceRecette,
  type Tva as DonneesTva,
} from "../../api/administratifTva";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "../../ui/Tiroir";
import { Empty } from "../../ui/Empty";

// v2 (A14) : la TVA du trimestre d'Administratif (v1 `administratio/tva#show`).
// Le trimestre de la structure déclarante : la synthèse, la complétude, les
// pièces du trimestre corrigées en ligne (le tableau d'Administratif, chaque
// cellule qui pèse sur la déclaration), les grilles et les régularisations
// 61 et 62, la ventilation par taux et le dépôt. Les montants viennent tous de
// l'API (`VatReturn`, au cent de la v1) : l'écran n'en calcule aucun, sauf les
// totaux du pied du tableau. Le fichier Intervat est un fichier rendu par Rails ;
// l'inscription du dépôt, le paiement, son retrait et les régularisations se font
// dans la page (API `vat-declarations`, `vat-adjustments`). La page v1
// `administratio/tva#show` mène ici (`RedirectionReact`).

const lien = `font-bold text-[var(--color-pole-heroes)] underline ${focus}`;
const titreSection = "m-0 text-lg font-black text-encre";

const versDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
const jour = (iso: string | null | undefined) =>
  iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(versDate(iso)) : null;
const jourLong = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(versDate(iso));

function avec(params: URLSearchParams, changements: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  for (const [cle, valeur] of Object.entries(changements)) {
    if (valeur === null || valeur === "") p.delete(cle);
    else p.set(cle, valeur);
  }
  const q = p.toString();
  return `/administratif/tva${q ? `?${q}` : ""}`;
}

const clePiece = (p: Piece) => `${p.sorte === "depense" ? "depense" : "recette"}-${p.id}`;

// ── La correction d'un champ, partagée par les cellules et le tiroir ────────

type Erreur = { cle: string; champ: string; piece: string; message: string };

type Contexte = {
  options: DonneesTva["options"];
  enregistrer: (piece: Piece, champ: string, valeur: string | string[]) => Promise<boolean>;
  erreur: Erreur | null;
};

const LIBELLES_CHAMPS: Record<string, string> = {
  invoice_date: "Date",
  date: "Date",
  vat_number: "N° TVA",
  vat_rate: "Taux TVA",
  billing_zone: "Zone",
  supply_nature: "Nature",
  eu_vat_rate: "Autoliquidation",
  expense_type: "Type",
  category: "Catégorie",
  pole_ids: "Pôles",
  pole_id: "Pôle",
  legal_rubric: "Rubrique",
  status: "Statut",
};
const libelleChamp = (piece: Piece, champ: string) =>
  champ === "contrepartie" ? (piece.sorte === "depense" ? "Fournisseur" : "Client") : (LIBELLES_CHAMPS[champ] ?? champ);

export function Tva() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const client = useQueryClient();
  const lentille = useLentilleAdministratif();
  const requete = useTva(params, lentille === true);
  const chemin = requeteTva(params);
  const [annonce, setAnnonce] = useState("");
  const [erreur, setErreur] = useState<Erreur | null>(null);
  // Les pièces que la dernière correction a rendues : une pièce corrigée qui
  // quitte le filtre « À corriger » reste ouverte dans le tiroir.
  const [retenues, setRetenues] = useState<Record<string, Piece>>({});
  const ouverte = params.get("piece");

  const enregistrer = async (piece: Piece, champ: string, valeur: string | string[]) => {
    setAnnonce("Enregistrement…");
    setErreur(null);
    try {
      const r = await corrigerPiece(chemin, piece, champ, valeur);
      client.setQueryData<DonneesTva>(["administratif", "tva", chemin], (d) => (d ? { ...d, ...r.tva } : d));
      setRetenues((m) => ({ ...m, [clePiece(r.piece)]: r.piece }));
      void client.invalidateQueries({ queryKey: ["administratif", "accueil"] });
      void client.invalidateQueries({ queryKey: ["administratif", "depenses"] });
      setAnnonce(r.message);
      return true;
    } catch (e) {
      const corps = e instanceof ApiError ? (e.details.error as { message?: string } | undefined) : undefined;
      const message = corps?.message ?? "La correction n'a pas pu être enregistrée. Réessaie.";
      setErreur({ cle: `${clePiece(piece)}-${champ}`, champ: libelleChamp(piece, champ), piece: piece.libelle || "Sans libellé", message });
      setAnnonce("");
      return false;
    }
  };

  return (
    <CadreAdministratif
      titre="TVA"
      ecran="tva"
      lentille={lentille}
      requete={requete}
      structureRequise
      sousTitre={(t) => {
        const structure = t.filtres.structures.find((s) => s.id === t.filtres.structure_id);
        return [t.filtres.trimestre.libelle, structure?.nom, `à déposer au plus tard le ${jour(t.filtres.trimestre.echeance)}`].filter(Boolean).join(" · ");
      }}
    >
      {(t) => {
        const ctx: Contexte = { options: t.options, enregistrer, erreur };
        const piece = ouverte ? (t.pieces.lignes.find((p) => clePiece(p) === ouverte) ?? retenues[ouverte] ?? null) : null;
        return (
          <div className="flex min-w-0 flex-col gap-8" aria-busy={requete.isPlaceholderData || undefined}>
            <p role="status" className="sr-only">
              {requete.isPlaceholderData ? "Mise à jour de la page…" : annonce}
            </p>
            <Trimestres tva={t} />
            {t.verrou && (
              <p className="m-0 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre" data-testid="verrou">
                <strong>Exercice {t.verrou.exercice} clôturé.</strong> {t.verrou.message}
              </p>
            )}
            {t.franchise && (
              <div className="rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre" data-testid="franchise">
                <p className="m-0 font-bold">{t.franchise.titre}</p>
                <p className="m-0 mt-1 text-encre-douce">{t.franchise.aide}</p>
              </div>
            )}
            <Synthese tva={t} />
            <Completude tva={t} />
            <Pieces tva={t} ctx={ctx} />
            {t.grilles && <Grilles tva={t} />}
            <Ventilation tva={t} />
            {t.depot && <Depot tva={t} />}
            <nav aria-label="Listes du trimestre" className="flex flex-wrap gap-2">
              <Lien url={t.liens.depenses} className={`${bouton} border border-encre/10 bg-white text-encre`}>
                Dépenses du trimestre
              </Lien>
              <Lien url={t.liens.recettes} className={`${bouton} border border-encre/10 bg-white text-encre`}>
                Recettes du trimestre
              </Lien>
              <Lien url={t.liens.listing} className={`${bouton} border border-encre/10 bg-white text-encre`}>
                Listing clients annuel
              </Lien>
            </nav>
            {ouverte && (
              <TiroirPiece piece={piece} ctx={ctx} onFermer={() => naviguer(avec(params, { piece: null }), { replace: true })} />
            )}
          </div>
        );
      }}
    </CadreAdministratif>
  );
}

// ── Les trimestres de l'exercice ─────────────────────────────────────────────

function Trimestres({ tva }: { tva: DonneesTva }) {
  const [params] = useSearchParams();
  const f = tva.filtres;
  return (
    <nav aria-label="Trimestre" className="-mx-1 overflow-x-auto px-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {f.trimestres.map((q) => {
          const courant = q.cle === f.trimestre.cle;
          return (
            <li key={q.cle} className="flex-none">
              <Link
                to={avec(params, { quarter: q.cle, piece: null })}
                aria-current={courant ? "page" : undefined}
                className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-4 text-[15px] no-underline ${focus} ${
                  courant ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {q.libelle}
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

// ── Synthèse et complétude ───────────────────────────────────────────────────

function Synthese({ tva }: { tva: DonneesTva }) {
  const s = tva.synthese;
  const kpi = "flex min-w-0 flex-col gap-1 p-4";
  const etiquette = "text-xs font-bold text-texte-discret";
  return (
    <section aria-labelledby="tva-synthese" className="flex flex-col gap-3">
      <h2 id="tva-synthese" className="sr-only">
        Synthèse du trimestre
      </h2>
      <dl className="m-0 grid gap-3 sm:grid-cols-2 xl:grid-cols-4" data-testid="synthese">
        <div className={`${carte} ${kpi}`}>
          <dt className={etiquette}>Recettes HT</dt>
          <dd className="m-0 text-2xl font-black tabular-nums text-encre">{euros(s.recettes_ht)}</dd>
          <dd className="m-0 text-xs tabular-nums text-texte-discret">{euros(s.recettes_ttc)} TTC</dd>
        </div>
        <div className={`${carte} ${kpi}`}>
          <dt className={etiquette}>Dépenses HT</dt>
          <dd className="m-0 text-2xl font-black tabular-nums text-encre">{euros(s.depenses_ht)}</dd>
          <dd className="m-0 text-xs tabular-nums text-texte-discret">{euros(s.depenses_ttc)} TTC</dd>
        </div>
        <div className={`${carte} ${kpi}`}>
          <dt className={etiquette}>Résultat HT</dt>
          <dd className={`m-0 text-2xl font-black tabular-nums ${s.resultat_ht < 0 ? "text-ton-erreur" : "text-encre"}`}>{euros(s.resultat_ht)}</dd>
          <dd className="m-0 text-xs text-texte-discret">Recettes moins dépenses</dd>
        </div>
        <div className={`${kpi} rounded-[22px] border ${s.sens === "a_payer" ? "border-ton-attention/20 bg-tuile-ble" : "border-ton-succes/20 bg-tuile-pousse"}`} data-testid="solde">
          <dt className="text-xs font-bold text-encre-douce">{s.solde_libelle}</dt>
          <dd className="m-0 text-2xl font-black tabular-nums text-encre">{euros(Math.abs(s.solde))}</dd>
          <dd className="m-0 text-xs text-encre-douce">Grilles 54 + 55 + 56 moins 59</dd>
        </div>
      </dl>
    </section>
  );
}

function Completude({ tva }: { tva: DonneesTva }) {
  const c = tva.completude;
  return (
    <section aria-labelledby="tva-completude" className="flex flex-col gap-3">
      <h2 id="tva-completude" className={titreSection}>
        Complétude de la déclaration
      </h2>
      {c.prete ? (
        <p className="m-0 rounded-xl border border-ton-succes/20 bg-tuile-pousse px-4 py-3 text-sm font-bold text-ton-succes" data-testid="prete">
          {c.message}
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="controles">
          {c.controles.map((k) => (
            <li key={k.cle}>
              <details className={`${carte} group`}>
                <summary className={`flex min-h-11 cursor-pointer list-none items-center gap-3 rounded-[22px] px-4 py-2 text-[15px] font-bold text-encre ${focus}`}>
                  <span className="inline-flex h-6 min-w-6 flex-none items-center justify-center rounded-full bg-tuile-ble px-1.5 text-xs tabular-nums text-ton-attention">{k.nombre}</span>
                  <span className="min-w-0 flex-1">{k.libelle}</span>
                  <span aria-hidden="true" className="flex-none text-texte-discret transition group-open:rotate-90">
                    ›
                  </span>
                </summary>
                <ul className="m-0 list-none divide-y divide-encre/7 border-t border-encre/7 px-4 py-1 text-sm">
                  {k.elements.map((e) => (
                    <li key={`${e.sorte}-${e.id}`} className="flex items-center justify-between gap-3">
                      <Lien url={e.url} className={`flex min-h-11 min-w-0 flex-1 flex-col justify-center py-1 no-underline ${focus}`}>
                        <span className="truncate font-bold text-[var(--color-pole-heroes)] underline">{e.libelle}</span>
                        {e.sorte === "mouvement" && (
                          <span className="truncate text-xs text-texte-discret">{[jour(e.date), e.compte, e.memo].filter(Boolean).join(" · ")}</span>
                        )}
                      </Lien>
                      <span className="flex-none tabular-nums text-encre-douce">{euros(e.montant)}</span>
                    </li>
                  ))}
                  {k.autres > 0 && <li className="py-2 text-xs text-texte-discret">Et {k.autres} autres.</li>}
                </ul>
              </details>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

// ── Les pièces du trimestre ──────────────────────────────────────────────────

function Pieces({ tva, ctx }: { tva: DonneesTva; ctx: Contexte }) {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const client = useQueryClient();
  const p = tva.pieces;
  const ouverte = params.get("piece");
  const chemin = requeteTva(params);
  const poserColonnes = (c: Colonnes) =>
    client.setQueryData<DonneesTva>(["administratif", "tva", chemin], (d) => (d ? { ...d, pieces: { ...d.pieces, colonnes: c } } : d));
  const totaux = p.lignes.reduce((t, l) => ({ ht: t.ht + l.ht, tva: t.tva + l.tva, ttc: t.ttc + l.ttc }), { ht: 0, tva: 0, ttc: 0 });
  const onglet = p.onglets.find((o) => o.cle === p.onglet);

  return (
    <section aria-labelledby="tva-pieces" className="flex min-w-0 flex-col gap-3" data-testid="pieces">
      <h2 id="tva-pieces" tabIndex={-1} className={`${titreSection} focus:outline-none`}>
        Pièces du trimestre
      </h2>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <nav aria-label="Sorte de pièces" className="-mx-1 overflow-x-auto px-1">
          <ul className="m-0 flex list-none gap-1 p-0">
            {p.onglets.map((o) => {
              const courant = o.cle === p.onglet;
              return (
                <li key={o.cle} className="flex-none">
                  <Link
                    to={avec(params, { onglet: o.cle === "depenses" ? null : o.cle, piece: null })}
                    aria-current={courant ? "page" : undefined}
                    className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                      courant ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                    }`}
                  >
                    {o.libelle}
                    <span className={`text-xs tabular-nums ${courant ? "text-white/80" : "text-texte-discret"}`}>{o.nombre}</span>
                    {o.a_corriger > 0 && (
                      <span className={`rounded-full px-1.5 text-xs font-bold ${courant ? "bg-white/20 text-white" : "bg-tuile-rose text-ton-erreur"}`}>
                        {o.a_corriger} à corriger
                      </span>
                    )}
                  </Link>
                </li>
              );
            })}
          </ul>
        </nav>
        <Link
          to={avec(params, { a_corriger: p.a_corriger ? null : "1", piece: null })}
          aria-current={p.a_corriger ? "true" : undefined}
          className={`${bouton} border ${p.a_corriger ? "border-alerte/40 bg-tuile-rose text-ton-erreur" : "border-encre/10 bg-white text-encre"}`}
        >
          À corriger seulement
        </Link>
      </div>
      {ctx.erreur && (
        <p role="alert" className="m-0 rounded-xl border border-alerte/30 bg-tuile-rose px-4 py-3 text-sm text-ton-erreur" data-testid="erreur">
          <strong>
            {ctx.erreur.piece}, {ctx.erreur.champ} :
          </strong>{" "}
          {ctx.erreur.message}
        </p>
      )}
      {p.lignes.length === 0 ? (
        <p className={`${carte} m-0 p-6 text-encre-douce`} data-testid="pieces-vide">
          {p.vide}
        </p>
      ) : (
        <Tableau<Piece>
          legende={`Pièces du trimestre : ${onglet?.libelle ?? ""}`}
          colonnes={p.colonnes}
          definitions={definitions(ctx, params)}
          lignes={p.lignes}
          cle={(l) => l.id}
          courante={ouverte && p.lignes.some((l) => clePiece(l) === ouverte) ? Number(ouverte.split("-")[1]) : null}
          piedLibelle={`Total des pièces affichées (${p.lignes.length.toLocaleString("fr-BE")})`}
          onColonnes={poserColonnes}
          onOuvrir={(l) => naviguer(avec(params, { piece: clePiece(l) }))}
        />
      )}
      {/* Les listes que proposent les champs texte (une fois pour la page). */}
      <datalist id="tva-contacts">
        {tva.options.contacts.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
      <datalist id="tva-categories-depense">
        {tva.options.categories_depense.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
      <datalist id="tva-categories-recette">
        {tva.options.categories_recette.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
    </section>
  );

  function definitions(ctx: Contexte, params: URLSearchParams): Record<string, DefinitionColonne<Piece>> {
    const cellule = (champ: string) => (l: Piece) => <Cellule piece={l} champ={champ} ctx={ctx} />;
    return {
      repere: { rendu: (l) => <Repere piece={l} /> },
      date: { rendu: (l) => <Cellule piece={l} champ={l.sorte === "depense" ? "invoice_date" : "date"} ctx={ctx} /> },
      name: {
        rendu: (l) => (
          <Link
            to={avec(params, { piece: clePiece(l) })}
            data-ouvre-tiroir=""
            className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-[var(--color-pole-heroes)] ${focus}`}
          >
            {l.libelle || "Sans libellé"}
          </Link>
        ),
      },
      contrepartie: { rendu: cellule("contrepartie") },
      vat_number: { rendu: cellule("vat_number") },
      vat_rate: { rendu: cellule("vat_rate") },
      billing_zone: { rendu: cellule("billing_zone") },
      supply_nature: { rendu: cellule("supply_nature") },
      eu_vat_rate: { rendu: cellule("eu_vat_rate") },
      expense_type: { rendu: cellule("expense_type") },
      category: { rendu: cellule("category") },
      poles: { rendu: cellule("pole_ids") },
      legal_rubric: { rendu: cellule("legal_rubric") },
      pole: { rendu: cellule("pole_id") },
      status: { rendu: cellule("status") },
      piece: { rendu: (l) => <Justificatif piece={l} /> },
      ht: { droite: true, rendu: (l) => euros(l.ht), total: euros(totaux.ht) },
      tva: {
        droite: true,
        rendu: (l) => (
          <span className="inline-flex flex-col items-end leading-tight">
            <span>{euros(l.tva)}</span>
            {l.sorte === "depense" && l.tva_autoliquidee !== 0 && <span className="text-xs text-texte-discret">+ {euros(l.tva_autoliquidee)} autoliq.</span>}
          </span>
        ),
        total: euros(totaux.tva),
      },
      ttc: { droite: true, rendu: (l) => <span className="font-bold text-encre">{euros(l.ttc)}</span>, total: euros(totaux.ttc) },
      numero: { rendu: (l) => l.numero && <span className="font-mono text-xs text-encre-douce">{l.numero}</span> },
    };
  }
}

// Ce qui manque à la pièce : le premier manque en mots, et combien d'autres.
function Repere({ piece }: { piece: Piece }) {
  const m = piece.manques;
  if (m.length === 0) return <span className="text-xs font-bold text-ton-succes">Complète</span>;
  const bloque = m.some((x) => x.niveau === "bloque");
  return (
    <span className={`rounded-md px-1.5 text-xs font-bold leading-5 ${bloque ? "bg-tuile-rose text-ton-erreur" : "bg-tuile-ble text-ton-attention"}`} data-testid="repere">
      {m[0]!.libelle}
      {m.length > 1 && ` +${m.length - 1}`}
    </span>
  );
}

// La cellule « Pièce » de la v1 : le justificatif joint, manquant, interne, ou pas encore dû.
function Justificatif({ piece }: { piece: Piece }) {
  const docs = piece.documents;
  if (docs.length)
    return (
      <a href={docs[0]!.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center text-xs font-bold text-ton-succes underline ${focus}`}>
        {docs.length > 1 ? `${docs.length} justificatifs` : "Justificatif"}
        <span className="sr-only"> (nouvel onglet)</span>
      </a>
    );
  if (piece.justificatif_requis)
    return (
      <Lien url={piece.url} className={`inline-flex min-h-11 items-center ${focus}`}>
        <span className="rounded-md bg-tuile-rose px-1.5 text-xs font-bold leading-5 text-ton-erreur">Manquant</span>
        <span className="sr-only"> : ouvrir la pièce pour l'ajouter</span>
      </Lien>
    );
  if (piece.origine_interne)
    return (
      <span className="rounded-md bg-fond-vide px-1.5 text-xs font-bold leading-5 text-encre-douce" data-testid="interne">
        Interne<span className="sr-only">, {piece.origine_interne_libelle}</span>
      </span>
    );
  return <span className="text-xs text-texte-discret">Pas encore dû</span>;
}

// ── Les champs : valeur, affichage, contrôle ─────────────────────────────────

type Spec = { genre: "select"; options: Choix[] } | { genre: "texte"; liste?: string; mono?: boolean } | { genre: "date" } | { genre: "poles" };

function valeurDe(p: Piece, champ: string): string {
  const d = p.sorte === "depense" ? (p as PieceDepense) : null;
  const r = p.sorte !== "depense" ? (p as PieceRecette) : null;
  switch (champ) {
    case "invoice_date":
    case "date":
      return p.date ?? "";
    case "contrepartie":
      return p.contrepartie ?? "";
    case "vat_number":
      return p.numero_tva ?? "";
    case "vat_rate":
      return p.taux.valeur;
    case "billing_zone":
      return d?.zone ?? "";
    case "supply_nature":
      return d?.nature ?? "";
    case "eu_vat_rate":
      return d?.autoliquidation ?? "";
    case "expense_type":
      return d?.type ?? "";
    case "category":
      return p.categorie ?? "";
    case "status":
      return p.statut;
    case "legal_rubric":
      return r?.rubrique ?? "";
    case "pole_id":
      return r?.pole ? String(r.pole.id) : "";
    default:
      return "";
  }
}

function specDe(p: Piece, champ: string, o: DonneesTva["options"]): Spec {
  const depense = p.sorte === "depense";
  const belge = depense && (p as PieceDepense).zone === "belgium";
  switch (champ) {
    case "invoice_date":
    case "date":
      return { genre: "date" };
    case "contrepartie":
      return { genre: "texte", liste: "tva-contacts" };
    case "vat_number":
      return { genre: "texte", mono: true };
    case "category":
      return { genre: "texte", liste: depense ? "tva-categories-depense" : "tva-categories-recette" };
    case "vat_rate":
      return { genre: "select", options: depense ? o.taux_depense : o.taux_recette };
    case "billing_zone":
      return { genre: "select", options: o.zones };
    case "supply_nature":
      return { genre: "select", options: o.natures };
    case "eu_vat_rate":
      return { genre: "select", options: belge ? o.autoliquidation_belgique : o.autoliquidation };
    case "expense_type":
      return { genre: "select", options: o.types };
    case "status":
      return { genre: "select", options: depense ? o.statuts_depense : o.statuts_recette };
    case "legal_rubric":
      return { genre: "select", options: [{ valeur: "", libelle: "Aucune" }, ...o.rubriques] };
    case "pole_id":
      return { genre: "select", options: [{ valeur: "", libelle: "Sans pôle" }, ...o.poles.map((x) => ({ valeur: String(x.id), libelle: x.libelle }))] };
    default:
      return { genre: "poles" };
  }
}

const empty = <Empty />;
const aCorriger = (texte: string) => <span className="rounded-md bg-tuile-rose px-1.5 text-xs font-bold leading-5 text-ton-erreur">{texte}</span>;

function affichage(p: Piece, champ: string): ReactNode {
  const manque = p.manques.some((m) => m.champs.includes(champ));
  const d = p.sorte === "depense" ? (p as PieceDepense) : null;
  const r = p.sorte !== "depense" ? (p as PieceRecette) : null;
  switch (champ) {
    case "invoice_date":
    case "date":
      return p.date ? <span className="tabular-nums">{jour(p.date)}</span> : manque ? aCorriger("Sans date") : empty;
    case "contrepartie":
      return p.contrepartie ?? empty;
    case "vat_number":
      return p.numero_tva ? <span className="font-mono text-xs">{p.numero_tva}</span> : manque ? aCorriger("À ajouter") : empty;
    case "vat_rate":
      return <span className="text-xs tabular-nums">{p.taux.libelle}</span>;
    case "billing_zone":
      return <span className="text-xs">{d?.zone_libelle}</span>;
    case "supply_nature":
      if (d?.zone === "belgium") return <Empty label="sans objet" />;
      return d ? <span className="text-xs">{d.nature_libelle ?? "À choisir"}</span> : empty;
    case "eu_vat_rate":
      if (d?.autoliquidation) return <span className="text-xs tabular-nums">{d.autoliquidation} %</span>;
      return d?.zone === "belgium" ? <span className="text-xs text-texte-discret">Aucune</span> : aCorriger("À vérifier");
    case "expense_type":
      return <span className="text-xs">{d?.type_libelle}</span>;
    case "category":
      return p.categorie ? <span className="text-xs">{p.categorie}</span> : empty;
    case "status":
      return <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">{p.statut_libelle}</span>;
    case "legal_rubric":
      return r?.rubrique_libelle ? <span className="text-xs">{r.rubrique_libelle}</span> : empty;
    case "pole_id":
      return r?.pole ? <span className="text-xs">{r.pole.libelle}</span> : empty;
    case "pole_ids":
      return d?.poles.length ? (
        <span className="flex gap-1">
          {d.poles.map((x) => (
            <span key={x.id} className="rounded-md bg-tuile-pousse px-1.5 text-xs font-bold leading-5 text-ton-succes">
              {x.libelle}
            </span>
          ))}
        </span>
      ) : (
        empty
      );
    default:
      return empty;
  }
}

// Une cellule du tableau : au repos, sa valeur (un bouton si elle se corrige) ;
// activée, le contrôle à sa place. Entrée ou la sortie enregistrent (les
// flèches d'une liste ne font que la parcourir), Échap annule ; le focus revient à la cellule. Les pôles se choisissent dans
// le tiroir (plusieurs cases), comme les champs qu'une rangée ne montre pas.
function Cellule({ piece, champ, ctx }: { piece: Piece; champ: string; ctx: Contexte }) {
  const [edition, setEdition] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const rendre = useRef(false);
  const errId = useId();
  const contenu = affichage(piece, champ);
  const editable = piece.champs.includes(champ);
  const enErreur = ctx.erreur?.cle === `${clePiece(piece)}-${champ}`;

  useEffect(() => {
    if (edition || !rendre.current) return;
    rendre.current = false;
    // La pièce corrigée peut quitter le filtre : le focus va au titre de la section.
    requestAnimationFrame(() => (declencheur.current?.isConnected ? declencheur.current : document.getElementById("tva-pieces"))?.focus());
  }, [edition]);

  if (champ === "vat_rate" && piece.taux.multi)
    return (
      <Lien url={`${piece.url}&mode=modifier`} className={`inline-flex min-h-11 items-center gap-1 text-xs text-encre underline ${focus}`}>
        {piece.taux.libelle}
        <span className="rounded-md bg-tuile-lavande px-1.5 font-bold text-prune">Plusieurs taux</span>
      </Lien>
    );
  if (!editable || champ === "pole_ids")
    return (
      <span className="inline-flex items-center gap-1">
        {contenu}
        {!editable && piece.verrouillee && (
          <span className="sr-only">, exercice clôturé</span>
        )}
      </span>
    );
  if (edition)
    return (
      <Controle
        piece={piece}
        champ={champ}
        ctx={ctx}
        compact
        onFini={(clavier) => {
          // Fini au clavier (Entrée, Échap) : le focus revient à la cellule.
          // Fini en sortant du champ (Tab, clic ailleurs) : il reste où la personne l'a mis.
          rendre.current = clavier;
          setEdition(false);
        }}
      />
    );
  return (
    <button
      ref={declencheur}
      type="button"
      onClick={() => setEdition(true)}
      aria-describedby={enErreur ? errId : undefined}
      data-champ={champ}
      className={`inline-flex min-h-11 min-w-11 max-w-full items-center gap-1 rounded-md px-1 text-left hover:bg-survol-liste ${enErreur ? "ring-2 ring-alerte" : ""} ${focus}`}
    >
      {contenu}
      <span className="sr-only">
        , {libelleChamp(piece, champ)} de « {piece.libelle || "Sans libellé"} », modifier
      </span>
      {enErreur && (
        <span id={errId} className="sr-only">
          {ctx.erreur?.message}
        </span>
      )}
    </button>
  );
}

// Le contrôle d'un champ. `compact` : dans la cellule (libellé pour les seuls
// lecteurs d'écran, `onFini(clavier)` à la fin : vrai si elle vient d'Entrée ou
// d'Échap) ; sinon dans le tiroir, libellé visible.
function Controle({
  piece,
  champ,
  ctx,
  compact = false,
  onFini,
}: {
  piece: Piece;
  champ: string;
  ctx: Contexte;
  compact?: boolean;
  onFini?: (clavier: boolean) => void;
}) {
  const spec = specDe(piece, champ, ctx.options);
  const initial = valeurDe(piece, champ);
  const [v, setV] = useState(initial);
  const envoi = useRef(false);
  const ref = useRef<HTMLInputElement & HTMLSelectElement>(null);
  // La pièce corrigée revient du serveur : le champ suit sa nouvelle valeur.
  useEffect(() => setV(initial), [initial]);
  useEffect(() => {
    if (compact) ref.current?.focus();
  }, [compact]);

  // Annulé par Échap : la sortie qui suit (le contrôle retiré) n'envoie rien.
  const annule = useRef(false);
  const envoyer = async (valeur: string, clavier = false) => {
    if (envoi.current || annule.current) return;
    if (valeur === initial) return onFini?.(clavier);
    envoi.current = true;
    await ctx.enregistrer(piece, champ, valeur);
    envoi.current = false;
    onFini?.(clavier);
  };
  const annuler = () => {
    annule.current = true;
    setV(initial);
    onFini?.(true);
  };
  const classe = `min-h-11 w-full min-w-28 rounded-lg border border-encre/20 bg-white px-2 text-sm text-encre ${focus} ${spec.genre === "texte" && spec.mono ? "font-mono" : ""}`;
  const libelle = libelleChamp(piece, champ);
  const etiquette = compact ? (
    <span className="sr-only">
      {libelle} de « {piece.libelle || "Sans libellé"} »
    </span>
  ) : (
    <span className="text-xs font-bold text-texte-discret">{libelle}</span>
  );
  const clavier = (e: KeyboardEvent) => {
    if (e.key === "Escape" && compact) {
      e.preventDefault();
      e.stopPropagation();
      annuler();
    }
  };

  if (spec.genre === "select")
    return (
      <label className="flex min-w-0 flex-col gap-1">
        {etiquette}
        <select
          ref={ref}
          value={v}
          // Les flèches parcourent la liste sans rien envoyer : le choix part à
          // Entrée ou à la sortie du champ (Échap annule, dans la cellule).
          onChange={(e) => setV(e.target.value)}
          onBlur={() => void envoyer(v)}
          onKeyDown={(e) => {
            clavier(e);
            if (e.key === "Enter") {
              e.preventDefault();
              void envoyer(v, true);
            }
          }}
          className={classe}
        >
          {spec.options.map((o) => (
            <option key={o.valeur} value={o.valeur}>
              {o.libelle}
            </option>
          ))}
        </select>
      </label>
    );
  if (spec.genre === "poles") return null;
  return (
    <label className="flex min-w-0 flex-col gap-1">
      {etiquette}
      <input
        ref={ref}
        type={spec.genre === "date" ? "date" : "text"}
        list={spec.genre === "texte" ? spec.liste : undefined}
        autoComplete="off"
        spellCheck={false}
        value={v}
        onChange={(e) => setV(e.target.value)}
        onKeyDown={(e) => {
          clavier(e);
          if (e.key === "Enter") {
            e.preventDefault();
            void envoyer(v, true);
          }
        }}
        onBlur={() => void envoyer(v)}
        className={classe}
      />
    </label>
  );
}

// ── Le tiroir d'une pièce ────────────────────────────────────────────────────

function TiroirPiece({ piece, ctx, onFermer }: { piece: Piece | null; ctx: Contexte; onFermer: () => void }) {
  const titreId = useId();
  const fermer = (
    <button type="button" onClick={onFermer} className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-survol-liste ${focus}`}>
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
  if (!piece)
    return (
      <Tiroir titreId={titreId} onFermer={onFermer}>
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">{fermer}</div>
          <h2 id={titreId} className="m-0 text-lg font-black text-encre">
            Pièce introuvable
          </h2>
          <p className="m-0 text-encre-douce">Cette pièce n'est pas dans les pièces de ce trimestre.</p>
        </div>
      </Tiroir>
    );
  const d = piece.sorte === "depense" ? (piece as PieceDepense) : null;
  const ordre =
    piece.sorte === "depense"
      ? ["invoice_date", "contrepartie", "vat_number", "vat_rate", "billing_zone", "supply_nature", "eu_vat_rate", "expense_type", "category", "status"]
      : ["date", "contrepartie", "vat_number", "vat_rate", "legal_rubric", "category", "pole_id", "status"];
  return (
    <Tiroir titreId={titreId} onFermer={onFermer}>
      <article className="flex flex-col" data-testid="tiroir-piece">
        <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
          <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
            {piece.numero && <span className="font-mono">{piece.numero}</span>}
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 font-bold">{piece.statut_libelle}</span>
            <span className="ml-auto">{fermer}</span>
          </div>
          <h2 id={titreId} className="m-0 mt-1 text-lg font-black text-encre">
            {piece.libelle || "Sans libellé"}
          </h2>
          <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(piece.ttc)}</p>
          <p className="m-0 mt-0.5 text-xs tabular-nums text-encre-douce">
            HT {euros(piece.ht)} · TVA {euros(piece.tva)}
            {d && d.tva_autoliquidee !== 0 && ` · autoliquidée ${euros(d.tva_autoliquidee)}`}
          </p>
          <Lien url={piece.url} className={`mt-2 inline-flex min-h-11 items-center text-sm ${lien}`}>
            Ouvrir la pièce
          </Lien>
        </header>
        <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
          {piece.verrouillee && (
            <p className="m-0 rounded-xl bg-fond-vide px-3 py-2 text-sm text-encre">Exercice clôturé : seuls le statut, les pôles et le n° TVA se corrigent encore.</p>
          )}
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">À corriger</h3>
            {piece.manques.length ? (
              <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="manques">
                {piece.manques.map((m) => (
                  <li key={m.cle} className={`rounded-xl px-3 py-2 text-sm ${m.niveau === "bloque" ? "bg-tuile-rose text-ton-erreur" : "bg-tuile-ble text-ton-attention"}`}>
                    <strong>{m.libelle}.</strong> {m.aide}
                  </li>
                ))}
              </ul>
            ) : (
              <p className="m-0 text-sm text-ton-succes">Rien ne manque.</p>
            )}
          </section>
          <section className="grid gap-4 sm:grid-cols-2" aria-label="Champs de la déclaration">
            {ordre.map((champ) =>
              piece.champs.includes(champ) && !(champ === "vat_rate" && piece.taux.multi) ? (
                <Controle key={champ} piece={piece} champ={champ} ctx={ctx} />
              ) : (champ === "supply_nature" && d?.zone === "belgium") ? null : (
                <div key={champ} className="flex flex-col gap-1">
                  <span className="text-xs font-bold text-texte-discret">{libelleChamp(piece, champ)}</span>
                  <span className="flex min-h-11 items-center text-sm">{affichage(piece, champ)}</span>
                </div>
              ),
            )}
          </section>
          {d && <Poles piece={d} ctx={ctx} />}
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">Justificatif</h3>
            {piece.documents.length ? (
              <ul className="m-0 flex list-none flex-col gap-1 p-0">
                {piece.documents.map((j) => (
                  <li key={j.id}>
                    <a href={j.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center text-sm ${lien}`}>
                      {j.nom}
                      <span className="sr-only"> (nouvel onglet)</span>
                    </a>
                  </li>
                ))}
              </ul>
            ) : (
              <p className={`m-0 text-sm ${piece.justificatif_requis ? "font-bold text-ton-erreur" : "text-encre-douce"}`}>
                {piece.justificatif_requis ? "Justificatif manquant." : (piece.origine_interne_libelle ?? "Aucun justificatif.")}
              </p>
            )}
          </section>
        </div>
      </article>
    </Tiroir>
  );
}

function Poles({ piece, ctx }: { piece: PieceDepense; ctx: Contexte }) {
  const choisis = piece.poles.map((p) => String(p.id));
  const editable = piece.champs.includes("pole_ids");
  return (
    <fieldset className="m-0 border-0 p-0">
      <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">Pôles</legend>
      {ctx.options.poles.length === 0 ? (
        <p className="m-0 text-sm text-encre-douce">Aucun pôle dans ce hub.</p>
      ) : (
        <div className="flex flex-wrap gap-x-4">
          {ctx.options.poles.map((p) => {
            const coche = choisis.includes(String(p.id));
            return (
              <label key={p.id} className="flex min-h-11 items-center gap-2 text-sm text-encre">
                <input
                  type="checkbox"
                  checked={coche}
                  aria-disabled={!editable || undefined}
                  onChange={() => {
                    if (!editable) return;
                    void ctx.enregistrer(piece, "pole_ids", coche ? choisis.filter((c) => c !== String(p.id)) : [...choisis, String(p.id)]);
                  }}
                  className="h-5 w-5 accent-[var(--color-pole-heroes)]"
                />
                {p.libelle}
              </label>
            );
          })}
        </div>
      )}
    </fieldset>
  );
}

// ── Les grilles et les régularisations ───────────────────────────────────────

function TableGrilles({ legende, grilles, horsChamp }: { legende: string; grilles: Grille[]; horsChamp?: { libelle: string; montant: number } }) {
  return (
    <div className={`${carte} min-w-0 overflow-hidden`}>
      <table className="w-full border-collapse text-sm" data-testid={`grilles-${legende === "Sorties" ? "sorties" : "entrees"}`}>
        <caption className="border-b border-encre/10 bg-fond-vide px-4 py-2 text-left text-xs font-bold text-texte-discret">{legende}, base HT</caption>
        <tbody>
          {grilles.map((g) => (
            <tr key={g.code} className={`border-b border-encre/7 last:border-0 ${g.total ? "bg-fond-vide" : ""}`} data-grille={g.code}>
              <th scope="row" className={`px-4 py-2 text-left align-top ${g.total ? "font-bold text-encre" : "font-normal text-encre-douce"}`}>
                <span className="font-mono text-xs text-texte-discret">[{g.code}]</span> {g.libelle}
              </th>
              <td className="whitespace-nowrap px-4 py-2 text-right align-top font-bold tabular-nums text-encre">{euros(g.montant)}</td>
            </tr>
          ))}
          {horsChamp && (
            <tr>
              <th scope="row" className="px-4 py-2 text-left align-top text-xs font-normal text-texte-discret">
                {horsChamp.libelle}
              </th>
              <td className="whitespace-nowrap px-4 py-2 text-right align-top text-xs tabular-nums text-texte-discret">{euros(horsChamp.montant)}</td>
            </tr>
          )}
        </tbody>
      </table>
    </div>
  );
}

function Grilles({ tva }: { tva: DonneesTva }) {
  const g = tva.grilles!;
  const s = tva.synthese;
  return (
    <section aria-labelledby="tva-grilles" className="flex min-w-0 flex-col gap-3">
      <h2 id="tva-grilles" className={titreSection}>
        Déclaration périodique
      </h2>
      {s.verdict && (
        <div className={`rounded-xl border px-4 py-3 text-sm ${s.sens === "a_payer" ? "border-ton-attention/20 bg-tuile-ble text-ton-attention" : "border-ton-succes/20 bg-tuile-pousse text-ton-succes"}`} data-testid="verdict">
          <p className="m-0 font-bold">{s.verdict.texte}</p>
          <p className="m-0 mt-1">{s.sens === "a_payer" ? "Solde en faveur de l'État (grille 71), à payer avec la déclaration." : "Solde en ta faveur (grille 72) : l'État te doit ce montant, en restitution ou en report."}</p>
          {s.verdict.compte && <p className="m-0 mt-2 rounded-lg bg-white/70 px-3 py-2">{s.verdict.compte}</p>}
        </div>
      )}
      <div className="grid min-w-0 gap-3 lg:grid-cols-2">
        <TableGrilles legende="Sorties" grilles={g.sorties} horsChamp={g.hors_champ} />
        <TableGrilles legende="Entrées" grilles={g.entrees} />
      </div>
      <dl className="m-0 grid gap-3 sm:grid-cols-2">
        {g.soldes.map((x) => (
          <div key={x.code} className={`${carte} flex items-baseline justify-between gap-3 px-4 py-3`} data-grille={x.code}>
            <dt className="text-sm text-encre-douce">
              <span className="font-mono text-xs text-texte-discret">[{x.code}]</span> {x.libelle}
            </dt>
            <dd className="m-0 font-black tabular-nums text-encre">{euros(x.montant)}</dd>
          </div>
        ))}
      </dl>
      <p className="m-0 text-xs text-texte-discret">{g.note}</p>
      {tva.depot && <Regularisations tva={tva} />}
    </section>
  );
}

function Regularisations({ tva }: { tva: DonneesTva }) {
  const r = tva.depot!.regularisations;
  const client = useQueryClient();
  const id = useId();
  const [grille, setGrille] = useState(r.grilles[0]?.code ?? "61");
  const [montant, setMontant] = useState("");
  const [motif, setMotif] = useState("");
  const [erreurs, setErreurs] = useState<{ montant?: string; motif?: string; serveur?: string }>({});
  const [annonce, setAnnonce] = useState("");
  const [envoi, setEnvoi] = useState(false);
  const [aRetirer, setARetirer] = useState<number | null>(null);
  const montantRef = useRef<HTMLInputElement>(null);
  const motifRef = useRef<HTMLInputElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const bloc = useRef<HTMLElement>(null);
  // Le bouton remplacé ne garde pas le focus : il passe à « Confirmer », puis
  // revient à « Retirer » si l'on garde la régularisation.
  const precedent = useRef<number | null>(null);
  useEffect(() => {
    const avant = precedent.current;
    precedent.current = aRetirer;
    const cible = aRetirer !== null ? `[data-confirmer="${aRetirer}"]` : avant !== null ? `[data-retirer="${avant}"]` : null;
    if (cible) bloc.current?.querySelector<HTMLElement>(cible)?.focus();
  }, [aRetirer]);
  if (!r.lignes.length && !r.modifiables) return null;

  const relire = () => client.invalidateQueries({ queryKey: ["administratif", "tva"] });

  const ajouter = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    const cents = lireMontantPositif(montant);
    const e2: typeof erreurs = {};
    if (cents === null) e2.montant = "Indique un montant positif, par exemple 29,50.";
    if (!motif.trim()) e2.motif = "Indique le motif de la régularisation.";
    setErreurs(e2);
    if (e2.montant) return montantRef.current?.focus();
    if (e2.motif) return motifRef.current?.focus();
    setEnvoi(true);
    try {
      await ajouterRegularisation({ structure_id: tva.filtres.structure_id, quarter: tva.filtres.trimestre.cle, grid: grille, amount_cents: cents!, reason: motif.trim() });
      await relire();
      setMontant("");
      setMotif("");
      setAnnonce("Régularisation ajoutée.");
    } catch (err) {
      const corps = err instanceof ApiError ? (err.details.error as { messages?: string[]; message?: string } | undefined) : undefined;
      setErreurs({ serveur: corps?.messages?.join(" ") ?? corps?.message ?? "La régularisation n'a pas pu être ajoutée. Réessaie." });
    } finally {
      setEnvoi(false);
    }
  };

  const retirer = async (adj: number) => {
    try {
      await retirerRegularisation(adj);
      await relire();
      precedent.current = null;
      setARetirer(null);
      setAnnonce("Régularisation retirée.");
      requestAnimationFrame(() => titre.current?.focus());
    } catch {
      setErreurs({ serveur: "La régularisation n'a pas pu être retirée. Réessaie." });
    }
  };

  const champ = `min-h-11 w-full rounded-xl border bg-white px-3 text-[15px] text-encre ${focus}`;
  return (
    <section ref={bloc} aria-labelledby={`${id}-titre`} className={`${carte} flex flex-col gap-3 p-4`} data-testid="regularisations">
      <h3 ref={titre} tabIndex={-1} id={`${id}-titre`} className="m-0 text-base font-black text-encre focus:outline-none">
        Régularisations
      </h3>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {r.lignes.length > 0 && (
        <ul className="m-0 list-none divide-y divide-encre/7 p-0">
          {r.lignes.map((l) => (
            <li key={l.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 py-2 text-sm" data-testid="regularisation">
              <span className="font-mono text-xs font-bold text-texte-discret">[{l.grille}]</span>
              <span className="font-bold tabular-nums text-encre">{euros(l.montant)}</span>
              <span className="min-w-0 flex-1 break-words text-encre-douce">{l.motif}</span>
              {r.modifiables &&
                (aRetirer === l.id ? (
                  <span className="flex flex-wrap items-center gap-2">
                    <button
                      type="button"
                      data-confirmer={l.id}
                      onClick={() => void retirer(l.id)}
                      aria-label={`Confirmer le retrait de la régularisation « ${l.motif} » (${euros(l.montant)}, grille ${l.grille})`}
                      className={`${bouton} border-2 border-alerte bg-white text-alerte`}
                    >
                      Confirmer le retrait
                    </button>
                    <button type="button" onClick={() => setARetirer(null)} className={`${bouton} border border-encre/10 bg-white text-encre`}>
                      Garder
                    </button>
                  </span>
                ) : (
                  <button
                    type="button"
                    data-retirer={l.id}
                    onClick={() => setARetirer(l.id)}
                    aria-label={`Retirer la régularisation « ${l.motif} » de ${euros(l.montant)} en grille ${l.grille}`}
                    className={`inline-flex min-h-11 items-center px-2 text-sm font-bold text-ton-erreur underline ${focus}`}
                  >
                    Retirer
                  </button>
                ))}
            </li>
          ))}
        </ul>
      )}
      {r.modifiables && (
        <form onSubmit={ajouter} noValidate className="grid items-start gap-3 sm:grid-cols-[minmax(0,1.4fr)_minmax(0,1fr)] xl:grid-cols-[minmax(0,1.4fr)_9rem_minmax(0,2fr)_auto]" aria-label="Ajouter une régularisation">
          {erreurs.serveur && (
            <p role="alert" className="m-0 rounded-xl bg-tuile-rose px-3 py-2 text-sm text-ton-erreur sm:col-span-2 xl:col-span-4">
              {erreurs.serveur}
            </p>
          )}
          <label className="flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret">
            Grille
            <select value={grille} onChange={(e) => setGrille(e.target.value)} className={`${champ} border-filet-champ`}>
              {r.grilles.map((g) => (
                <option key={g.code} value={g.code}>
                  [{g.code}] {g.libelle}
                </option>
              ))}
            </select>
          </label>
          <label className="flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret">
            Montant (€)
            <input
              ref={montantRef}
              type="text"
              inputMode="decimal"
              autoComplete="off"
              value={montant}
              onChange={(e) => setMontant(e.target.value)}
              aria-invalid={erreurs.montant ? true : undefined}
              aria-describedby={erreurs.montant ? `${id}-montant` : undefined}
              className={`${champ} text-right tabular-nums ${erreurs.montant ? "border-alerte" : "border-filet-champ"}`}
            />
            {erreurs.montant && (
              <span id={`${id}-montant`} className="font-normal text-alerte">
                {erreurs.montant}
              </span>
            )}
          </label>
          <label className="flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret sm:col-span-2 xl:col-span-1">
            Motif
            <input
              ref={motifRef}
              type="text"
              value={motif}
              onChange={(e) => setMotif(e.target.value)}
              placeholder="Ex. : écart du T2 après dépôt"
              aria-invalid={erreurs.motif ? true : undefined}
              aria-describedby={erreurs.motif ? `${id}-motif` : undefined}
              className={`${champ} ${erreurs.motif ? "border-alerte" : "border-filet-champ"}`}
            />
            {erreurs.motif && (
              <span id={`${id}-motif`} className="font-normal text-alerte">
                {erreurs.motif}
              </span>
            )}
          </label>
          <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} self-end bg-[var(--color-pole-heroes)] text-white`}>
            {envoi ? "Ajout…" : "Ajouter"}
          </button>
        </form>
      )}
    </section>
  );
}

// ── La ventilation par taux ──────────────────────────────────────────────────

function Ventilation({ tva }: { tva: DonneesTva }) {
  const v = tva.ventilation;
  const th = "whitespace-nowrap px-3 py-2 text-right text-xs font-bold text-texte-discret";
  const td = "whitespace-nowrap px-3 py-2 text-right tabular-nums";
  return (
    <section aria-labelledby="tva-ventilation" className="flex min-w-0 flex-col gap-3">
      <h2 id="tva-ventilation" className={titreSection}>
        Ventilation par taux
      </h2>
      {v.vide ? (
        <p className={`${carte} m-0 p-6 text-encre-douce`}>{v.vide}</p>
      ) : (
        <div className="-mx-4 overflow-x-auto px-4 lg:mx-0 lg:px-0">
          <table className={`${carte} min-w-full border-collapse text-sm`} data-testid="ventilation">
            <caption className="sr-only">Ventilation par taux</caption>
            <thead>
              <tr className="border-b border-encre/10">
                <th scope="col" className={`${th} text-left`}>
                  Taux
                </th>
                <th scope="col" className={th}>
                  Dépenses HT
                </th>
                <th scope="col" className={th}>
                  TVA dépenses
                </th>
                <th scope="col" className={th}>
                  Recettes HT
                </th>
                <th scope="col" className={th}>
                  TVA recettes
                </th>
              </tr>
            </thead>
            <tbody>
              {v.lignes.map((l) => (
                <tr key={l.taux} className="border-b border-encre/7">
                  <th scope="row" className="whitespace-nowrap px-3 py-2 text-left font-bold text-encre">
                    {l.libelle}
                  </th>
                  <td className={td}>{euros(l.depenses_ht)}</td>
                  <td className={td}>{euros(l.depenses_tva)}</td>
                  <td className={td}>{euros(l.recettes_ht)}</td>
                  <td className={td}>{euros(l.recettes_tva)}</td>
                </tr>
              ))}
            </tbody>
            <tfoot>
              <tr className="border-t-2 border-encre/10 font-bold">
                <th scope="row" className="px-3 py-2 text-left">
                  Total
                </th>
                <td className={td}>{euros(v.total.depenses_ht)}</td>
                <td className={td}>{euros(v.total.depenses_tva)}</td>
                <td className={td}>{euros(v.total.recettes_ht)}</td>
                <td className={td}>{euros(v.total.recettes_tva)}</td>
              </tr>
            </tfoot>
          </table>
        </div>
      )}
    </section>
  );
}

// ── Le dépôt ─────────────────────────────────────────────────────────────────

function Depot({ tva }: { tva: DonneesTva }) {
  const d = tva.depot!;
  const decl = d.declaration;
  // Un solde en faveur du hub : le fichier peut demander la restitution du crédit (v1).
  const [restitution, setRestitution] = useState(false);
  return (
    <section aria-labelledby="tva-depot" className="flex min-w-0 flex-col gap-3">
      <h2 id="tva-depot" tabIndex={-1} className={`${titreSection} focus:outline-none`}>
        Dépôt sur Intervat
      </h2>
      <div className={`${carte} flex flex-col gap-3 p-4 text-sm`} data-testid="depot">
        {decl ? (
          <>
            <p className={`m-0 font-bold ${decl.en_retard ? "text-ton-erreur" : "text-ton-succes"}`}>
              Déposée le {jourLong(decl.filed_on)}, {decl.en_retard ? `après l'échéance du ${jourLong(decl.due_on)}` : `dans les délais (échéance le ${jourLong(decl.due_on)})`}.
            </p>
            <p className="m-0 text-encre-douce">
              {decl.a_payer ? `Solde déposé : ${euros(decl.balance_cents)} à payer` : `Solde déposé : ${euros(-decl.balance_cents)} en ta faveur`}
              {decl.restitution_requested && " · restitution demandée"}
              {decl.a_payer && (decl.payee && decl.paid_on ? ` · payée le ${jourLong(decl.paid_on)}` : " · paiement pas encore inscrit")}
            </p>
            {decl.ecarts.length > 0 && (
              <div className="rounded-xl border border-ton-attention/20 bg-tuile-ble p-3 text-ton-attention" data-testid="ecarts">
                <p className="m-0 font-bold">Des pièces ont changé depuis le dépôt</p>
                <ul className="m-0 mt-1 list-none p-0">
                  {decl.ecarts.map((e) => (
                    <li key={e.code} className="tabular-nums">
                      [{e.code}] {e.libelle} : {euros(e.depose)} déposés, {euros(e.calcule)} aujourd'hui
                    </li>
                  ))}
                </ul>
                <p className="m-0 mt-1 text-xs">L'écart se régularise dans la déclaration suivante (grilles 61 et 62).</p>
              </div>
            )}
          </>
        ) : (
          <>
            <p className={`m-0 font-bold ${d.echeance_passee ? "text-ton-erreur" : "text-encre"}`} data-testid="echeance">
              {d.echeance_passee
                ? `L'échéance du ${jourLong(d.echeance)} est passée : la déclaration n'est pas inscrite comme déposée.`
                : `À déposer et à payer au plus tard le ${jourLong(d.echeance)}.`}
            </p>
            <p className="m-0 max-w-3xl text-texte-discret" data-testid="aide-depot">
              Télécharge le fichier, charge-le sur Intervat (« Déposer une déclaration », puis « Charger un fichier »), relis et envoie. Inscris ensuite le dépôt ici : les grilles sont figées telles qu'elles sont parties.
            </p>
            {!tva.completude.prete && <p className="m-0 text-ton-attention">Des contrôles restent ouverts : à regarder avant de déposer.</p>}
          </>
        )}
        {d.intervat.pret ? null : (
          <p className="m-0 text-ton-erreur" data-testid="intervat-manques">
            {d.intervat.manques.join(" ")}{" "}
            <Lien url={tva.liens.structures} className={`inline-flex min-h-11 items-center ${lien}`}>
              Compléter la structure
            </Lien>
          </p>
        )}
        <div className="flex flex-wrap gap-2">
          {d.intervat.pret && (
            <a href={restitution && tva.liens.intervat_restitution ? tva.liens.intervat_restitution : tva.liens.intervat} className={`${bouton} bg-encre text-white`}>
              {decl ? "Retélécharger le fichier Intervat" : "Télécharger le fichier Intervat"}
            </a>
          )}
          {d.intervat.pret && !decl && tva.liens.intervat_restitution && (
            <label className="flex min-h-11 items-center gap-2 text-sm text-encre">
              <input type="checkbox" checked={restitution} onChange={(e) => setRestitution(e.target.checked)} className="h-5 w-5 accent-[var(--color-pole-heroes)]" />
              Demander la restitution du crédit
            </label>
          )}
        </div>
        {tva.gestes.deposer && <GestesDepot tva={tva} restitution={restitution && !decl && tva.synthese.solde < 0} />}
      </div>
    </section>
  );
}

// Inscrire le dépôt (grilles figées), noter le paiement, retirer une inscription
// erronée : les gestes de la v1 (`tva#declare`, `update_declaration`,
// `destroy_declaration`), réservés aux admins du hub, ici dans la page.
function messageErreurDepot(err: unknown, defaut: string) {
  const corps = err instanceof ApiError ? (err.details.error as { messages?: string[]; message?: string } | undefined) : undefined;
  return corps?.messages?.join(" ") ?? corps?.message ?? defaut;
}

const aujourdhuiIso = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

function GestesDepot({ tva, restitution }: { tva: DonneesTva; restitution: boolean }) {
  const decl = tva.depot!.declaration;
  const client = useQueryClient();
  const id = useId();
  const [date, setDate] = useState(() => (decl ? (decl.paid_on ?? "") : aujourdhuiIso()));
  const [notes, setNotes] = useState(decl?.notes ?? "");
  // Le formulaire reste monté quand le dépôt s'inscrit ou se retire (son annonce
  // et son focus avec) : la date et les notes repartent alors de la déclaration
  // (v1 : « Payée le » montre `paid_on`, vide tant que la TVA n'est pas payée).
  const [declVue, setDeclVue] = useState(decl?.id ?? null);
  if (declVue !== (decl?.id ?? null)) {
    setDeclVue(decl?.id ?? null);
    setDate(decl ? (decl.paid_on ?? "") : aujourdhuiIso());
    setNotes(decl?.notes ?? "");
  }
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [annonce, setAnnonce] = useState("");
  const [retrait, setRetrait] = useState(false);
  const alerte = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);
  const aria = erreur ? { "aria-invalid": true as const, "aria-describedby": `${id}-erreur` } : {};
  const champ = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
  const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
  // Le formulaire change de nature avec le dépôt (il s'inscrit, puis se suit) : le focus
  // va au titre de la section, jamais au BODY.
  const versTitre = () => requestAnimationFrame(() => document.getElementById("tva-depot")?.focus());

  const agir = async (geste: () => Promise<unknown>, reussite: string, defaut: string) => {
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    try {
      await geste();
      await client.invalidateQueries({ queryKey: ["administratif", "tva"] });
      setAnnonce(reussite);
      setRetrait(false);
      versTitre();
    } catch (err) {
      setErreur(messageErreurDepot(err, defaut));
    } finally {
      setEnvoi(false);
    }
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (decl) {
      void agir(
        () => noterPaiementDepot(decl.id, decl.a_payer && date ? { paid_on: date, notes } : { notes }),
        "Dépôt mis à jour.",
        "Le dépôt n'a pas pu être mis à jour. Réessaie.",
      );
    } else {
      void agir(
        () => inscrireDepot({ structure_id: tva.filtres.structure_id, quarter: tva.filtres.trimestre.cle, filed_on: date, notes, restitution }),
        `Dépôt du ${tva.filtres.trimestre.libelle} inscrit.`,
        "Le dépôt n'a pas pu être inscrit. Réessaie.",
      );
    }
  };

  return (
    <div className="flex flex-col gap-3 border-t border-encre/7 pt-4" data-testid="gestes-depot">
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <form onSubmit={envoyer} aria-label={decl ? "Suivre le dépôt" : "Inscrire le dépôt"} noValidate className="grid items-end gap-4 sm:grid-cols-3">
        {erreur && (
          <p ref={alerte} id={`${id}-erreur`} role="alert" tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-3 py-2 text-sm font-bold text-ton-erreur focus:outline-none sm:col-span-3">
            {erreur}
          </p>
        )}
        {(!decl || decl.a_payer) && (
          <label className={etiquette}>
            {decl ? "Payée le" : "Déposée le"}
            <input type="date" value={date} onChange={(e) => setDate(e.target.value)} className={champ} {...aria} />
          </label>
        )}
        <label className={`${etiquette} ${!decl || decl.a_payer ? "sm:col-span-2" : "sm:col-span-3"}`}>
          Notes
          <input value={notes} onChange={(e) => setNotes(e.target.value)} placeholder={decl ? undefined : "Référence du dépôt, remarque"} className={champ} />
        </label>
        <div className="flex flex-wrap items-center gap-3 sm:col-span-3">
          <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            {envoi ? "Enregistrement…" : decl ? "Enregistrer" : "Inscrire le dépôt"}
          </button>
          {!decl && <span className="text-xs text-texte-discret">Les grilles d'aujourd'hui sont figées à l'inscription : ce qui change ensuite se régularise au trimestre suivant.</span>}
        </div>
      </form>
      {decl &&
        (retrait ? (
          <div className="flex flex-wrap items-center gap-2" role="group" aria-label="Retirer l'inscription du dépôt">
            <span className="text-sm text-encre">Retirer l'inscription du dépôt du {tva.filtres.trimestre.libelle} ? Les grilles figées sont perdues.</span>
            <button type="button" onClick={() => void agir(() => retirerDepot(decl.id), "Inscription du dépôt retirée.", "L'inscription n'a pas pu être retirée. Réessaie.")} className={`${bouton} border-2 border-alerte bg-white text-alerte`}>
              Confirmer le retrait
            </button>
            <button type="button" onClick={() => setRetrait(false)} className={`${bouton} border border-encre/10 bg-white text-encre`}>
              Garder
            </button>
          </div>
        ) : (
          <button type="button" onClick={() => setRetrait(true)} className={`inline-flex min-h-11 items-center self-start px-2 text-xs font-bold text-ton-erreur underline ${focus}`}>
            Retirer l'inscription du dépôt
          </button>
        ))}
    </div>
  );
}
