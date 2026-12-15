import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { chercherContacts, chercherProjets, euros, messageRefus, refusDe } from "../../api/administratif";
import {
  champSubside,
  creerSubside,
  detacherPiece,
  modifierSubside,
  relierPieces,
  supprimerSubside,
  useSubside,
  useSubsides,
  type FicheSubside,
  type LigneSubside,
  type ListeSubsides,
  type PieceSubside,
  type SaisieSubside,
  type SorteSubside,
} from "../../api/administratifSubsides";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { ChoixCherche } from "./ChoixCherche";
import { champ, etiquette, secondaire } from "./FormulaireDepense";
import {
  ChargementFiche,
  Fermer,
  OuvrirDetail,
  Suppression,
  avec as avecBase,
  editables,
  jour,
  lien,
  useTableauPieces,
  useTitreFiche,
  type Aller,
  type Cellules,
  type Ecran,
} from "./PiecesCommunes";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "../../ui/Tiroir";

// v2 (A23) : les Subsides d'Administratif (v1 `administratio/subsidies`). Les
// subsides d'UNE structure, accordés, reçus, à recevoir, justifiés et à
// justifier, avec l'échéance du rapport de justification ; le tableau aux
// colonnes choisies, six cellules qui se modifient sur place comme en v1
// (intitulé, référence, état, montant accordé, décision, rapport). Le tiroir
// (`?piece=`) montre le subside : ses chiffres, ses faits, ses tranches
// (recettes) et ses dépenses justifiées, qu'on relie ou détache ; il s'y
// modifie (`mode=modifier`) et s'y supprime. `?piece=nouveau` en crée un.

const ECRAN: Ecran = {
  base: "/administratif/subsides",
  singulier: "subside",
  pluriel: "subsides",
  Nom: "Subside",
  recherche: "",
  vide: "",
  masculin: true,
};
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(ECRAN.base, params, changements);
// « 12500,5 », tel qu'on le retape.
const saisi = (cents: number) => (cents / 100).toFixed(2).replace(".", ",").replace(/,00$/, "");

const STATUTS: Record<string, string> = {
  requested: "bg-tuile-ble text-ton-attention",
  granted: "bg-tuile-pousse text-ton-succes",
  refused: "bg-encre/7 text-encre-douce",
  closed: "bg-tuile-lavande text-prune",
};
const RAPPORTS: Record<string, string> = {
  done: "text-ton-succes",
  late: "font-bold text-ton-erreur",
  soon: "font-bold text-ton-attention",
  later: "text-encre-douce",
};
const SORTES: Record<SorteSubside, { titre: string; aide: string; vide: string; relier: string; legende: string; ecran: string }> = {
  tranches: {
    titre: "Tranches reçues",
    aide: "Les recettes qui versent le subside. Une recette confirmée mais pas encore encaissée compte comme annoncée.",
    vide: "Aucune tranche reliée.",
    relier: "Relier des recettes",
    legende: "Recettes de la structure, sans subside",
    ecran: "/administratif/recettes",
  },
  depenses: {
    titre: "Dépenses justifiées",
    aide: "Les dépenses présentées au pouvoir subsidiant (HTVA). Sont proposées celles de la période couverte, celles du projet ou du pôle du subside d'abord.",
    vide: "Aucune dépense reliée.",
    relier: "Relier des dépenses",
    legende: "Dépenses de la structure, sans subside",
    ecran: "/administratif/depenses",
  },
};

export function Subsides() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const requete = useSubsides(params, lentille === true);
  const nouveau = params.get("piece") === "nouveau";
  const piece = nouveau ? null : Number(params.get("piece")) || null;
  const modifier = params.get("mode") === "modifier";
  const t = useTableauPieces<LigneSubside>({
    ecran: ECRAN,
    liste: requete.data,
    cle: "subsides",
    cleFiche: "subside",
    enregistrerChamp: champSubside,
    nom: (d) => d.title,
  });
  const cellule: Cellules<LigneSubside, ListeSubsides> = { ...t.cellule, options: requete.data ?? null };

  return (
    <CadreAdministratif
      titre="Subsides"
      ecran="subsidies"
      lentille={lentille}
      requete={requete}
      structureRequise
      sousTitre={(l) => l.sous_titre}
      actions={() => (
        <Link to={avec(params, { piece: "nouveau", mode: null })} className={`${bouton.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
          <span aria-hidden="true">+</span>Nouveau subside
        </Link>
      )}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {requete.isPlaceholderData ? "Mise à jour de la liste…" : ""}
          </p>
          <p role="status" className="sr-only" data-testid="annonce">
            {t.annonce}
          </p>
          <p className="m-0 text-sm text-encre-douce" data-testid="en-cours">
            Subsides accordés : accordé <strong className="tabular-nums text-encre">{euros(l.en_cours.granted_cents)}</strong> · reçu{" "}
            <strong className="tabular-nums text-encre">{euros(l.en_cours.received_cents)}</strong> · à recevoir{" "}
            <strong className="tabular-nums text-encre">{euros(l.en_cours.to_receive_cents)}</strong>
            <span className="block text-xs text-texte-discret">{l.aide}</span>
          </p>
          {l.lignes.length === 0 ? (
            <p className={`${carte} m-0 p-6 text-encre-douce`} data-testid="liste-vide">
              {l.vide}
            </p>
          ) : (
            <Tableau<LigneSubside>
              legende="Subsides"
              colonnes={l.colonnes}
              definitions={definitions(l, params, cellule)}
              lignes={l.lignes}
              cle={(d) => d.id}
              courante={piece}
              piedLibelle={`Total · ${l.totaux.nombre === 1 ? "1 subside" : `${l.totaux.nombre} subsides`}`}
              onColonnes={t.poserColonnes}
              onOuvrir={(d) => naviguer(avec(params, { piece: String(d.id), mode: null }))}
              ouvrir={(d) => <OuvrirDetail to={avec(params, { piece: String(d.id), mode: null })} nom={d.title} />}
            />
          )}
          {(piece !== null || nouveau) && (
            <TiroirSubside
              id={piece}
              modifier={modifier}
              liste={l}
              titre={l.lignes.find((d) => d.id === piece)?.title ?? null}
              aller={(changements) => naviguer(avec(params, { mode: null, ...changements }), { replace: true })}
              annoncer={t.setAnnonce}
              onFermer={t.fermerTiroir}
              onSupprime={t.supprimee}
              retour={t.retour}
            />
          )}
        </div>
      )}
    </CadreAdministratif>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function Statut({ statut }: { statut: { cle: string; libelle: string } }) {
  return <span className={`inline-flex rounded-full px-2.5 py-0.5 text-xs font-bold ${STATUTS[statut.cle] ?? STATUTS.requested}`}>{statut.libelle}</span>;
}

function Rapport({ d }: { d: { report: LigneSubside["report"] } }) {
  return d.report ? (
    <span className={`text-xs ${RAPPORTS[d.report.etat]}`} data-etat={d.report.etat}>
      {d.report.libelle}
    </span>
  ) : null;
}

// Les cellules de la v1 (`CHAMPS_EN_LIGNE`) : intitulé, référence, état,
// montant accordé, date de décision et échéance du rapport. Le reste se lit.
function definitions(
  liste: ListeSubsides,
  params: URLSearchParams,
  cellule: Cellules<LigneSubside, ListeSubsides>,
): Record<string, DefinitionColonne<LigneSubside>> {
  const editable = editables<LigneSubside>(liste.colonnes.libelles, cellule);
  const montant = (cle: keyof LigneSubside, accent = false) => ({
    droite: true,
    rendu: (d: LigneSubside) => (
      <span className={`tabular-nums ${accent && (d[cle] as number) > 0 ? "font-bold text-ton-attention" : "text-encre-douce"}`}>{euros(d[cle] as number)}</span>
    ),
    total: euros(liste.totaux[cle as keyof ListeSubsides["totaux"]] as number),
  });
  return {
    title: {
      rendu: editable(
        "title",
        "title",
        (d) => (
          <Link
            to={avec(params, { piece: String(d.id), mode: null })}
            className={`inline-flex min-h-11 min-w-11 items-center font-bold text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-[var(--color-pole-heroes)] ${focus}`}
          >
            {d.title}
          </Link>
        ),
        (d) => d.title,
        { type: "texte" },
        { declencheur: "crayon" },
      ),
    },
    funder: { rendu: (d) => d.funder && <span className="block max-w-52 truncate text-encre-douce">{d.funder}</span> },
    reference: {
      rendu: editable(
        "reference",
        "reference",
        (d) => d.reference && <span className="font-mono text-xs text-encre-douce">{d.reference}</span>,
        (d) => d.reference ?? "",
        { type: "texte" },
      ),
    },
    project: { rendu: (d) => d.project && <span className="block max-w-52 truncate text-encre-douce">{d.project.name}</span> },
    pole: { rendu: (d) => d.pole && <span className="text-xs text-encre-douce">{d.pole}</span> },
    status: {
      rendu: editable(
        "status",
        "status",
        (d) => <Statut statut={d.status} />,
        (d) => d.status.cle,
        { type: "choix", options: liste.options.statuts },
      ),
    },
    granted: {
      droite: true,
      rendu: editable(
        "granted",
        "granted",
        (d) => <span className="font-bold tabular-nums text-encre">{euros(d.granted_cents)}</span>,
        (d) => saisi(d.granted_cents),
        { type: "montant" },
      ),
      total: euros(liste.totaux.granted_cents),
    },
    received: montant("received_cents"),
    to_receive: montant("to_receive_cents", true),
    justified: montant("justified_cents"),
    to_justify: montant("to_justify_cents"),
    decided_on: {
      rendu: editable(
        "decided_on",
        "decided_on",
        (d) => jour(d.decided_on),
        (d) => d.decided_on ?? "",
        { type: "date" },
      ),
    },
    report: {
      rendu: editable(
        "report",
        "report_due_on",
        (d) => <Rapport d={d} />,
        (d) => d.report_due_on ?? "",
        { type: "date" },
      ),
    },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function TiroirSubside({
  id,
  modifier,
  liste,
  titre,
  aller,
  annoncer,
  onFermer,
  onSupprime,
  retour,
}: {
  id: number | null;
  modifier: boolean;
  liste: ListeSubsides;
  titre: string | null;
  aller: Aller;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprime: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const requete = useSubside(id);
  const titreId = useId();
  const formulaire = id === null || modifier;
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      {formulaire && (id === null || requete.data) ? (
        <Formulaire
          fiche={id === null ? null : requete.data!}
          liste={liste}
          titreId={titreId}
          onFermer={onFermer}
          onAnnuler={() => (id === null ? onFermer() : aller({ piece: String(id) }))}
          onEnregistre={(fiche, message) => {
            annoncer(message);
            aller({ piece: String(fiche.id) });
          }}
        />
      ) : requete.data ? (
        <Fiche fiche={requete.data} titreId={titreId} aller={aller} annoncer={annoncer} onFermer={onFermer} onSupprime={() => onSupprime(requete.data!.id)} />
      ) : (
        <ChargementFiche
          titreId={titreId}
          titre={titre ?? "Subside"}
          erreur={requete.isError ? "Impossible de charger ce subside." : null}
          onFermer={onFermer}
        />
      )}
    </Tiroir>
  );
}

function Fiche({
  fiche,
  titreId,
  aller,
  annoncer,
  onFermer,
  onSupprime,
}: {
  fiche: FicheSubside;
  titreId: string;
  aller: Aller;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprime: () => void;
}) {
  const titre = useTitreFiche();
  const nb = fiche.tranches.length + fiche.depenses.length;
  const confirmation =
    nb === 0
      ? "Supprimer ce subside ? Aucune pièce n'y est reliée."
      : nb === 1
        ? "Supprimer ce subside ? La pièce reliée reste en compta, sans subside."
        : `Supprimer ce subside ? Les ${nb} pièces reliées restent en compta, sans subside.`;
  const dt = "text-xs font-bold text-texte-discret";
  const faits: [string, ReactNode][] = [
    ["Décision", jour(fiche.decided_on)],
    ["Période couverte", fiche.period_starts_on && fiche.period_ends_on ? `du ${jour(fiche.period_starts_on)} au ${jour(fiche.period_ends_on)}` : null],
    // Le projet financé s'ouvre, comme le lien de la fiche v1.
    ["Projet", fiche.project ? <Link to={`/projets/${fiche.project.id}`} className={`inline-flex min-h-11 items-center ${lien}`}>{fiche.project.name}</Link> : null],
    ["Pôle", fiche.pole],
    ["Structure", fiche.structure.nom],
  ];
  return (
    <article className="flex flex-col" data-testid="fiche-subside">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          <Statut statut={fiche.status} />
          <span className="min-w-0 truncate">{[fiche.funder, fiche.reference].filter(Boolean).join(" · ")}</span>
          <span className="ml-auto">
            <Fermer onFermer={onFermer} />
          </span>
        </div>
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {fiche.title}
        </h2>
        <div className="mt-3">
          <button
            type="button"
            onClick={() => aller({ piece: String(fiche.id), mode: "modifier" })}
            className={`${bouton} bg-encre text-white hover:bg-encre-douce`}
          >
            Modifier
          </button>
        </div>
      </header>
      <div className="flex flex-col gap-6 px-6 py-5">
        <dl className="m-0 grid grid-cols-2 gap-3" data-testid="chiffres">
          {(
            [
              ["Accordé", fiche.granted_cents, null],
              ["Reçu", fiche.received_cents, fiche.announced_cents > 0 ? `+ ${euros(fiche.announced_cents)} annoncés` : null],
              ["À recevoir", fiche.to_receive_cents, null],
              ["Dépenses justifiées", fiche.justified_cents, `${euros(fiche.to_justify_cents)} restent à justifier`],
            ] as [string, number, string | null][]
          ).map(([libelle, cents, aide]) => (
            <div key={libelle} className="rounded-2xl border border-encre/10 bg-white p-3">
              <dt className={dt}>{libelle}</dt>
              <dd className="m-0 mt-1 text-xl font-black tabular-nums text-encre">{euros(cents)}</dd>
              {aide && <dd className="m-0 text-xs text-texte-discret">{aide}</dd>}
            </div>
          ))}
        </dl>
        <dl className="m-0 grid gap-x-6 gap-y-2 text-sm sm:grid-cols-2" data-testid="faits">
          {faits
            .filter(([, v]) => v)
            .map(([libelle, valeur]) => (
              <div key={libelle}>
                <dt className={dt}>{libelle}</dt>
                <dd className="m-0 text-encre">{valeur}</dd>
              </div>
            ))}
          <div>
            <dt className={dt}>Justification</dt>
            <dd className="m-0">{fiche.report ? <Rapport d={fiche} /> : <span className="text-texte-discret">Pas d'échéance</span>}</dd>
          </div>
        </dl>
        {fiche.notes && <p className="m-0 whitespace-pre-line text-sm text-encre-douce">{fiche.notes}</p>}
        <PiecesReliees fiche={fiche} sorte="tranches" annoncer={annoncer} />
        <PiecesReliees fiche={fiche} sorte="depenses" annoncer={annoncer} />
        <Suppression
          ecran={ECRAN}
          fiche={{ id: fiche.id, libelle: fiche.title, suppression: { possible: true, motif_requis: false, refus: null } }}
          supprimer={(id) => supprimerSubside(id)}
          explication={confirmation}
          annoncer={annoncer}
          onSupprimee={onSupprime}
        />
      </div>
    </article>
  );
}

// Les tranches ou les dépenses reliées, Détacher sur chacune, et le geste qui
// en relie d'autres (les pièces de la structure, sans subside, comme la v1).
function PiecesReliees({ fiche, sorte, annoncer }: { fiche: FicheSubside; sorte: SorteSubside; annoncer: (texte: string) => void }) {
  const client = useQueryClient();
  const s = SORTES[sorte];
  const pieces = fiche[sorte];
  const candidats = fiche.candidats[sorte];
  const id = useId();
  // Le geste ouvert : détacher une pièce, ou relier.
  const [geste, setGeste] = useState<number | "relier" | null>(null);
  const [retour, setRetour] = useState<number | "relier" | null>(null);
  const [coches, setCoches] = useState<number[]>([]);
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nbRefus, setNbRefus] = useState(0);
  const boutons = useRef<Record<string, HTMLButtonElement | null>>({});
  const titre = useRef<HTMLHeadingElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const confirmer = useRef<HTMLButtonElement>(null);
  const premiere = useRef<HTMLInputElement>(null);

  // Ouvert : le focus va à « Détacher » (une confirmation sans champ), ou à la
  // première case à cocher.
  useEffect(() => {
    if (geste === "relier") premiere.current?.focus();
    else if (geste !== null) confirmer.current?.focus();
  }, [geste]);
  // Refermé : au bouton qui l'avait ouvert s'il est encore là, sinon au titre de la section.
  useEffect(() => {
    if (geste !== null || retour === null) return;
    const b = boutons.current[String(retour)];
    (b?.isConnected ? b : titre.current)?.focus();
    setRetour(null);
  }, [geste, retour, fiche]);
  useEffect(() => {
    if (nbRefus) alerte.current?.focus();
  }, [nbRefus]);

  const refermer = (g: number | "relier") => {
    setGeste(null);
    setRetour(g);
    setCoches([]);
  };
  // `garder` : un geste en partie réussi garde l'annonce de ce qui a abouti.
  const refuser = (message: string, garder = false) => {
    if (!garder) annoncer("");
    setErreur(message);
    setNbRefus((n) => n + 1);
  };
  const agir = async (
    g: number | "relier",
    action: () => Promise<{ subside: FicheSubside; message: string; refus?: { nom: string; messages: string[] }[] }>,
  ) => {
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    try {
      const r = await action();
      client.setQueryData(["administratif", "subside", fiche.id], r.subside);
      void client.invalidateQueries({ queryKey: ["administratif", "subsides"] });
      void client.invalidateQueries({ queryKey: ["administratif", sorte === "tranches" ? "recettes" : "depenses"] });
      annoncer(r.message);
      refermer(g);
      // En partie relié : l'alerte (qui prend le focus) redit ce qui a abouti
      // avant ce qui a été refusé.
      if (r.refus?.length) refuser(`${r.message} ${r.refus.map((x) => `${x.nom} : ${x.messages.join(" ")}`).join(" ")}`, true);
    } catch (e) {
      refuser(messageRefus(refusDe(e), "L'opération n'a pas abouti. Réessaie."));
    } finally {
      setEnvoi(false);
    }
  };
  const relier = (e: FormEvent) => {
    e.preventDefault();
    if (!coches.length) return refuser("Coche au moins une pièce à relier.");
    void agir("relier", () => relierPieces(fiche.id, sorte, coches));
  };
  const ligne = (p: PieceSubside) => (
    <>
      <span className="tabular-nums text-encre-douce">{jour(p.date)}</span> <span className="text-encre">{p.nom}</span>{" "}
      <span className="font-mono text-xs text-texte-discret">{p.reference}</span>
    </>
  );

  return (
    <section aria-labelledby={`${id}-titre`} data-testid={`pieces-${sorte}`}>
      <h3 id={`${id}-titre`} ref={titre} tabIndex={-1} className="m-0 text-sm font-black text-encre focus:outline-none">
        {s.titre}
      </h3>
      <p className="m-0 mt-1 text-xs text-texte-discret">{s.aide}</p>
      {erreur && (
        <p
          key={nbRefus}
          ref={alerte}
          tabIndex={-1}
          role="alert"
          className="m-0 mt-2 rounded-xl bg-tuile-rose px-3 py-2 text-sm text-ton-erreur focus:outline-none"
          data-testid="erreur-pieces"
        >
          {erreur}
        </p>
      )}
      {pieces.length === 0 ? (
        <p className="m-0 mt-2 text-sm text-texte-discret">{s.vide}</p>
      ) : (
        <ul className="m-0 mt-2 list-none divide-y divide-encre/7 rounded-2xl border border-encre/10 p-0">
          {pieces.map((p) => (
            <li key={p.id} className="flex flex-col gap-2 px-3 py-2 text-sm" data-testid="piece-reliee">
              <div className="flex items-start justify-between gap-3">
                <span className="min-w-0">
                  <span className="tabular-nums text-encre-douce">{jour(p.date)}</span>{" "}
                  <Link to={`${s.ecran}?piece=${p.id}`} className={`inline-flex min-h-11 items-center ${lien}`}>
                    {p.nom}
                  </Link>{" "}
                  <span className="font-mono text-xs text-texte-discret">{p.reference}</span>
                  {p.recue === false && <span className="ml-1 rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-bold text-ton-attention">annoncée</span>}
                  {p.rubrique_subsides === false && <span className="ml-1 block text-xs text-ton-erreur">rubrique légale autre que « subsides »</span>}
                </span>
                <span className="flex flex-none items-center gap-1">
                  <span className="tabular-nums text-encre">{euros(p.montant_cents)}</span>
                  {geste !== p.id && (
                    <button
                      type="button"
                      ref={(b) => {
                        boutons.current[String(p.id)] = b;
                      }}
                      aria-label={`Détacher « ${p.nom} » du subside`}
                      onClick={() => {
                        setErreur(null);
                        setGeste(p.id);
                      }}
                      className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-texte-discret hover:bg-tuile-rose hover:text-alerte ${focus}`}
                    >
                      <span aria-hidden="true" className="text-lg leading-none">
                        ×
                      </span>
                    </button>
                  )}
                </span>
              </div>
              {geste === p.id && (
                <div className="flex flex-col gap-2 rounded-xl bg-tuile-rose p-3" data-testid="confirmer-detacher">
                  <p className="m-0 text-sm text-encre">Détacher « {p.nom} » du subside ? La pièce reste en compta.</p>
                  <div className="flex flex-wrap gap-2">
                    <button
                      ref={confirmer}
                      type="button"
                      aria-disabled={envoi || undefined}
                      onClick={() => void agir(p.id, () => detacherPiece(fiche.id, sorte, p.id))}
                      className={`${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}
                    >
                      {envoi ? "Détachement…" : "Détacher"}
                    </button>
                    <button type="button" onClick={() => refermer(p.id)} className={secondaire}>
                      Annuler
                    </button>
                  </div>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}
      {candidats.length > 0 &&
        (geste === "relier" ? (
          <form onSubmit={relier} noValidate className="mt-3 flex flex-col gap-3" data-testid={`relier-${sorte}`}>
            <fieldset className="m-0 border-0 p-0">
              <legend className="mb-2 text-xs font-bold text-texte-discret">{s.legende}</legend>
              <ul className="m-0 max-h-80 list-none overflow-y-auto rounded-2xl border border-encre/10 p-0">
                {candidats.map((p, i) => (
                  <li key={p.id} className="border-b border-encre/7 last:border-0">
                    <label className="flex min-h-11 cursor-pointer items-center gap-3 px-3 py-2 text-sm">
                      <input
                        ref={i === 0 ? premiere : undefined}
                        type="checkbox"
                        checked={coches.includes(p.id)}
                        onChange={(e) => setCoches((c) => (e.target.checked ? [...c, p.id] : c.filter((x) => x !== p.id)))}
                        className={`h-5 w-5 flex-none ${focus}`}
                      />
                      <span className="min-w-0 flex-1">
                        {ligne(p)}
                        {(p.categorie || p.rubrique_subsides) && (
                          <span className="block text-xs text-texte-discret">
                            {[p.categorie, p.rubrique_subsides ? "rubrique subsides" : null].filter(Boolean).join(" · ")}
                          </span>
                        )}
                      </span>
                      <span className="flex-none tabular-nums text-encre">{euros(p.montant_cents)}</span>
                    </label>
                  </li>
                ))}
              </ul>
            </fieldset>
            <div className="flex flex-wrap gap-2">
              <button
                type="submit"
                aria-disabled={envoi || undefined}
                className={`${bouton} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`}
              >
                {envoi ? "Envoi…" : "Relier au subside"}
              </button>
              <button type="button" onClick={() => refermer("relier")} className={secondaire}>
                Annuler
              </button>
            </div>
          </form>
        ) : (
          <button
            type="button"
            ref={(b) => {
              boutons.current.relier = b;
            }}
            onClick={() => {
              setErreur(null);
              setGeste("relier");
            }}
            className={`mt-2 inline-flex min-h-11 items-center text-sm ${lien}`}
          >
            {s.relier}
          </button>
        ))}
    </section>
  );
}

// ── Le formulaire ────────────────────────────────────────────────────────────

// Les champs du modèle, dans l'ordre du formulaire (le premier en faute prend le focus).
const ORDRE = ["title", "granted_euros", "decided_on", "period_starts_on", "period_ends_on", "report_due_on", "reported_on"] as const;
type ChampForm = (typeof ORDRE)[number];
const ALIAS: Record<string, ChampForm> = { granted_cents: "granted_euros" };

function Formulaire({
  fiche,
  liste,
  titreId,
  onFermer,
  onAnnuler,
  onEnregistre,
}: {
  fiche: FicheSubside | null;
  liste: ListeSubsides;
  titreId: string;
  onFermer: () => void;
  onAnnuler: () => void;
  onEnregistre: (fiche: FicheSubside, message: string) => void;
}) {
  const client = useQueryClient();
  const titre = useTitreFiche();
  const id = useId();
  const structure = liste.contexte.structure?.id ?? liste.options.structures[0]?.id ?? null;
  const [v, setV] = useState<SaisieSubside>(() => ({
    title: fiche?.title ?? "",
    structure_id: String(fiche?.structure.id ?? structure ?? ""),
    funder_id: fiche?.funder_id ? String(fiche.funder_id) : "",
    funder_name: fiche && !fiche.funder_id ? (fiche.funder_name ?? "") : "",
    reference: fiche?.reference ?? "",
    status: fiche?.status.cle ?? "granted",
    granted_euros: fiche && fiche.granted_cents > 0 ? saisi(fiche.granted_cents) : "",
    decided_on: fiche?.decided_on ?? "",
    period_starts_on: fiche?.period_starts_on ?? "",
    period_ends_on: fiche?.period_ends_on ?? "",
    report_due_on: fiche?.report_due_on ?? "",
    reported_on: fiche?.reported_on ?? "",
    project_id: fiche?.project_id ? String(fiche.project_id) : "",
    pole_id: fiche?.pole_id ? String(fiche.pole_id) : "",
    notes: fiche?.notes ?? "",
  }));
  const [libelles, setLibelles] = useState({ funder: fiche?.funder_id ? fiche.funder : null, project: fiche?.project?.name ?? null });
  const [envoi, setEnvoi] = useState(false);
  const [erreurs, setErreurs] = useState<Partial<Record<ChampForm, string>>>({});
  const [general, setGeneral] = useState<string | null>(null);
  const [refus, setRefus] = useState(0);
  const [annonce, setAnnonce] = useState("");
  const champs = useRef<Partial<Record<ChampForm, HTMLInputElement | null>>>({});
  const resume = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (!refus) return;
    const premier = ORDRE.find((c) => erreurs[c] && champs.current[c]?.isConnected);
    (premier ? champs.current[premier] : resume.current)?.focus();
  }, [refus]); // eslint-disable-line react-hooks/exhaustive-deps

  const poser = (cle: keyof SaisieSubside, valeur: string) => setV((x) => ({ ...x, [cle]: valeur }));
  const refuser = (parChamp: Partial<Record<ChampForm, string>>, autres: string | null) => {
    setErreurs(parChamp);
    setGeneral(autres);
    const tout = [...ORDRE.flatMap((c) => (parChamp[c] ? [parChamp[c]] : [])), ...(autres ? [autres] : [])].join(" ");
    // Une espace insécable alterne : un même refus redit se réannonce.
    setAnnonce((a) => (a.endsWith(" ") ? tout : `${tout} `));
    setRefus((n) => n + 1);
  };

  const envoyer = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    if (!v.title.trim()) return refuser({ title: "Indique l'intitulé." }, null);
    setEnvoi(true);
    try {
      const r = fiche ? await modifierSubside(fiche.id, v) : await creerSubside(v);
      client.setQueryData(["administratif", "subside", r.subside.id], r.subside);
      void client.invalidateQueries({ queryKey: ["administratif", "subsides"] });
      onEnregistre(r.subside, r.message);
    } catch (err) {
      const r = refusDe(err);
      if (r.code !== "invalid") return refuser({}, messageRefus(r));
      const parChamp: Partial<Record<ChampForm, string>> = {};
      const autres: string[] = [];
      for (const [cle, messages] of Object.entries(r.champs ?? {})) {
        const c = ALIAS[cle] ?? (ORDRE as readonly string[]).find((x) => x === cle);
        if (c) parChamp[c as ChampForm] = [parChamp[c as ChampForm], ...messages].filter(Boolean).join(" ");
        else autres.push(...messages);
      }
      refuser(parChamp, autres.length ? autres.join(" ") : Object.keys(parChamp).length ? null : messageRefus(r));
    } finally {
      setEnvoi(false);
    }
  };

  const proprietes = (c: ChampForm) => ({
    ref: (el: HTMLInputElement | null) => {
      champs.current[c] = el;
    },
    value: v[c],
    onChange: (e: { target: { value: string } }) => poser(c, e.target.value),
    "aria-invalid": erreurs[c] ? true : undefined,
    "aria-describedby": erreurs[c] ? `${id}-${c}` : undefined,
    className: `${champ} ${erreurs[c] ? "border-alerte" : "border-filet-champ"}`,
  });
  const message = (c: ChampForm) =>
    erreurs[c] ? (
      <span id={`${id}-${c}`} className="text-xs font-normal text-alerte">
        {erreurs[c]}
      </span>
    ) : null;
  const date = (c: ChampForm, libelle: string) => (
    <label className={etiquette}>
      {libelle}
      <input type="date" {...proprietes(c)} />
      {message(c)}
    </label>
  );

  return (
    <form noValidate onSubmit={(e) => void envoyer(e)} className="flex flex-col gap-4 p-6" data-testid="formulaire-subside">
      <div className="flex items-start justify-between gap-2">
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          {fiche ? `Modifier « ${fiche.title} »` : "Nouveau subside"}
        </h2>
        <Fermer onFermer={onFermer} />
      </div>
      <p className="m-0 text-xs text-texte-discret">La décision d'octroi : qui, combien, pour quelle période, et quand rendre la justification.</p>
      <p className="sr-only" aria-live="assertive" data-testid="annonce-refus">
        {annonce}
      </p>
      {general && (
        <p ref={resume} tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm text-ton-erreur focus:outline-none" data-testid="erreur-subside">
          {general}
        </p>
      )}
      <label className={etiquette}>
        Intitulé
        <input type="text" placeholder="ex. Appel à projets Biodiversité 2026" {...proprietes("title")} />
        {message("title")}
      </label>
      <div className="flex flex-col gap-1">
        <span className="text-xs font-bold text-texte-discret">Pouvoir subsidiant</span>
        <ChoixCherche
          valeur={v.funder_id}
          libelle={libelles.funder}
          chercher={chercherContacts}
          vide="Aucun contact"
          etiquette="Pouvoir subsidiant"
          onChoisir={(cle, libelle) => {
            setV((x) => ({ ...x, funder_id: cle, funder_name: cle ? "" : x.funder_name }));
            setLibelles((l) => ({ ...l, funder: libelle }));
          }}
        />
      </div>
      {!v.funder_id && (
        <label className={etiquette}>
          Nom du pouvoir subsidiant (s'il n'est pas dans les contacts)
          <input type="text" value={v.funder_name} onChange={(e) => poser("funder_name", e.target.value)} className={`${champ} border-filet-champ`} />
        </label>
      )}
      <div className="grid gap-4 sm:grid-cols-2">
        <label className={etiquette}>
          Référence du dossier
          <input
            type="text"
            value={v.reference}
            placeholder="ex. SPW-ARNE/2026/123"
            onChange={(e) => poser("reference", e.target.value)}
            className={`${champ} border-filet-champ`}
          />
        </label>
        {liste.options.structures.length > 1 && (
          <label className={etiquette}>
            Structure
            <select value={v.structure_id} onChange={(e) => poser("structure_id", e.target.value)} className={`${champ} border-filet-champ`}>
              {liste.options.structures.map((s) => (
                <option key={s.id} value={String(s.id)}>
                  {s.nom}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className={etiquette}>
          État
          <select value={v.status} onChange={(e) => poser("status", e.target.value)} className={`${champ} border-filet-champ`}>
            {liste.options.statuts.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
        <label className={etiquette}>
          Montant accordé (€)
          <input type="text" inputMode="decimal" placeholder="0" {...proprietes("granted_euros")} />
          {message("granted_euros")}
        </label>
        {date("decided_on", "Date de la décision")}
        {date("period_starts_on", "Début de la période couverte")}
        {date("period_ends_on", "Fin de la période couverte")}
        {date("report_due_on", "Justification à rendre pour le")}
        {date("reported_on", "Justification rendue le")}
      </div>
      <div className="flex flex-col gap-1">
        <span className="text-xs font-bold text-texte-discret">Projet financé</span>
        <ChoixCherche
          valeur={v.project_id}
          libelle={libelles.project}
          chercher={(q, signal) => chercherProjets(q, signal)}
          vide="Aucun"
          etiquette="Projet financé"
          onChoisir={(cle, libelle) => {
            poser("project_id", cle);
            setLibelles((l) => ({ ...l, project: libelle }));
          }}
        />
      </div>
      <label className={etiquette}>
        Pôle
        <select value={v.pole_id} onChange={(e) => poser("pole_id", e.target.value)} className={`${champ} border-filet-champ`}>
          <option value="">Aucun</option>
          {liste.options.poles.map((o) => (
            <option key={o.cle} value={o.cle}>
              {o.libelle}
            </option>
          ))}
        </select>
      </label>
      <label className={etiquette}>
        Notes
        <textarea
          rows={3}
          value={v.notes}
          placeholder="Conditions, dépenses éligibles, contact chez le bailleur…"
          onChange={(e) => poser("notes", e.target.value)}
          className={`min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 py-2 text-[15px] font-normal text-encre ${focus}`}
        />
      </label>
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`}>
          {envoi ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}
