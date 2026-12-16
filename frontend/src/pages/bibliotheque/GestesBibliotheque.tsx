import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { ApiError } from "../../api/client";
import { cheminDuDossier, useDossiersOuRanger, type ItemBibliotheque } from "../../api/bibliotheque";
import { Button } from "../../ui/Button";
import { Icon, type IconName } from "../../ui/Icon";
import { ListeCherchable } from "../../ui/ListeCherchable";

// Les gestes sur les éléments de la Bibliothèque, d'après les Documents de
// Claudy : le menu ⋯ d'un élément, la barre de sélection, les panneaux
// « Renommer » et « Déplacer vers… », et le glisser d'un élément sur un dossier.

export type Geste = "renommer" | "deplacer" | "lien" | "corbeille";

export const raisonDuRefus = (e: unknown) => {
  const code = e instanceof ApiError ? e.code : "";
  if (code === "bibliotheque_forbidden") return "Tu n'as pas accès à ce dossier.";
  if (code === "root_untouchable") return "La racine de la Bibliothèque ne se renomme pas.";
  if (code === "empty_selection") return "Rien à télécharger : les dossiers restreints n'entrent pas dans une archive.";
  return "Le geste n'a pas pu être fait. Réessaie.";
};

// Le menu ⋯ d'un élément. Se ferme à Échap, au clic ailleurs et après un choix.
export function MenuElement({ item, onGeste }: { item: ItemBibliotheque; onGeste: (g: Geste, item: ItemBibliotheque) => void }) {
  const [ouvert, setOuvert] = useState(false);
  const racine = useRef<HTMLSpanElement>(null);
  const bouton = useRef<HTMLButtonElement>(null);
  const menuId = useId();

  useEffect(() => {
    if (!ouvert) return;
    const dehors = (e: MouseEvent) => {
      if (!racine.current?.contains(e.target as Node)) setOuvert(false);
    };
    const touche = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        setOuvert(false);
        bouton.current?.focus();
      }
    };
    document.addEventListener("mousedown", dehors);
    document.addEventListener("keydown", touche);
    return () => {
      document.removeEventListener("mousedown", dehors);
      document.removeEventListener("keydown", touche);
    };
  }, [ouvert]);

  const choisir = (g: Geste) => {
    setOuvert(false);
    onGeste(g, item);
  };
  const telecharger = item.type === "upload" ? item.file?.download_url : null;

  return (
    <span ref={racine} className="relative shrink-0">
      <button
        ref={bouton}
        type="button"
        aria-label={`Actions sur ${item.title}`}
        aria-haspopup="menu"
        aria-expanded={ouvert}
        aria-controls={ouvert ? menuId : undefined}
        onClick={(e) => {
          e.preventDefault();
          e.stopPropagation();
          setOuvert((v) => !v);
        }}
        className="inline-flex h-10 w-10 items-center justify-center rounded-full text-encre hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
      >
        <Icon name="points" size={18} />
      </button>
      {ouvert && (
        <span id={menuId} role="menu" className="absolute right-0 top-11 z-30 block w-60 rounded-2xl border border-encre/10 bg-white p-1.5 text-left shadow-lg">
          {telecharger && (
            <a
              role="menuitem"
              href={telecharger}
              onClick={() => setOuvert(false)}
              className="flex min-h-10 w-full items-center gap-2 rounded-xl px-3 text-sm font-bold text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
            >
              <Icon name="telecharger" size={17} />
              Télécharger
            </a>
          )}
          <ChoixDeMenu icone="crayon" onClick={() => choisir("renommer")}>Renommer</ChoixDeMenu>
          <ChoixDeMenu icone="deplacer" onClick={() => choisir("deplacer")}>Déplacer vers…</ChoixDeMenu>
          <ChoixDeMenu icone="copier" onClick={() => choisir("lien")}>Copier le lien</ChoixDeMenu>
          <span className="my-1 block border-t border-encre/10" />
          <ChoixDeMenu icone="corbeille" danger onClick={() => choisir("corbeille")}>Mettre à la corbeille</ChoixDeMenu>
        </span>
      )}
    </span>
  );
}

export function ChoixDeMenu({ icone, onClick, danger = false, children }: { icone: IconName; onClick: () => void; danger?: boolean; children: ReactNode }) {
  return (
    <button
      type="button"
      role="menuitem"
      onClick={(e) => {
        e.preventDefault();
        e.stopPropagation();
        onClick();
      }}
      className={`flex min-h-10 w-full items-center gap-2 rounded-xl px-3 text-left text-sm font-bold hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune ${danger ? "text-alerte" : "text-encre"}`}
    >
      <Icon name={icone} size={17} />
      {children}
    </button>
  );
}

// Une case à cocher ronde, posée sur une tuile ou une ligne.
export function CaseDeChoix({ item, choisi, onBasculer }: { item: ItemBibliotheque; choisi: boolean; onBasculer: (id: number) => void }) {
  return (
    <input
      type="checkbox"
      aria-label={`Choisir ${item.title}`}
      checked={choisi}
      onChange={() => onBasculer(item.id)}
      onClick={(e) => e.stopPropagation()}
      className="h-5 w-5 shrink-0 cursor-pointer accent-prune"
    />
  );
}

// En bas de l'écran tant qu'au moins un élément est choisi.
export function BarreSelection({
  nombre,
  occupe,
  onDeplacer,
  onTelecharger,
  onJeter,
  onVider,
}: {
  nombre: number;
  occupe: boolean;
  onDeplacer: () => void;
  onTelecharger: () => void;
  onJeter: () => void;
  onVider: () => void;
}) {
  return (
    <div
      role="region"
      aria-label="Sélection"
      className="sticky top-4 z-20 mb-6 flex flex-wrap items-center gap-2 rounded-2xl bg-encre px-4 py-2.5 text-white shadow-lg"
    >
      <span className="mr-auto text-sm font-black">
        {nombre} élément{nombre > 1 ? "s" : ""} choisi{nombre > 1 ? "s" : ""}
      </span>
      <BoutonBarre icone="deplacer" onClick={onDeplacer} disabled={occupe}>Déplacer vers…</BoutonBarre>
      <BoutonBarre icone="telecharger" onClick={onTelecharger} disabled={occupe}>Télécharger (zip)</BoutonBarre>
      <BoutonBarre icone="corbeille" onClick={onJeter} disabled={occupe} danger>Corbeille</BoutonBarre>
      <button
        type="button"
        onClick={onVider}
        className="ml-2 min-h-10 rounded-full px-2 text-sm font-bold text-white underline underline-offset-2 hover:text-white/80 focus-visible:outline-2 focus-visible:outline-white"
      >
        Tout désélectionner
      </button>
    </div>
  );
}

function BoutonBarre({ icone, onClick, disabled, danger, children }: { icone: IconName; onClick: () => void; disabled?: boolean; danger?: boolean; children: string }) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={disabled}
      className={`inline-flex min-h-9 items-center gap-1.5 rounded-full bg-white px-3.5 text-sm font-bold hover:bg-canevas focus-visible:outline-2 focus-visible:outline-white disabled:opacity-60 ${danger ? "text-alerte" : "text-encre"}`}
    >
      <Icon name={icone} size={16} />
      {children}
    </button>
  );
}

// « Renommer » : un panneau au-dessus de la liste, le champ prêt à écrire.
export function PanneauRenommer({
  item,
  envoi,
  erreur,
  onValider,
  onAnnuler,
}: {
  item: { id: number; title: string; type?: string };
  envoi: boolean;
  erreur: string | null;
  onValider: (titre: string) => void;
  onAnnuler: () => void;
}) {
  const id = useId();
  const [titre, setTitre] = useState(item.title);
  const champ = useRef<HTMLInputElement>(null);
  useEffect(() => {
    const c = champ.current;
    if (!c) return;
    c.focus();
    // Le nom d'un fichier se choisit sans son extension, comme dans le Finder.
    const point = item.type === "upload" ? item.title.lastIndexOf(".") : -1;
    c.setSelectionRange(0, point > 0 ? point : item.title.length);
  }, [item]);
  return (
    <form
      aria-labelledby={`${id}-titre`}
      onSubmit={(e) => {
        e.preventDefault();
        if (titre.trim()) onValider(titre.trim());
      }}
      onKeyDown={(e) => {
        if (e.key === "Escape") onAnnuler();
      }}
      className="mb-6 rounded-2xl border border-encre/10 bg-white p-4 shadow-sm"
    >
      <p id={`${id}-titre`} className="m-0 mb-3 font-bold text-encre">
        Renommer « {item.title} »
      </p>
      <label className="mb-3 block text-sm font-medium text-encre">
        Nouveau nom
        <input ref={champ} className="mt-1 w-full rounded-lg border border-encre/20 px-3 py-2" value={titre} onChange={(e) => setTitre(e.target.value)} required />
      </label>
      {erreur && (
        <p role="alert" className="m-0 mb-3 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <div className="flex gap-2">
        <Button type="submit" variant="primary" disabled={envoi || !titre.trim()}>
          {envoi ? "Enregistrement…" : "Renommer"}
        </Button>
        <Button onClick={onAnnuler}>Annuler</Button>
      </div>
    </form>
  );
}

// « Déplacer vers… » : le dossier d'arrivée se cherche dans tout l'arbre. Le
// dossier ouvert et les dossiers déplacés (avec ce qu'ils contiennent) ne sont pas proposés.
export function PanneauDeplacer({
  nom,
  ids,
  dossierCourant,
  envoi,
  erreur,
  onValider,
  onAnnuler,
}: {
  nom: string;
  ids: number[];
  dossierCourant: number;
  envoi: boolean;
  erreur: string | null;
  onValider: (dossierId: number) => void;
  onAnnuler: () => void;
}) {
  const id = useId();
  const { data: dossiers, isLoading } = useDossiersOuRanger();
  const [choix, setChoix] = useState("");
  const [manque, setManque] = useState(false);
  const exclus = new Set<number>(ids);
  // Un dossier déplacé emmène ses sous-dossiers : aucun d'eux n'est une arrivée possible.
  for (const d of dossiers ?? []) if (d.parent_id != null && exclus.has(d.parent_id)) exclus.add(d.id);
  const options = [
    { valeur: "", libelle: "Choisir un dossier" },
    ...(dossiers ?? []).filter((d) => d.id !== dossierCourant && !exclus.has(d.id)).map((d) => ({ valeur: String(d.id), libelle: cheminDuDossier(d) })),
  ];
  return (
    <form
      aria-labelledby={`${id}-titre`}
      onSubmit={(e) => {
        e.preventDefault();
        if (!choix) return setManque(true);
        onValider(Number(choix));
      }}
      className="mb-6 flex flex-col gap-3 rounded-2xl border border-encre/10 bg-white p-4 shadow-sm"
    >
      <p id={`${id}-titre`} className="m-0 font-bold text-encre">
        Déplacer {nom} vers…
      </p>
      {isLoading ? (
        <p className="m-0 text-sm text-texte-discret">Chargement des dossiers…</p>
      ) : (
        <ListeCherchable
          etiquette="Dossier d'arrivée"
          etiquetteVisible="text-sm font-bold text-encre"
          options={options}
          valeur={choix}
          onChoisir={(v) => {
            setChoix(v);
            setManque(false);
          }}
          inputId={`${id}-dossier`}
          invalid={manque}
          className="min-w-72"
          testId="deplacer-dossier"
        />
      )}
      {(manque || erreur) && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {manque ? "Choisis le dossier d'arrivée." : erreur}
        </p>
      )}
      <div className="flex gap-2">
        <Button type="submit" variant="primary" disabled={envoi}>
          {envoi ? "Déplacement…" : "Déplacer"}
        </Button>
        <Button onClick={onAnnuler}>Annuler</Button>
      </div>
    </form>
  );
}

// Glisser des éléments de la liste sur un dossier (tuile ou arbre, `data-drop-folder`).
// Le type maison les distingue des fichiers venus de l'ordinateur (`useFileDrop`).
export const TYPE_GLISSE = "application/x-semisto-bibliotheque";

const porteElements = (e: DragEvent) => Array.from(e.dataTransfer?.types ?? []).includes(TYPE_GLISSE);
const dossierSous = (e: DragEvent) => {
  const cible = e.target instanceof Element ? e.target.closest<HTMLElement>("[data-drop-folder]") : null;
  return cible ? Number(cible.dataset.dropFolder) : null;
};

export function useGlisserVersDossier(actif: boolean, interdits: (dossierId: number) => boolean, onDepot: (dossierId: number, ids: number[]) => void) {
  const [cible, setCible] = useState<number | null>(null);
  const dernier = useRef({ interdits, onDepot });
  useEffect(() => {
    dernier.current = { interdits, onDepot };
  });
  useEffect(() => {
    if (!actif) return;
    const survol = (e: DragEvent) => {
      if (!porteElements(e)) return;
      const id = dossierSous(e);
      if (id === null || dernier.current.interdits(id)) return setCible(null);
      e.preventDefault();
      e.dataTransfer!.dropEffect = "move";
      setCible(id);
    };
    const fin = () => setCible(null);
    const depot = (e: DragEvent) => {
      setCible(null);
      if (!porteElements(e)) return;
      const id = dossierSous(e);
      if (id === null || dernier.current.interdits(id)) return;
      e.preventDefault();
      try {
        const ids = JSON.parse(e.dataTransfer!.getData(TYPE_GLISSE)) as number[];
        if (Array.isArray(ids) && ids.length) dernier.current.onDepot(id, ids);
      } catch {
        // Un glisser venu d'ailleurs : rien à faire.
      }
    };
    window.addEventListener("dragover", survol);
    window.addEventListener("dragend", fin);
    window.addEventListener("drop", depot);
    return () => {
      window.removeEventListener("dragover", survol);
      window.removeEventListener("dragend", fin);
      window.removeEventListener("drop", depot);
    };
  }, [actif]);
  return cible;
}
