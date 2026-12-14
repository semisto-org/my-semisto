import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import { chercherProjets, euros, lireFiltresRetenus, retenirFiltres, type ListeMemorisee, messageRefus, refusDe, type Colonnes, type EvenementJournal, type ExerciceClos, type JustificatifLigne, type ListePieces } from "../../api/administratif";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CelluleEditable, type Editeur, type Valeur } from "./CelluleEditable";
import { ChoixCherche } from "./ChoixCherche";
import { LogoCompte, nomsDesComptes } from "./LogoCompte";

// Ce que les écrans de pièces d'Administratif (Dépenses, Recettes) partagent :
// l'adresse de l'écran (filtres et tiroir dans les paramètres), les onglets de
// statut, les filtres de la v1, la liste vide, la colonne Pièce, l'édition des
// cellules et le retour du focus quand une rangée quitte la liste, et dans le
// tiroir : Fermer, les mouvements rapprochés, le journal et la suppression.

// Comment un écran nomme ses pièces (les deux sont au féminin).
export type Ecran = {
  // L'adresse de l'écran dans l'application (« /administratif/depenses »).
  base: string;
  // « dépense », « dépenses », « Dépense ».
  singulier: string;
  pluriel: string;
  Nom: string;
  // L'indice du champ de recherche.
  recherche: string;
  // La liste vide d'un hub qui n'a encore aucune pièce.
  vide: string;
  // « mouvement » : « le », « supprimé ».
  masculin?: boolean;
  // Le côté des ventilations, pour le filtre « Projet ventilé ».
  ventiles?: "depenses" | "recettes";
  // La liste dont les filtres sont retenus d'une visite à l'autre (comme la v1).
  memoire?: ListeMemorisee;
};

// Ce que l'écran attend d'une liste : ses rangées et ses colonnes.
type ListeRangees<L> = { lignes: L[]; colonnes: Colonnes };

export const lien = `font-bold text-[var(--color-pole-heroes)] underline ${focus}`;

const versDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
export const jour = (iso: string | null) =>
  iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(versDate(iso)) : null;
// Un montant en cents, tel qu'on le retape (« 1234,5 »), pour les champs du filtre.

// L'adresse de l'écran, les paramètres changés (null ou vide : retiré).
export function avec(base: string, params: URLSearchParams, changements: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  for (const [cle, valeur] of Object.entries(changements)) {
    if (valeur === null || valeur === "") p.delete(cle);
    else p.set(cle, valeur);
  }
  const q = p.toString();
  return `${base}${q ? `?${q}` : ""}`;
}

// Le retour d'une pièce créée depuis un mouvement : le Rapprochement avec ses filtres
// (`retour=` en paramètre). Borné à un chemin du Rapprochement, jamais une adresse
// externe : tout autre valeur retombe sur le Rapprochement nu.
export const RAPPROCHEMENT = "/administratif/rapprochement";
export function retourRapprochement(params: URLSearchParams): string {
  const brut = params.get("retour") ?? "";
  const ok = brut === RAPPROCHEMENT || brut.startsWith(`${RAPPROCHEMENT}?`);
  if (!ok || brut.includes("//") || brut.includes("\\")) return RAPPROCHEMENT;
  return brut;
}

// Les filtres que la v1 retient (hors structure et exercice) et le marqueur d'une
// liste VOLONTAIREMENT sans filtre : sans lui, l'adresse nue remettrait les
// filtres retenus (v1 `Administratio::FiltresMemorises`).
export const CLES_RETENUES = ["q", "quarter", "pole_id", "project_id", "justificatif", "montant_min", "montant_max", "status"] as const;
const MARQUEUR = "filtres";

const porteFiltres = (p: URLSearchParams) => CLES_RETENUES.some((c) => p.get(c)) || p.has(MARQUEUR);

// Comme `avec`, pour une liste à mémoire : un lien qui ne porte plus aucun
// filtre le dit (`filtres=aucun`), pour qu'il ne soit pas pris pour un retour.
export function avecFiltres(ecran: Ecran, params: URLSearchParams, changements: Record<string, string | null>) {
  const base = avec(ecran.base, params, changements);
  if (!ecran.memoire) return base;
  const p = new URLSearchParams(base.split("?")[1] ?? "");
  // Dès qu'un filtre est présent, le marqueur n'a plus de raison d'être.
  if (CLES_RETENUES.some((c) => p.get(c))) return avec(ecran.base, p, { [MARQUEUR]: null });
  return avec(ecran.base, p, { [MARQUEUR]: "aucun" });
}

// La mémoire des filtres, côté React. Une adresse qui porte des filtres (ou le
// marqueur) les retient ; une adresse nue (la barre, un retour) les rétablit
// avant de lire la liste. Rend vrai quand la liste peut être lue.
export function useFiltresMemorises(liste: ListeMemorisee, actif: boolean): boolean {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const { pathname, key } = useLocation();
  const nue = !porteFiltres(params);
  const derniere = useRef<string | null>(null);
  // Chaque arrivée sur une adresse nue relit la mémoire (la clé de navigation
  // est dans la clé de requête) : une lecture gardée d'une visite précédente
  // rétablirait des filtres périmés.
  const lecture = useQuery({
    queryKey: ["administratif", "filtres", liste, key],
    queryFn: ({ signal }) => lireFiltresRetenus(liste, signal),
    enabled: actif && nue,
    staleTime: 0,
    gcTime: 0,
    retry: false,
  });
  const retenus = lecture.data;
  const quelqueChose = retenus !== undefined && Object.keys(retenus).length > 0;
  // Ce qu'on rétablit : les clés connues, non vides, sans le trimestre quand
  // l'adresse porte un exercice (un autre exercice n'a pas le même trimestre,
  // comme la v1).
  const exercice = params.get("exercice");
  const ensemble: Record<string, string> = {};
  if (retenus)
    for (const [cle, valeur] of Object.entries(retenus)) {
      if (!(CLES_RETENUES as readonly string[]).includes(cle) || !valeur) continue;
      if (cle === "quarter" && exercice) continue;
      ensemble[cle] = valeur;
    }
  const aRetablir = nue && lecture.isSuccess && Object.keys(ensemble).length > 0;
  // Quelque chose était retenu mais rien ne se rétablit : la mémoire est vidée.
  const aOublier = nue && lecture.isSuccess && quelqueChose && !aRetablir;

  useEffect(() => {
    if (!aRetablir) return;
    const p = new URLSearchParams(params);
    for (const [cle, valeur] of Object.entries(ensemble)) p.set(cle, valeur);
    // L'adresse rétablie porte l'ensemble réduit : le PUT ci-dessous le retient.
    naviguer(`${pathname}?${p.toString()}`, { replace: true });
  }, [aRetablir, key]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (!aOublier) return;
    derniere.current = "{}";
    retenirFiltres(liste, {}).catch(() => undefined);
  }, [aOublier, key]); // eslint-disable-line react-hooks/exhaustive-deps

  const lues = JSON.stringify(Object.fromEntries(CLES_RETENUES.filter((c) => params.get(c)).map((c) => [c, params.get(c)])));
  useEffect(() => {
    if (!actif || nue || derniere.current === lues) return;
    derniere.current = lues;
    retenirFiltres(liste, JSON.parse(lues) as Record<string, string>).catch(() => undefined);
  }, [actif, nue, lues, liste]);

  if (!actif) return false;
  if (!nue) return true;
  // Adresse nue : on attend la mémoire ; une erreur de lecture ne bloque pas la liste.
  return (lecture.isSuccess && !aRetablir) || lecture.isError;
}

// La rangée voisine (la suivante, sinon la précédente) d'une pièce qui quitte la liste.
export function voisine(lignes: { id: number }[], id: number): number | null {
  const i = lignes.findIndex((r) => r.id === id);
  if (i < 0) return null;
  return (lignes[i + 1] ?? lignes[i - 1])?.id ?? null;
}

// Le lien d'ouverture d'une rangée, sinon le titre de l'écran.
export function lienDeRangee(id: number | null): HTMLElement | null {
  const lien = id === null ? null : document.querySelector<HTMLElement>(`tr[data-cle="${id}"] [data-ouvre-tiroir]`);
  return lien ?? document.querySelector<HTMLElement>("main h1");
}

// ── L'édition du tableau ─────────────────────────────────────────────────────

export type Cellules<L, O> = {
  edition: { id: number; champ: string } | null;
  options: O | null;
  ouvrir: (id: number, champ: string) => void;
  fermer: () => void;
  enregistrer: (d: L, champ: string, colonne: string, valeur: Valeur) => Promise<unknown>;
};

// L'état d'un tableau de pièces : la cellule ouverte, l'annonce, l'écriture
// d'une cellule (la rangée à jour tout de suite, les totaux relus derrière),
// et le focus quand une pièce quitte la liste (sortie du filtre par une
// cellule, ou supprimée depuis le tiroir) : à sa voisine, sinon au titre.
export function useTableauPieces<L extends { id: number; name?: string | null }>({
  ecran,
  liste,
  cle,
  cleFiche,
  enregistrerChamp,
  nom = (l) => l.name ?? null,
}: {
  ecran: Ecran;
  liste: ListeRangees<L> | undefined;
  // Le nom d'une rangée dans les annonces (le libellé, le tiers…).
  nom?: (l: L) => string | null;
  // La clé des listes (« depenses ») et de la fiche (« depense ») dans le cache.
  cle: string;
  cleFiche: string;
  enregistrerChamp: (id: number, champ: string, valeur: Valeur) => Promise<L>;
}) {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const client = useQueryClient();
  const [annonce, setAnnonce] = useState("");
  const [edition, setEdition] = useState<{ id: number; champ: string } | null>(null);
  // Les listes des cellules éditables (statuts, taux, contacts…) : chargées à
  // la première ouverture d'une cellule, puis gardées.
  const [listes, setListes] = useState(false);
  // Une pièce sortie du filtre par une cellule : le focus va à sa voisine une
  // fois la liste redessinée sans elle (pas avant : sa rangée, encore là,
  // emporterait le focus en disparaissant).
  const [sortie, setSortie] = useState<{ id: number; cible: number | null } | null>(null);
  useEffect(() => {
    if (!sortie || document.querySelector(`tr[data-cle="${sortie.id}"]`)) return;
    lienDeRangee(sortie.cible)?.focus();
    setSortie(null);
  }, [sortie, liste]);
  // Après une suppression, le focus va à la rangée voisine (lu par le tiroir
  // à sa fermeture) ; undefined : l'ouvreur, comme d'habitude.
  const retourApres = useRef<number | null | undefined>(undefined);
  const cleListes = ["administratif", cle];

  // « J » et « K » passent à la pièce suivante et à la précédente quand le
  // tiroir en montre une (comme en v1) ; jamais pendant une saisie ni avec un
  // modificateur. Le focus reste là où il est : le tiroir change de pièce.
  const ouverte = Number(params.get("piece")) || null;
  const lignes = liste?.lignes;
  useEffect(() => {
    if (!ouverte || !lignes || params.get("mode")) return;
    const touche = (e: KeyboardEvent) => {
      if (e.defaultPrevented || e.repeat || e.metaKey || e.ctrlKey || e.altKey || (e.key !== "j" && e.key !== "k")) return;
      const cible = e.target as HTMLElement | null;
      // Jamais pendant une saisie, ni dans un formulaire (la confirmation d'une
      // suppression en est un : changer de pièce l'abandonnerait).
      if (cible?.isContentEditable || cible?.closest("input, textarea, select, form, [contenteditable=''], [contenteditable=true], [role=combobox]")) return;
      const i = lignes.findIndex((r) => r.id === ouverte);
      const voisin = lignes[i + (e.key === "j" ? 1 : -1)];
      if (i < 0 || !voisin) return;
      e.preventDefault();
      naviguer(avec(ecran.base, params, { piece: String(voisin.id), mode: null, dupliquer: null }), { replace: true });
    };
    document.addEventListener("keydown", touche);
    return () => document.removeEventListener("keydown", touche);
  }, [ouverte, lignes, params, naviguer, ecran.base]);

  // Le choix de colonnes suit tout de suite, sans relire la liste.
  const poserColonnes = (c: Colonnes) => client.setQueriesData<ListeRangees<L>>({ queryKey: cleListes }, (d) => (d ? { ...d, colonnes: c } : d));
  const fermerTiroir = () => naviguer(avec(ecran.base, params, { piece: null, mode: null, dupliquer: null, depuis: null }), { replace: true });

  const cellule: Omit<Cellules<L, never>, "options"> = {
    edition,
    ouvrir: (id, champ) => {
      setListes(true);
      setAnnonce("");
      setEdition({ id, champ });
    },
    fermer: () => setEdition(null),
    enregistrer: (d, champ, colonne, valeur) => {
      const avant = liste?.lignes ?? [];
      return enregistrerChamp(d.id, champ, valeur).then((ligne) => {
        client.setQueriesData<ListeRangees<L>>({ queryKey: cleListes }, (x) => (x ? { ...x, lignes: x.lignes.map((r) => (r.id === ligne.id ? ligne : r)) } : x));
        client.invalidateQueries({ queryKey: ["administratif", cleFiche, d.id] });
        const texte = `Modification enregistrée (${colonne.toLowerCase()}) pour « ${nom(ligne) ?? "Sans libellé"} ».`;
        // Les totaux et les onglets se relisent. Une pièce qui ne correspond
        // plus au filtre quitte la liste : le focus passe à la rangée voisine,
        // sinon au titre, et l'écran le dit.
        return client.invalidateQueries({ queryKey: cleListes }).then(() => {
          const reste = client.getQueriesData<ListeRangees<L>>({ queryKey: cleListes, type: "active" }).some(([, x]) => x?.lignes.some((r) => r.id === ligne.id));
          if (reste) return setAnnonce(texte);
          setAnnonce(`${texte} ${ecran.masculin ? "Il" : "Elle"} ne correspond plus au filtre et quitte la liste.`);
          setSortie({ id: ligne.id, cible: voisine(avant, ligne.id) });
        });
      });
    },
  };

  // La pièce supprimée quitte la liste tout de suite ; le tiroir se ferme et
  // rend le focus à sa voisine.
  const supprimee = (id: number) => {
    retourApres.current = voisine(liste?.lignes ?? [], id);
    client.setQueriesData<ListeRangees<L>>({ queryKey: cleListes }, (x) => (x ? { ...x, lignes: x.lignes.filter((r) => r.id !== id) } : x));
    fermerTiroir();
  };
  const retour = () => {
    const cible = retourApres.current;
    if (cible === undefined) return null;
    retourApres.current = undefined;
    return lienDeRangee(cible);
  };

  return { annonce, setAnnonce, listes, cellule, poserColonnes, fermerTiroir, supprimee, retour };
}

// Fabrique les cellules éditables d'un tableau : le champ de la liste blanche
// v1, l'éditeur, et la raison quand la cellule est figée (plusieurs taux,
// plusieurs projets), dite en texte.
export function editables<L extends { id: number; cloture?: ExerciceClos | null }>(libelles: Record<string, string>, cellule: Omit<Cellules<L, unknown>, "options">) {
  const libelle = (c: string) => libelles[c] ?? c;
  return (
    colonne: string,
    champ: string,
    affichage: (d: L) => ReactNode,
    valeur: (d: L) => Valeur,
    editeur: Editeur | null,
    {
      figee,
      declencheur,
      libelle: libelleDe,
    }: {
      figee?: (d: L) => string | null;
      declencheur?: "crayon";
      // Le libellé de la valeur, pour un éditeur « recherche » (le nom du client).
      libelle?: (d: L) => string | null;
    } = {},
  ) =>
    (d: L) => {
      // Une pièce d'un exercice clôturé : seuls les champs libres se modifient
      // (v1 `_cellule_editable` : `FISCAL_FREE_ATTRIBUTES`, infobulle « Exercice X clôturé »).
      const libre = champ === "pole_ids" ? "pole_id" : champ;
      const raison = (d.cloture && !d.cloture.libres.includes(libre) ? `Exercice ${d.cloture.exercice} clôturé : ce champ est figé` : null) ?? figee?.(d);
      if (raison)
        return (
          <span className="min-w-0 truncate" title={raison}>
            {affichage(d)}
            <span className="sr-only"> ({raison})</span>
          </span>
        );
      return (
        <CelluleEditable
          colonne={libelle(colonne)}
          affichage={affichage(d)}
          valeur={valeur(d)}
          editeur={editeur}
          declencheur={declencheur}
          libelleValeur={libelleDe?.(d) ?? null}
          ouvert={cellule.edition?.id === d.id && cellule.edition.champ === champ}
          onOuvrir={() => cellule.ouvrir(d.id, champ)}
          onFermer={cellule.fermer}
          onEnregistrer={(v) => cellule.enregistrer(d, champ, libelle(colonne), v)}
        />
      );
    };
}

// Le libellé d'une rangée, un lien qui ouvre son tiroir.
export function LibelleOuvrant({ to, nom }: { to: string; nom: string | null }) {
  return (
    <Link
      to={to}
      className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-[var(--color-pole-heroes)] ${focus}`}
    >
      {nom ?? "Sans libellé"}
    </Link>
  );
}

// Le bouton de rangée « Ouvrir le détail » (la cible du focus quand une
// rangée voisine quitte la liste).
export function OuvrirDetail({ to, nom }: { to: string; nom: string | null }) {
  return (
    <Link
      to={to}
      data-ouvre-tiroir=""
      title="Ouvrir le détail"
      className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste hover:text-encre ${focus}`}
    >
      <IconePanneau />
      <span className="sr-only">Ouvrir le détail de « {nom ?? "Sans libellé"} »</span>
    </Link>
  );
}

// ── Onglets, filtres, liste vide ─────────────────────────────────────────────

export function Onglets({ ecran, liste }: { ecran: Ecran; liste: Pick<ListePieces<unknown>, "onglets"> & { filtres: { status: string | null } } }) {
  const [params] = useSearchParams();
  return (
    <nav aria-label={`Statut des ${ecran.pluriel}`} className="-mx-1 overflow-x-auto px-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {liste.onglets.map((o) => {
          const courant = (o.cle ?? null) === (liste.filtres.status ?? null);
          return (
            <li key={o.cle ?? "tous"} className="flex-none">
              <Link
                to={avecFiltres(ecran, params, { status: o.cle, piece: null })}
                aria-current={courant ? "page" : undefined}
                className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  courant ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {o.libelle}{" "}
                <span className={`text-xs tabular-nums ${courant ? "text-white/80" : "text-texte-discret"}`}>{o.nombre}</span>
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

// « Réinitialiser les filtres » (des filtres ou de la liste vide) disparaît
// avec les filtres : le focus va alors au champ de recherche, à défaut au titre
// de la page. Les filtres, toujours là, s'en chargent une fois la liste relue.
const reinitialisation = { demandee: false };

const SANS_FILTRES = { q: null, quarter: null, pole_id: null, project_id: null, montant_min: null, montant_max: null, justificatif: null };

// Les filtres s'appliquent au bouton « Filtrer » (rien ne part en changeant
// une liste ; le projet se cherche) ; « Sans justificatif » est une bascule, un lien.
export function Filtres({ ecran, liste }: { ecran: Ecran; liste: ListePieces<unknown> }) {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const id = useId();
  const f = liste.filtres;
  const location = useLocation();
  // Le formulaire se lit dans l'adresse, jamais dans la réponse affichée :
  // celle-ci peut être la précédente (le temps que la nouvelle arrive), et une
  // réinitialisation y retrouverait les anciens filtres. Seul le libellé du
  // projet vient de la réponse, s'il est bien celui de l'adresse.
  const initial = () => ({
    q: params.get("q") ?? "",
    quarter: params.get("quarter") ?? "",
    pole_id: params.get("pole_id") ?? "",
    project_id: params.get("project_id") ?? "",
    projet: params.get("project_id") && params.get("project_id") === f.projet?.cle ? f.projet.libelle : null,
    montant_min: params.get("montant_min") ?? "",
    montant_max: params.get("montant_max") ?? "",
  });
  const [v, setV] = useState(initial);
  const recherche = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (!reinitialisation.demandee || f.actifs) return;
    reinitialisation.demandee = false;
    (recherche.current ?? document.querySelector<HTMLElement>("main h1"))?.focus();
  }, [f.actifs]);
  // L'adresse change (onglet, réinitialisation, retour) : le formulaire la suit.
  useEffect(() => setV(initial()), [location.search]); // eslint-disable-line react-hooks/exhaustive-deps

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    const { projet: _libelle, ...filtres } = v; // eslint-disable-line @typescript-eslint/no-unused-vars
    naviguer(avecFiltres(ecran, params, { ...filtres, piece: null }));
  };
  const champ = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
  const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
  const reinitialiser = avecFiltres(ecran, params, { ...SANS_FILTRES, piece: null });

  return (
    <form role="search" aria-label={`Filtrer les ${ecran.pluriel}`} onSubmit={envoyer} className={`${carte} grid gap-3 p-4 sm:grid-cols-2 xl:grid-cols-[2fr_1fr_1fr_1fr]`}>
      <label className={etiquette}>
        Recherche
        <input ref={recherche} type="search" name="q" value={v.q} onChange={(e) => setV({ ...v, q: e.target.value })} placeholder={ecran.recherche} className={champ} />
      </label>
      <label className={etiquette}>
        Période
        <select value={v.quarter} onChange={(e) => setV({ ...v, quarter: e.target.value })} className={champ}>
          <option value="">Tous les trimestres</option>
          {f.options.trimestres.map((o) => (
            <option key={o.cle} value={o.cle}>
              {o.libelle}
            </option>
          ))}
        </select>
      </label>
      <label className={etiquette}>
        Pôle
        <select value={v.pole_id} onChange={(e) => setV({ ...v, pole_id: e.target.value })} className={champ}>
          <option value="">Tous les pôles</option>
          {f.options.poles.map((o) => (
            <option key={o.cle} value={o.cle}>
              {o.libelle}
            </option>
          ))}
        </select>
      </label>
      {f.options.projets_ventiles ? (
        <label className={etiquette}>
          Projet ventilé
          <ChoixCherche
            valeur={v.project_id}
            libelle={v.projet}
            chercher={(q, signal) => chercherProjets(q, signal, ecran.ventiles)}
            vide="Tous les projets"
            etiquette="Projet ventilé"
            onChoisir={(cle, libelle) => setV({ ...v, project_id: cle, projet: libelle })}
            testId="filtre-projet"
          />
        </label>
      ) : (
        <span className="hidden xl:block" />
      )}
      <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0 sm:col-span-2 xl:col-span-1">
        <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">Montant TTC, en euros</legend>
        <div className="flex items-center gap-2">
          <label htmlFor={`${id}-min`} className="sr-only">
            Au moins
          </label>
          <input
            id={`${id}-min`}
            type="text"
            inputMode="decimal"
            autoComplete="off"
            placeholder="Au moins"
            value={v.montant_min}
            onChange={(e) => setV({ ...v, montant_min: e.target.value })}
            className={champ}
          />
          <span aria-hidden="true" className="text-texte-discret">
            à
          </span>
          <label htmlFor={`${id}-max`} className="sr-only">
            Au plus
          </label>
          <input
            id={`${id}-max`}
            type="text"
            inputMode="decimal"
            autoComplete="off"
            placeholder="Au plus"
            value={v.montant_max}
            onChange={(e) => setV({ ...v, montant_max: e.target.value })}
            className={champ}
          />
        </div>
      </fieldset>
      <div className="flex flex-wrap items-end gap-2 sm:col-span-2 xl:col-span-3">
        <button type="submit" className={`${bouton} bg-encre text-white`}>
          Filtrer
        </button>
        <Link
          to={avecFiltres(ecran, params, { justificatif: f.justificatif ? null : "manquant", piece: null })}
          aria-current={f.justificatif ? "true" : undefined}
          className={`${bouton} border ${f.justificatif ? "border-alerte/40 bg-tuile-rose text-ton-erreur" : "border-encre/10 bg-white text-encre"}`}
        >
          Sans justificatif{" "}
          <span className="ml-2 text-xs tabular-nums">{f.sans_justificatif}</span>
        </Link>
        {f.actifs && (
          <Link to={reinitialiser} onClick={() => (reinitialisation.demandee = true)} className={`inline-flex min-h-11 items-center px-2 text-sm ${lien}`}>
            Réinitialiser les filtres
          </Link>
        )}
      </div>
    </form>
  );
}

export function Vide({ ecran, liste }: { ecran: Ecran; liste: ListePieces<unknown> }) {
  const [params] = useSearchParams();
  const f = liste.filtres;
  const statut = liste.onglets.find((o) => o.cle && o.cle === f.status);
  const aucune = `Aucune ${ecran.singulier}`;
  const message = liste.aucune
    ? null
    : f.actifs
      ? `${aucune} ne correspond à ces filtres.`
      : statut
        ? `${aucune} « ${statut.libelle} ».`
        : liste.contexte.structure
          ? `${aucune} pour ${liste.contexte.structure.nom}.`
          : `${aucune} ne correspond à ces filtres.`;
  return (
    <div className={`${carte} p-6`} data-testid="liste-vide">
      {message ? (
        <>
          <p className="m-0 text-encre-douce">{message}</p>
          {f.actifs && (
            <Link to={avecFiltres(ecran, params, SANS_FILTRES)} onClick={() => (reinitialisation.demandee = true)} className={`mt-2 inline-flex min-h-11 items-center ${lien}`}>
              Réinitialiser les filtres
            </Link>
          )}
        </>
      ) : (
        <>
          <h2 className="m-0 text-xl font-black text-encre">{aucune}</h2>
          <p className="mb-0 mt-2 text-encre-douce">{ecran.vide}</p>
        </>
      )}
    </div>
  );
}

// ── La colonne Pièce ─────────────────────────────────────────────────────────

// Le justificatif : joint (le premier s'ouvre), manquant, interne ou pas encore
// dû ; et les mouvements rapprochés, par le logo de leur compte (Stripe,
// banque, caisse ; v1 `reconcile_cell`), qui ouvre la fiche. Tout se lit en
// texte : le nom des comptes est dans le lien, l'infobulle le répète.
export function Justificatif({ ligne, lienFiche }: { ligne: JustificatifLigne; lienFiche: string }) {
  const p = ligne.piece;
  const n = ligne.rapprochements;
  const sources = nomsDesComptes(ligne.comptes);
  const rapprochee = n === 1 ? `Rapprochée d'un mouvement${sources ? ` ${sources}` : ""}` : `Rapprochée de ${n} mouvements${sources ? ` (${sources})` : ""}`;
  return (
    <span className="flex items-center gap-2 text-xs">
      {p.etat === "present" && p.url ? (
        <a href={p.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center font-bold text-ton-succes underline ${focus}`}>
          {p.nombre > 1 ? `${p.nombre} justificatifs` : "Justificatif"}
          <span className="sr-only"> (nouvel onglet)</span>
        </a>
      ) : p.etat === "manquant" ? (
        <span className="rounded-md bg-tuile-rose px-1.5 font-bold text-ton-erreur">Manquant</span>
      ) : p.etat === "interne" ? (
        <span className="rounded-md bg-fond-vide px-1.5 font-bold text-encre-douce">
          Interne
          {p.titre && <span className="sr-only"> ({p.titre})</span>}
        </span>
      ) : (
        <span className="text-texte-discret">Pas encore dû</span>
      )}
      {n > 0 &&
        (ligne.comptes.length > 0 ? (
          <Link to={lienFiche} title={rapprochee} data-testid="rapprochement" className={`inline-flex min-h-11 items-center gap-0.5 rounded-md px-1 hover:bg-survol-liste ${focus}`}>
            <span className="flex items-center -space-x-1">
              {ligne.comptes.map((c) => (
                <LogoCompte key={c.id} compte={c} className="h-4 w-4 rounded ring-2 ring-white" />
              ))}
            </span>
            {n > 1 && (
              <span aria-hidden="true" className="font-bold tabular-nums text-encre-douce">
                ×{n}
              </span>
            )}
            <span className="sr-only">{rapprochee}</span>
          </Link>
        ) : (
          <span className="text-texte-discret">{n === 1 ? "· rapprochée" : `· ${n} mouvements`}</span>
        ))}
    </span>
  );
}

export function IconePanneau() {
  return (
    <svg aria-hidden="true" viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
      <rect x="3" y="3" width="18" height="18" rx="2" />
      <path d="M15 3v18" />
    </svg>
  );
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

export type Aller = (changements: Record<string, string | null>) => void;

export function Fermer({ onFermer }: { onFermer: () => void }) {
  return (
    <button type="button" onClick={onFermer} className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-survol-liste ${focus}`}>
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
}

// Le tiroir pendant le chargement de la fiche, ou quand elle ne se charge pas.
export function ChargementFiche({ titreId, titre, erreur, onFermer }: { titreId: string; titre: string; erreur: string | null; onFermer: () => void }) {
  return (
    <div className="flex flex-col gap-3 p-6">
      <div className="flex justify-end">
        <Fermer onFermer={onFermer} />
      </div>
      <h2 id={titreId} className="m-0 text-lg font-black text-encre">
        {titre}
      </h2>
      {erreur ? (
        <p role="alert" className="m-0">
          {erreur}
        </p>
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

// Revenu du formulaire (enregistré ou annulé), le focus n'a plus de place :
// il va au titre de la fiche.
export function useTitreFiche() {
  const titre = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    const actif = document.activeElement;
    const dlg = titre.current?.closest("dialog");
    // Le dialogue lui-même ne compte pas comme une place : le focus y tombe
    // quand le bouton qui le portait disparaît.
    if (!actif || actif === document.body || actif === dlg || !dlg?.contains(actif)) titre.current?.focus();
  }, []);
  return titre;
}

// Les justificatifs joints à la pièce ; sans justificatif, s'il est requis,
// l'écran le dit en rouge. `apres` : ce qui suit la liste (l'origine interne).
export function Justificatifs({ fiche, apres }: { fiche: { justificatifs: { id: number; nom: string; url: string; type?: string }[]; justificatif_requis: boolean }; apres?: ReactNode }) {
  return (
    <section>
      <h3 className="m-0 mb-2 text-sm font-black text-encre">Justificatif</h3>
      {fiche.justificatifs.length ? (
        <>
          <ul className="m-0 flex list-none flex-col gap-1 p-0">
            {fiche.justificatifs.map((j) => (
              <li key={j.id}>
                <a href={j.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center text-sm ${lien}`}>
                  {j.nom}
                  <span className="sr-only"> (nouvel onglet)</span>
                </a>
              </li>
            ))}
          </ul>
          <Visionneuse pieces={fiche.justificatifs} />
        </>
      ) : (
        !apres && (
          <p className={`m-0 text-sm ${fiche.justificatif_requis ? "font-bold text-ton-erreur" : "text-encre-douce"}`}>
            {fiche.justificatif_requis ? "Justificatif manquant." : "Aucun justificatif."}
          </p>
        )
      )}
      {apres}
    </section>
  );
}

// La pièce jointe en grand dans la fiche (v1 `_document_viewer`) : l'image en
// entier, le PDF dans le lecteur du navigateur, un autre type sans aperçu (le
// lien « nouvel onglet » reste au-dessus). À partir de deux pièces, des boutons
// passent de l'une à l'autre.
function Visionneuse({ pieces }: { pieces: { id: number; nom: string; url: string; type?: string }[] }) {
  const [courante, setCourante] = useState(0);
  const p = pieces[Math.min(courante, pieces.length - 1)]!;
  const image = p.type?.startsWith("image/");
  return (
    <div className="mt-2 flex flex-col overflow-hidden rounded-lg border border-encre/7 bg-fond-vide" data-testid="visionneuse">
      {pieces.length > 1 && (
        <div role="group" aria-label="Pièces jointes" className="flex flex-wrap gap-1.5 border-b border-encre/7 bg-white px-3 py-2">
          {pieces.map((q, i) => (
            <button
              key={q.id}
              type="button"
              aria-pressed={i === courante}
              aria-label={`Pièce ${i + 1} : ${q.nom}`}
              onClick={() => setCourante(i)}
              className={`inline-flex min-h-11 max-w-[12rem] items-center truncate rounded-full border px-3 text-xs font-medium ${focus} ${
                i === courante ? "border-prune bg-encre text-white" : "border-encre/10 bg-white text-encre-douce"
              }`}
            >
              Pièce {i + 1}
            </button>
          ))}
        </div>
      )}
      {image ? (
        <div className="flex max-h-[55dvh] items-center justify-center p-3">
          <img src={p.url} alt={p.nom} className="max-h-[50dvh] max-w-full object-contain" />
        </div>
      ) : p.type === "application/pdf" ? (
        <iframe src={p.url} title={p.nom} loading="lazy" className="h-[55dvh] w-full border-0" />
      ) : (
        <p className="m-0 px-4 py-6 text-center text-sm text-texte-discret">Pas d'aperçu pour ce type de fichier : ouvre-le dans un nouvel onglet.</p>
      )}
    </div>
  );
}

type FichePiece = {
  mouvements: { id: number; date: string | null; compte: string | null; libelle: string | null; montant_cents: number; url: string }[];
  soldee: boolean;
  comptes: JustificatifLigne["comptes"];
};

// Les mouvements bancaires qui soldent la pièce (v1 `_document_transactions`).
export function Mouvements({ fiche }: { fiche: FichePiece }) {
  return (
    <section>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
        <h3 className="m-0 flex items-center gap-2 text-sm font-black text-encre">
          Mouvements rapprochés
          {fiche.comptes.length > 0 && (
            <span className="flex items-center gap-1" aria-hidden="true">
              {fiche.comptes.map((c) => (
                <LogoCompte key={c.id} compte={c} />
              ))}
            </span>
          )}
        </h3>
        {fiche.mouvements.length > 0 && (
          <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${fiche.soldee ? "bg-tuile-pousse text-ton-succes" : "bg-tuile-ble text-ton-attention"}`}>
            {fiche.soldee ? "Soldée" : "Partiellement rapprochée"}
          </span>
        )}
      </div>
      {fiche.mouvements.length ? (
        <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0">
          {fiche.mouvements.map((m) => (
            <li key={m.id}>
              <Lien url={m.url} className={`flex min-h-11 items-center justify-between gap-3 px-3 py-2 text-sm no-underline hover:bg-survol-liste ${focus}`}>
                <span className="min-w-0">
                  <span className="block text-xs font-bold text-encre-douce">{[jour(m.date), m.compte].filter(Boolean).join(" · ")}</span>
                  {m.libelle && <span className="block truncate text-encre">{m.libelle}</span>}
                </span>
                <span className="flex-none font-bold tabular-nums">{euros(m.montant_cents)}</span>
              </Lien>
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 text-sm text-encre-douce">Aucun mouvement rapproché.</p>
      )}
    </section>
  );
}

// Le journal de la pièce (v1 `administratio/_piece_journal`) : chaque geste,
// qui, quand, par quel chemin, ce qui a changé, le motif et les justificatifs.
export function Journal({ journal }: { journal: EvenementJournal[] }) {
  const quand = (iso: string) =>
    new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" }).format(new Date(iso));
  return (
    <section data-testid="journal">
      <h3 className="m-0 text-sm font-black text-encre">Journal de la pièce</h3>
      <p className="m-0 mt-0.5 text-xs text-texte-discret">Chaque modification est gardée, avec son auteur.</p>
      {journal.length ? (
        <ol className="m-0 mt-2 flex list-none flex-col gap-2 p-0">
          {journal.map((e) => (
            <li key={e.id} className="rounded-xl border border-encre/7 px-3 py-2 text-sm">
              <p className="m-0 flex flex-wrap items-baseline justify-between gap-x-3">
                <strong className="text-encre">{e.libelle}</strong>
                <span className="text-xs tabular-nums text-texte-discret">
                  {quand(e.quand)} · {e.qui} · {e.source}
                </span>
              </p>
              {e.changements.length > 0 && (
                <ul className="m-0 mt-1 flex list-none flex-col gap-0.5 p-0 text-xs text-encre-douce">
                  {e.changements.map((c, i) => (
                    <li key={i} className="break-words">
                      {c.champ} : <span className="line-through decoration-encre/40">{c.avant}</span>
                      <span className="sr-only"> devient </span>
                      <span aria-hidden="true"> → </span>
                      <strong className="font-bold text-encre">{c.apres}</strong>
                    </li>
                  ))}
                </ul>
              )}
              {e.motif && <p className="m-0 mt-1 text-xs text-encre-douce">Motif : {e.motif}</p>}
              {e.documents.map((doc, i) =>
                doc.url ? (
                  <a key={i} href={doc.url} target="_blank" rel="noopener" className={`mt-1 inline-flex min-h-11 items-center text-xs ${lien}`}>
                    {doc.nom}
                    <span className="sr-only"> (nouvel onglet)</span>
                  </a>
                ) : (
                  <p key={i} className="m-0 mt-1 text-xs text-encre-douce">
                    {doc.nom}
                  </p>
                ),
              )}
            </li>
          ))}
        </ol>
      ) : (
        <p className="m-0 mt-2 text-xs text-texte-discret">Rien au journal pour l'instant.</p>
      )}
    </section>
  );
}

// Pourquoi une pièce ne se supprime pas, comme la fiche v1.
const REFUS: Record<string, string> = {
  rapprochee: "Cette pièce est rapprochée d'un mouvement : défais d'abord le rapprochement, puis supprime-la.",
  exercice_cloture: "Cette pièce est dans un exercice clôturé : elle ne se supprime plus.",
  facturee: "Cette recette porte une facture de vente : une facture ne s'efface jamais, corrige-la par une note de crédit.",
};

// Supprimer, comme la fiche v1 : un motif pour une pièce numérotée ; refusé
// pour une pièce rapprochée, facturée ou d'un exercice clôturé, et l'écran
// dit pourquoi.
export function Suppression({
  ecran,
  fiche,
  supprimer,
  annoncer,
  onSupprimee,
  refus = REFUS,
  explication = "La pièce quitte les comptes ; ses justificatifs restent lisibles depuis le journal.",
  libelleMotif = "Motif de la suppression (la pièce est numérotée)",
}: {
  ecran: Ecran;
  // Pourquoi elle ne se supprime pas, par code de refus.
  refus?: Record<string, string>;
  explication?: string;
  libelleMotif?: string;
  fiche: { id: number; libelle: string | null; suppression: { possible: boolean; motif_requis: boolean; refus: string | null } };
  supprimer: (id: number, motif: string) => Promise<unknown>;
  annoncer: (texte: string) => void;
  onSupprimee: () => void;
}) {
  const client = useQueryClient();
  const [ouvert, setOuvert] = useState(false);
  const [motif, setMotif] = useState("");
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const id = useId();
  const bouton = useRef<HTMLButtonElement>(null);
  const champMotif = useRef<HTMLTextAreaElement>(null);
  const confirmer = useRef<HTMLButtonElement>(null);
  const s = fiche.suppression;

  // Le bouton « Supprimer la … » laisse sa place au formulaire : le focus va
  // au motif, ou, sans motif à donner, à « Supprimer définitivement ».
  useEffect(() => {
    if (ouvert) (champMotif.current ?? confirmer.current)?.focus();
  }, [ouvert]);

  if (!s.possible)
    return (
      <section>
        <h3 className="m-0 text-sm font-black text-encre">Supprimer</h3>
        <p className="m-0 mt-1 text-sm text-encre-douce">{refus[s.refus ?? ""] ?? REFUS.exercice_cloture}</p>
      </section>
    );

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    if (s.motif_requis && !motif.trim()) {
      setErreur("Indique le motif : le journal des pièces le garde avec la pièce.");
      champMotif.current?.focus();
      return;
    }
    setEnvoi(true);
    setErreur(null);
    supprimer(fiche.id, motif.trim()).then(
      () => {
        client.invalidateQueries({ queryKey: ["administratif"] });
        annoncer(`${ecran.Nom} « ${fiche.libelle ?? "Sans libellé"} » ${ecran.masculin ? "supprimé" : "supprimée"}.`);
        onSupprimee();
      },
      (err) => {
        setEnvoi(false);
        setErreur(messageRefus(refusDe(err), "La suppression n'a pas abouti. Réessaie."));
      },
    );
  };

  return (
    <section>
      <h3 className="m-0 text-sm font-black text-encre">Supprimer</h3>
      {!ouvert ? (
        <button
          ref={bouton}
          type="button"
          onClick={() => setOuvert(true)}
          className={`mt-2 inline-flex min-h-11 items-center rounded-full border-2 border-alerte bg-white px-4 text-sm font-bold text-alerte ${focus}`}
        >
          Supprimer {ecran.masculin ? "le" : "la"} {ecran.singulier}
        </button>
      ) : (
        <form onSubmit={envoyer} noValidate className="mt-2 flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
          <p className="m-0 text-sm text-encre">{explication}</p>
          {s.motif_requis && (
            <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
              {libelleMotif}
              <textarea
                ref={champMotif}
                value={motif}
                onChange={(e) => setMotif(e.target.value)}
                rows={2}
                aria-invalid={erreur ? true : undefined}
                aria-describedby={erreur ? `${id}-erreur` : undefined}
                className={`rounded-xl border border-filet-champ bg-white px-3 py-2 text-[15px] font-normal text-encre ${focus}`}
              />
            </label>
          )}
          {erreur && (
            <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
              {erreur}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button ref={confirmer} type="submit" aria-disabled={envoi || undefined} className={`inline-flex min-h-11 items-center rounded-full border-2 border-alerte bg-white px-4 text-sm font-bold text-alerte aria-disabled:opacity-50 ${focus}`}>
              {envoi ? "Suppression…" : "Supprimer définitivement"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOuvert(false);
                setErreur(null);
                requestAnimationFrame(() => bouton.current?.focus());
              }}
              className={`inline-flex min-h-11 items-center rounded-full border border-encre/10 bg-white px-4 text-sm font-bold text-encre ${focus}`}
            >
              Annuler
            </button>
          </div>
        </form>
      )}
    </section>
  );
}

export { ChoixCherche, type Chercheur } from "./ChoixCherche";
