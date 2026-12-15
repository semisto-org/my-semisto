import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../../api/client";
import { usePromouvoirIdee, useIdees, useSupprimerIdee, type Idee, type Idees as DonneesIdees } from "../../../api/academyIdees";
import { ListeCherchable } from "../../../ui/ListeCherchable";
import { bouton, boutonCreer, CadreAcademy, Lien, carte, focus, useLentille } from "../CadreAcademy";
import { Dialogue } from "./Dialogue";

// Academy › Idées, d'après l'écran v1 `/academio/ideas` : le carnet des
// activités à monter un jour. Recherche dans le titre, les notes, la
// catégorie et les tags (les mots trouvés sont surlignés), filtres par
// catégorie et par tag. Sur chaque idée : « En faire une activité » (la
// modale qui confirme et laisse corriger le nom), « Supprimer » (après
// confirmation). Noter une idée et la modifier (éditeur riche) ouvrent `IdeeFiche`.
export function Idees() {
  const lentille = useLentille();
  const [params] = useSearchParams();
  const requete = useIdees(params, lentille === true);

  return (
    <CadreAcademy
      rubrique="Idées"
      onglet="ideas"
      lentille={lentille}
      requete={requete}
      actions={(d) => (
        <Lien url={d.actions.nouvelle} className={boutonCreer} data-testid="nouvelle-idee">
          <span aria-hidden="true">+</span>Nouvelle idée
        </Lien>
      )}
    >
      {(d) => <Carnet d={d} chargement={requete.isPlaceholderData} />}
    </CadreAcademy>
  );
}

const sansAccents = (texte: string) =>
  texte
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

// Les mots cherchés, surlignés sans tenir compte des accents ni de la casse
// (v1 : `highlight_unaccented`). Un caractère accentué garde sa place : on
// compare lettre à lettre la version sans accents.
export function surligner(texte: string, mots: string[]): ReactNode {
  const aiguilles = mots.map((m) => sansAccents(m.trim())).filter(Boolean);
  if (aiguilles.length === 0) return texte;
  const plat = [...texte].map((c) => sansAccents(c) || c);
  const marque = new Array<boolean>(plat.length).fill(false);
  const aplati = plat.join("");
  // Les index de `aplati` → les index des caractères d'origine.
  const origine: number[] = [];
  plat.forEach((p, i) => [...p].forEach(() => origine.push(i)));
  for (const a of aiguilles) {
    let i = aplati.indexOf(a);
    while (i >= 0) {
      for (let k = i; k < i + a.length; k++) marque[origine[k]!] = true;
      i = aplati.indexOf(a, i + a.length);
    }
  }
  const morceaux: ReactNode[] = [];
  const lettres = [...texte];
  let debut = 0;
  for (let i = 1; i <= lettres.length; i++) {
    if (i === lettres.length || marque[i] !== marque[debut]) {
      const bout = lettres.slice(debut, i).join("");
      morceaux.push(
        marque[debut] ? (
          <mark key={debut} className="rounded-sm bg-tuile-ble text-encre">
            {bout}
          </mark>
        ) : (
          bout
        ),
      );
      debut = i;
    }
  }
  return morceaux;
}

function Carnet({ d, chargement }: { d: DonneesIdees; chargement: boolean }) {
  const [, setParams] = useSearchParams();
  const f = d.filtres;
  const filtre = Boolean(f.q || f.categorie || f.tag);
  const barre = useRef<HTMLDivElement>(null);
  const [annonce, setAnnonce] = useState("");
  const statut = useRef<HTMLParagraphElement>(null);
  // Après une suppression : on attend le carnet relu pour y placer le focus.
  const [apres, setApres] = useState<{ voisine: number | null; avant: DonneesIdees } | null>(null);
  useEffect(() => {
    if (!apres || d === apres.avant) return;
    const cible = apres.voisine === null ? null : document.querySelector<HTMLElement>(`[data-idee="${apres.voisine}"] h2`);
    (cible ?? statut.current)?.focus();
    setApres(null);
  }, [apres, d]);

  const poser = (cle: string, valeur: string) =>
    setParams(
      (avant) => {
        const p = new URLSearchParams(avant);
        if (valeur) p.set(cle, valeur);
        else p.delete(cle);
        return p;
      },
      { replace: cle === "q" },
    );

  return (
    <>
      {d.total > 0 && (
        <div ref={barre} role="search" aria-label="Filtres" className="flex flex-wrap items-center gap-2">
          <Recherche onChercher={(q) => poser("q", q)} />
          {f.categories.length > 0 && (
            <ListeCherchable
              etiquette="Filtrer par catégorie"
              testId="idees-categorie"
              className="w-full sm:w-60"
              valeur={f.categorie ?? ""}
              options={[{ valeur: "", libelle: "Toutes les catégories" }, ...f.categories.map((c) => ({ valeur: c, libelle: c }))]}
              onChoisir={(v) => poser("category", v)}
            />
          )}
          {f.tags.length > 0 && (
            <ListeCherchable
              etiquette="Filtrer par tag"
              testId="idees-tag"
              className="w-full sm:w-60"
              valeur={f.tag ?? ""}
              options={[{ valeur: "", libelle: "Tous les tags" }, ...f.tags.map((t) => ({ valeur: t, libelle: `#${t}` }))]}
              onChoisir={(v) => poser("tag", v)}
            />
          )}
          {filtre && (
            <button
              type="button"
              onClick={() => {
                setParams(new URLSearchParams());
                barre.current?.querySelector<HTMLInputElement>("input[type=search]")?.focus();
              }}
              className={`inline-flex min-h-11 items-center px-2 text-sm text-encre-douce underline underline-offset-2 hover:text-encre ${focus}`}
            >
              Réinitialiser
            </button>
          )}
        </div>
      )}

      {/* Vides, les deux régions restent dans l'arbre d'accessibilité (sr-only, pas hidden) : leur premier message est annoncé. */}
      <p role="status" aria-busy={chargement} className="m-0 text-sm text-texte-discret empty:sr-only" data-testid="idees-compte">
        {filtre ? compte(d.idees.length, d.total) : ""}
      </p>
      <p ref={statut} tabIndex={-1} role="status" className="m-0 text-sm font-semibold text-ton-succes focus:outline-none empty:sr-only" data-testid="idees-annonce">
        {annonce}
      </p>

      {d.idees.length > 0 ? (
        <ul className="m-0 grid list-none gap-3 p-0 sm:grid-cols-2 lg:grid-cols-3" data-testid="idees">
          {d.idees.map((idee, i) => (
            <Carte
              key={idee.id}
              idee={idee}
              mots={d.mots}
              activite={d.actions.activite}
              onSupprimee={() => {
                setAnnonce("Idée supprimée.");
                // Le focus va à l'idée suivante (sinon la précédente, sinon l'annonce).
                setApres({ voisine: (d.idees[i + 1] ?? d.idees[i - 1])?.id ?? null, avant: d });
              }}
            />
          ))}
        </ul>
      ) : filtre ? (
        <div className={`${carte} p-6`} data-testid="idees-aucune">
          <h2 className="m-0 text-lg font-black text-encre">Aucune idée trouvée</h2>
          <p className="mb-0 mt-2 text-encre-douce">Rien ne correspond à cette recherche. Essaie un autre mot, ou réinitialise les filtres.</p>
        </div>
      ) : (
        <div className={`${carte} p-6`} data-testid="idees-vide">
          <h2 className="m-0 text-lg font-black text-encre">Aucune idée pour l'instant</h2>
          <p className="mb-4 mt-2 text-encre-douce">Les formations, visites et activités qu'on aimerait monter un jour, avant qu'elles ne se perdent.</p>
          <Lien url={d.actions.nouvelle} className={boutonCreer}>
            <span aria-hidden="true">+</span>Nouvelle idée
          </Lien>
        </div>
      )}
    </>
  );
}

const compte = (n: number, total: number) => (n === 0 ? `Aucune idée sur ${total}` : `${n} ${n > 1 ? "idées" : "idée"} sur ${total}`);

// La recherche, lancée en tapant ; le champ suit l'adresse (?q=).
function Recherche({ onChercher }: { onChercher: (q: string) => void }) {
  const [params] = useSearchParams();
  const valeur = params.get("q") ?? "";
  const [texte, setTexte] = useState(valeur);
  const minuteur = useRef<number | undefined>(undefined);
  useEffect(() => setTexte(valeur), [valeur]);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  return (
    <input
      type="search"
      value={texte}
      aria-label="Chercher dans le carnet"
      placeholder="Chercher dans le carnet…"
      autoComplete="off"
      data-testid="idees-q"
      onChange={(e) => {
        const q = e.target.value;
        setTexte(q);
        window.clearTimeout(minuteur.current);
        minuteur.current = window.setTimeout(() => onChercher(q.trim()), 300);
      }}
      className="min-h-11 w-full min-w-0 rounded-full border border-encre/20 bg-white px-4 text-[15px] text-encre placeholder:text-texte-discret focus:outline-2 focus:outline-prune sm:max-w-xs"
    />
  );
}

function Carte({ idee, mots, activite, onSupprimee }: { idee: Idee; mots: string[]; activite: string; onSupprimee: () => void }) {
  const [ouvert, setOuvert] = useState<"promouvoir" | "supprimer" | null>(null);
  const promouvoirBtn = useRef<HTMLButtonElement>(null);
  const supprimerBtn = useRef<HTMLButtonElement>(null);
  const fermer = () => {
    const retour = ouvert === "promouvoir" ? promouvoirBtn : supprimerBtn;
    setOuvert(null);
    window.setTimeout(() => retour.current?.focus(), 0);
  };
  const filtrer = (cle: string, valeur: string) => `?${new URLSearchParams({ [cle]: valeur }).toString()}`;
  const puce = `inline-flex min-h-11 items-center no-underline ${focus}`;

  return (
    <li className={`${carte} flex flex-col p-4`} data-testid="idee" data-idee={idee.id}>
      <div className="flex items-start justify-between gap-2">
        <h2 tabIndex={-1} className="m-0 min-w-0 break-words text-lg font-bold text-encre focus:outline-none" data-testid="idee-titre">
          {surligner(idee.titre, mots)}
        </h2>
        {idee.categorie && (
          <Link to={filtrer("category", idee.categorie)} className={`${puce} shrink-0`} data-testid="idee-categorie">
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-prune hover:bg-tuile-lavande">
              <span className="sr-only">Voir les idées </span>
              {idee.categorie}
            </span>
          </Link>
        )}
      </div>
      {idee.apercu && <p className="m-0 mt-1 line-clamp-4 whitespace-pre-line break-words text-sm text-encre-douce">{surligner(idee.apercu, mots)}</p>}
      {idee.tags.length > 0 && (
        <ul className="m-0 mt-1 flex list-none flex-wrap gap-x-1 p-0">
          {idee.tags.map((t) => (
            <li key={t}>
              <Link to={filtrer("tag", t)} className={puce} data-testid="idee-tag">
                <span className="rounded-full bg-encre/5 px-2 py-0.5 text-xs text-encre-douce hover:bg-encre/10">
                  <span className="sr-only">Voir les idées </span>#{t}
                </span>
              </Link>
            </li>
          ))}
        </ul>
      )}
      <div className="mt-auto flex flex-wrap items-center justify-between gap-x-3 border-t border-encre/5 pt-1 text-sm">
        <button
          ref={promouvoirBtn}
          type="button"
          aria-haspopup="dialog"
          onClick={() => setOuvert("promouvoir")}
          className={`inline-flex min-h-11 items-center font-semibold text-ton-succes hover:text-ton-succes ${focus}`}
          data-testid="idee-promouvoir"
        >
          En faire une activité
        </button>
        <span className="flex items-center gap-3">
          <Lien url={idee.modifier} className={`inline-flex min-h-11 items-center font-medium text-prune hover:underline ${focus}`}>
            Modifier<span className="sr-only"> « {idee.titre} »</span>
          </Lien>
          <button
            ref={supprimerBtn}
            type="button"
            aria-haspopup="dialog"
            onClick={() => setOuvert("supprimer")}
            className={`inline-flex min-h-11 items-center text-texte-discret hover:text-alerte ${focus}`}
            data-testid="idee-supprimer"
          >
            Supprimer<span className="sr-only"> « {idee.titre} »</span>
          </button>
        </span>
      </div>
      {ouvert === "promouvoir" && <Promouvoir idee={idee} activite={activite} onFermer={fermer} />}
      {ouvert === "supprimer" && (
        <Supprimer
          idee={idee}
          onFermer={fermer}
          onSupprimee={() => {
            setOuvert(null);
            onSupprimee();
          }}
        />
      )}
    </li>
  );
}

// v1 (2026-10-05) : la promotion passe par une modale qui confirme et laisse
// corriger le nom ; l'activité créée s'ouvre ensuite sur sa page (v2), avec
// l'annonce du flash v1.
function Promouvoir({ idee, activite, onFermer }: { idee: Idee; activite: string; onFermer: () => void }) {
  const [nom, setNom] = useState(idee.titre);
  const promouvoir = usePromouvoirIdee();
  const navigate = useNavigate();
  const [vide, setVide] = useState(false);
  const champ = useRef<HTMLInputElement>(null);
  const envoyer = () => {
    if (promouvoir.isPending) return;
    if (!nom.trim()) {
      setVide(true);
      champ.current?.focus();
      return;
    }
    promouvoir.mutate(
      { id: idee.id, nom: nom.trim() },
      {
        onSuccess: (r) =>
          navigate(activite.replace("{id}", String(r.activity_type.id)).replace(/^\/app/, ""), {
            state: { annonce: `« ${r.activity_type.name} » est entrée au catalogue. Organise sa première session quand tu veux.` },
          }),
      },
    );
  };
  return (
    <Dialogue titre="En faire une activité" onFermer={onFermer}>
      <p className="m-0 text-sm text-encre-douce">L'idée quitte le carnet et entre au catalogue des activités. Tu pourras ensuite y organiser des sessions.</p>
      <form
        noValidate
        onSubmit={(e) => {
          e.preventDefault();
          envoyer();
        }}
        className="flex flex-col gap-3"
      >
        <label className="flex flex-col gap-1 text-sm font-semibold text-encre">
          Nom de l'activité
          <input
            ref={champ}
            value={nom}
            onChange={(e) => {
              setNom(e.target.value);
              setVide(false);
            }}
            aria-invalid={vide || undefined}
            aria-describedby={vide ? `nom-vide-${idee.id}` : undefined}
            className="min-h-11 rounded-xl border border-encre/20 px-3 text-[15px] font-normal focus:outline-2 focus:outline-prune"
            data-testid="idee-promouvoir-nom"
          />
        </label>
        {vide && (
          <p id={`nom-vide-${idee.id}`} role="alert" className="m-0 text-sm font-semibold text-encre">
            Donne un nom à l'activité.
          </p>
        )}
        {promouvoir.isError && (
          <p role="alert" className="m-0 text-sm font-semibold text-encre">
            {erreur(promouvoir.error)}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-2">
          <button type="submit" aria-disabled={promouvoir.isPending} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`} data-testid="idee-promouvoir-confirmer">
            {promouvoir.isPending ? "Création…" : "Créer l'activité"}
          </button>
          <button type="button" onClick={onFermer} className={`${bouton} text-encre-douce hover:bg-survol-liste`}>
            Annuler
          </button>
        </div>
      </form>
    </Dialogue>
  );
}

function Supprimer({ idee, onFermer, onSupprimee }: { idee: Idee; onFermer: () => void; onSupprimee: () => void }) {
  const supprimer = useSupprimerIdee();
  return (
    <Dialogue titre="Supprimer cette idée ?" onFermer={onFermer}>
      <p className="m-0 break-words text-sm text-encre-douce">« {idee.titre} » quitte le carnet.</p>
      {supprimer.isError && (
        <p role="alert" className="m-0 text-sm font-semibold text-encre">
          {erreur(supprimer.error)}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="button"
          aria-disabled={supprimer.isPending}
          onClick={() => {
            if (!supprimer.isPending) supprimer.mutate(idee.id, { onSuccess: onSupprimee });
          }}
          className={`${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}
          data-testid="idee-supprimer-confirmer"
        >
          {supprimer.isPending ? "Suppression…" : "Supprimer"}
        </button>
        <button type="button" onClick={onFermer} className={`${bouton} text-encre-douce hover:bg-survol-liste`}>
          Annuler
        </button>
      </div>
    </Dialogue>
  );
}

const erreur = (e: unknown) =>
  e instanceof ApiError && e.status === 404 ? "Cette idée n'est plus dans le carnet. Recharge la page." : "Ça n'a pas abouti. Réessaie.";
