import { useEffect, useId, useLayoutEffect, useMemo, useRef, useState, type CSSProperties, type FormEvent, type KeyboardEvent, type ReactNode, type RefObject } from "react";
import { createPortal } from "react-dom";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import {
  useArchiverDirect,
  useCreerCanal,
  useFavori,
  useGererCanal,
  useGererDirect,
  useOuvrirDirect,
  usePersonnes,
  useProjetsPourCanal,
  useSourdine,
  type Conversation,
} from "../../api/messagerie";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { Icon, type IconName } from "../../ui/Icon";
import { DialogueCouverture, DialogueFichiers } from "./GestesDirects";

// Gérer ses conversations, comme la v1 :
// - « Nouveau message direct » (le sélecteur `pings/_composer`) : choisir une
//   ou plusieurs personnes parmi celles à qui l'on peut écrire, et la
//   conversation qui les réunit déjà se rouvre ;
// - le menu ··· d'une conversation (`messagerie/_entete`, `pings/show`) :
//   mettre en sourdine ou réactiver ; pour un message direct, voir tous ses
//   fichiers, renommer le groupe et poser son image, ajouter quelqu'un,
//   quitter, archiver pour tout le monde ;
// - les favoris (2026-12-23) : l'étoile à côté du nom, et la même chose dans
//   le menu ··· ; un favori monte dans la section « Favoris » de la colonne ;
// - la pastille « En ligne » d'une personne ;
// - les canaux (`messaging_channels`, `campfires#destroy`, `tools#update`) :
//   créer dans un projet dont on est membre, renommer, supprimer.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold ${focus}`;
export const champ = `min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`;
const plat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();
const PETIT_ECRAN = "(max-width: 639px)";
const petitEcran = () => typeof window.matchMedia === "function" && window.matchMedia(PETIT_ECRAN).matches;
// Un écran tactile : y poser le focus dans un champ ouvre le clavier, qui
// cache la moitié de la feuille avant qu'on ait rien lu.
const tactile = () => typeof window.matchMedia === "function" && window.matchMedia("(pointer: coarse)").matches;
// Attendre que la frappe se pose avant de demander au serveur.
const ATTENTE_FRAPPE = 250;

// ── La pastille « En ligne » ────────────────────────────────────────────────
// `visible` écrit « en ligne » à côté (en-tête d'une conversation à deux) :
// la couleur seule ne dit rien à qui ne la distingue pas.
// The star next to the conversation name: adds it to, or removes it from,
// the « Favoris » section at the top of the list. Not on an archived channel.
export function BoutonFavori({ hubId, c, dire }: { hubId: number | null; c: Conversation; dire: (phrase: string) => void }) {
  const favori = useFavori(hubId);
  if (c.archive) return null;
  const est = Boolean(c.favori);
  const libelle = est ? "Retirer des favoris" : "Ajouter aux favoris";
  return (
    <button
      type="button"
      aria-pressed={est}
      aria-label="Favori"
      title={libelle}
      disabled={favori.isPending}
      onClick={() => basculerFavori(favori, c, dire)}
      className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune md:h-7 md:w-7 md:rounded-icone ${
        est ? "text-point-miel [&_path]:fill-current" : "text-texte-discret hover:text-encre"
      }`}
    >
      <Icon name="etoile" size={16} />
    </button>
  );
}

function basculerFavori(favori: ReturnType<typeof useFavori>, c: Conversation, dire: (phrase: string) => void) {
  const est = Boolean(c.favori);
  favori.mutate(
    { lieu: c.lieu, id: c.id, favori: !est },
    {
      onSuccess: () => dire(est ? "Retiré des favoris." : "Ajouté aux favoris : tu le retrouves tout en haut de la liste."),
      onError: () => dire("Le favori n'a pas pu être changé. Réessaie."),
    },
  );
}

export function PastilleEnLigne({ enLigne, visible = false }: { enLigne: boolean; visible?: boolean }) {
  if (!enLigne) return null;
  const point = <span aria-hidden="true" title="En ligne" className="inline-block h-2 w-2 flex-none rounded-full bg-ton-succes" />;
  if (visible)
    return (
      <span className="inline-flex flex-none items-center gap-1 text-sm font-bold text-ton-succes">
        {point}
        {" en ligne"}
      </span>
    );
  return (
    <span className="inline-flex flex-none items-center">
      {point}
      <span className="sr-only"> (en ligne)</span>
    </span>
  );
}

// ── Une fenêtre de dialogue ─────────────────────────────────────────────────
// Modale en portail (feuille posée en bas sur un petit écran), titre, focus
// au premier champ (au titre sur un écran tactile), Tab piégé, Échap et le
// fond la ferment, et le focus revient à ce qui l'a ouverte, sauf si
// `sansRetour` est levé : celui qui ferme pose alors le focus ailleurs.
export function Dialogue({
  titre,
  fermer,
  retour,
  sansRetour,
  children,
}: {
  titre: string;
  fermer: () => void;
  retour?: RefObject<HTMLElement | null>;
  sansRetour?: RefObject<boolean>;
  children: ReactNode;
}) {
  const boite = useRef<HTMLDivElement>(null);
  const entete = useRef<HTMLHeadingElement>(null);
  const idTitre = useId();
  const [feuille] = useState(petitEcran);
  const ouvreur = useRef<HTMLElement | null>(null);
  const [cadre, setCadre] = useState<CSSProperties | undefined>(undefined);

  useEffect(() => {
    ouvreur.current = retour?.current ?? (document.activeElement as HTMLElement | null);
    // Le premier champ, sinon le titre (un contenu encore en chargement pose
    // son champ lui-même, voir `useChampAuChargement`) ; au doigt, le titre,
    // pour ne pas ouvrir le clavier d'emblée.
    const premier = tactile() ? entete.current : (boite.current?.querySelector<HTMLElement>("input, textarea, select") ?? entete.current);
    premier?.focus({ preventScroll: true });
    const garde = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = garde;
      const o = ouvreur.current;
      if (!sansRetour?.current && o?.isConnected) o.focus({ preventScroll: true });
    };
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // La feuille reste dans la partie visible de l'écran quand le clavier
  // s'ouvre : bornée par `visualViewport`, elle remonte au-dessus de lui.
  useEffect(() => {
    const vv = window.visualViewport;
    if (!feuille || !vv) return;
    const caler = () =>
      setCadre({
        maxHeight: Math.round(vv.height * 0.9),
        marginBottom: Math.max(0, Math.round(window.innerHeight - vv.height - vv.offsetTop)),
      });
    caler();
    vv.addEventListener("resize", caler);
    vv.addEventListener("scroll", caler);
    return () => {
      vv.removeEventListener("resize", caler);
      vv.removeEventListener("scroll", caler);
    };
  }, [feuille]);

  const clavier = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      fermer();
    } else if (e.key === "Tab") {
      const pris = [...(boite.current?.querySelectorAll<HTMLElement>("input, textarea, select, button, a[href]") ?? [])].filter(
        (x) => !x.hasAttribute("disabled") && x.offsetParent !== null,
      );
      const premier = pris[0];
      const dernier = pris[pris.length - 1];
      if (e.shiftKey && document.activeElement === premier) {
        e.preventDefault();
        dernier?.focus();
      } else if (!e.shiftKey && document.activeElement === dernier) {
        e.preventDefault();
        premier?.focus();
      }
    }
  };

  return createPortal(
    <div
      className={`fixed inset-0 z-[60] flex bg-encre/40 ${feuille ? "items-end" : "items-center justify-center p-4"}`}
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) fermer();
      }}
    >
      <div
        ref={boite}
        role="dialog"
        aria-modal="true"
        aria-labelledby={idTitre}
        onKeyDown={clavier}
        data-feuille={feuille || undefined}
        style={cadre}
        className={`flex max-h-[90dvh] w-full flex-col gap-3 overflow-y-auto bg-white p-4 shadow-2xl ${feuille ? "rounded-t-2xl pb-[max(1rem,env(safe-area-inset-bottom))]" : "max-w-md rounded-2xl"}`}
      >
        <div className="flex items-center gap-2">
          <h2 id={idTitre} ref={entete} tabIndex={-1} className="m-0 min-w-0 flex-1 text-lg font-black text-encre focus:outline-none">
            {titre}
          </h2>
          <button type="button" onClick={fermer} aria-label="Fermer" title="Fermer" className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste ${focus}`}>
            <span aria-hidden="true">✕</span>
          </button>
        </div>
        {children}
      </div>
    </div>,
    document.body,
  );
}

// Un champ qui n'apparaît qu'une fois des données chargées prend le focus à
// ce moment-là, si le focus est encore sur le titre du dialogue (jamais au
// doigt : le clavier s'ouvrirait).
function useChampAuChargement(pret: boolean, id: string) {
  const fait = useRef(false);
  useEffect(() => {
    if (!pret || fait.current || tactile()) return;
    fait.current = true;
    const actif = document.activeElement;
    if (actif instanceof HTMLElement && actif.tagName === "H2" && actif.closest('[role="dialog"]')) {
      document.getElementById(id)?.focus({ preventScroll: true });
    }
  }, [pret, id]);
}

// ── Le sélecteur de personnes ──────────────────────────────────────────────
// Un nom filtre la liste à la frappe (accents et casse ignorés) : tout de
// suite sur ce qu'on a, puis au serveur une fois la frappe posée, car la
// liste est plafonnée et un grand hub n'y tient pas en entier. Chaque
// personne est une case à cocher ; les choisies restent en tête, en jetons
// qu'un ✕ retire, et le focus passe alors au jeton voisin.
export function ChoixDePersonnes({
  hubId,
  exclure,
  choisies,
  basculer,
  unSeul = false,
}: {
  hubId: number | null;
  exclure?: ReadonlySet<number>;
  choisies: number[];
  basculer: (id: number, nom: string) => void;
  unSeul?: boolean;
}) {
  const [filtre, setFiltre] = useState("");
  const [demande, setDemande] = useState("");
  useEffect(() => {
    // Vider le champ ramène toute la liste sans attendre.
    const t = window.setTimeout(() => setDemande(filtre.trim()), filtre.trim() ? ATTENTE_FRAPPE : 0);
    return () => window.clearTimeout(t);
  }, [filtre]);
  const requete = usePersonnes(hubId, demande, true);
  const personnes = useMemo(() => (requete.data ?? []).filter((p) => !exclure?.has(p.id)), [requete.data, exclure]);
  // Les noms des choisies survivent à une recherche qui ne les ramène plus.
  const connus = useRef(new Map<number, string>());
  for (const p of personnes) connus.current.set(p.id, p.name);
  const nomDe = (id: number) => connus.current.get(id) ?? "";

  const idListe = useId();
  const motif = plat(filtre.trim());
  const visibles = motif ? personnes.filter((p) => plat(p.name).includes(motif)) : personnes;
  const chargement = requete.isPending;
  const enRoute = requete.isFetching || demande !== filtre.trim();

  const recherche = useRef<HTMLInputElement>(null);
  const jetons = useRef<HTMLUListElement>(null);
  const [annonce, setAnnonce] = useState("");
  // undefined : rien à poser ; null : le champ de recherche ; un id : ce jeton.
  const suivant = useRef<number | null | undefined>(undefined);
  const retirer = (id: number, i: number) => {
    const reste = choisies.filter((x) => x !== id);
    // Le jeton suivant, sinon le précédent, sinon le champ de recherche.
    suivant.current = reste[i] ?? reste[i - 1] ?? null;
    setAnnonce(`${nomDe(id)} retiré.`);
    basculer(id, nomDe(id));
  };
  useLayoutEffect(() => {
    if (suivant.current === undefined) return;
    const cible = suivant.current;
    suivant.current = undefined;
    if (cible === null) recherche.current?.focus({ preventScroll: true });
    else jetons.current?.querySelector<HTMLElement>(`[data-jeton="${cible}"]`)?.focus({ preventScroll: true });
  }, [choisies]);

  return (
    <div className="flex flex-col gap-2">
      <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
        Chercher une personne
        <input
          ref={recherche}
          type="search"
          value={filtre}
          onChange={(e) => setFiltre(e.target.value)}
          placeholder="Un nom…"
          aria-controls={idListe}
          autoComplete="off"
          className={`${champ} font-normal`}
        />
      </label>
      {!unSeul && choisies.length > 0 && (
        <ul ref={jetons} aria-label="Personnes choisies" className="m-0 flex list-none flex-wrap gap-1 p-0">
          {choisies.map((id, i) => (
            <li key={id}>
              <button
                type="button"
                data-jeton={id}
                onClick={() => retirer(id, i)}
                aria-label={`Retirer ${nomDe(id)}`}
                className={`inline-flex min-h-11 items-center gap-1 rounded-full bg-tuile-lavande px-3 text-sm font-bold text-encre hover:bg-encre/10 ${focus}`}
              >
                {nomDe(id)}
                <span aria-hidden="true">✕</span>
              </button>
            </li>
          ))}
        </ul>
      )}
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <p role="status" className="sr-only">
        {chargement || enRoute ? "" : motif ? `${visibles.length} personne${visibles.length > 1 ? "s" : ""} trouvée${visibles.length > 1 ? "s" : ""}.` : ""}
      </p>
      {requete.isError && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          Impossible de charger les personnes.
        </p>
      )}
      {chargement ? (
        <p className="m-0 text-sm text-texte-discret">Chargement des personnes…</p>
      ) : visibles.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">
          {enRoute ? "Recherche…" : !motif ? "Personne à qui écrire pour l'instant." : `Personne ne correspond à « ${filtre.trim()} ».`}
        </p>
      ) : (
        <ul id={idListe} aria-label="Personnes" aria-busy={enRoute || undefined} className="relative m-0 max-h-[min(18rem,40dvh)] list-none overflow-y-auto rounded-lg border border-encre/10 p-1">
          {visibles.map((p) => (
            <li key={p.id}>
              <label className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg px-2 text-[15px] text-encre hover:bg-survol-liste has-[:checked]:bg-tuile-lavande has-[:checked]:font-bold">
                <input
                  type={unSeul ? "radio" : "checkbox"}
                  name={unSeul ? idListe : undefined}
                  checked={choisies.includes(p.id)}
                  onChange={() => basculer(p.id, p.name)}
                  className={`h-5 w-5 flex-none accent-prune ${focus}`}
                />
                <span className="min-w-0 flex-1 truncate">{p.name}</span>
                <PastilleEnLigne enLigne={Boolean(p.en_ligne)} />
              </label>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

// A 29 px icon button with its dark tooltip below (like ui/Button IconButton),
// which keeps a ref so the dialog can give the focus back to it.
function BoutonIcone({ ref, libelle, icone, onClick, plein = false }: { ref: RefObject<HTMLButtonElement | null>; libelle: string; icone: IconName; onClick: () => void; plein?: boolean }) {
  return (
    <button
      ref={ref}
      type="button"
      onClick={onClick}
      aria-haspopup="dialog"
      aria-label={libelle}
      className={`group relative inline-flex h-[29px] w-[29px] flex-none items-center justify-center rounded-icone transition-colors ${plein ? "bg-encre text-white hover:bg-prune" : "text-encre-douce hover:bg-survol-liste hover:text-encre"} ${focus}`}
    >
      <Icon name={icone} size={16} />
      <span aria-hidden="true" className="absolute right-0 top-full z-50 hidden pt-2 group-hover:block group-focus-visible:block">
        <span className="block whitespace-nowrap rounded-md bg-encre px-[9px] py-1.5 text-pastille font-bold leading-tight text-white shadow-infobulle">{libelle}</span>
      </span>
    </button>
  );
}

// ── Nouveau message direct ────────────────────────────────────────────────
export function NouveauDirect({ hubId, lien, compact = false }: { hubId: number | null; lien: (id: number) => string; compact?: boolean }) {
  const [ouvert, setOuvert] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  return (
    <>
      {compact ? (
        <BoutonIcone ref={declencheur} libelle="Nouveau message direct" icone="nouveauMessage" onClick={() => setOuvert(true)} plein />
      ) : (
        <button
          ref={declencheur}
          type="button"
          onClick={() => setOuvert(true)}
          aria-haspopup="dialog"
          className={`inline-flex min-h-11 items-center gap-1 rounded-lg px-2 text-xs font-bold text-prune hover:bg-survol-liste ${focus}`}
        >
          <span aria-hidden="true" className="text-base leading-none">
            +
          </span>
          Nouveau message direct
        </button>
      )}
      {ouvert && <DialogueNouveauDirect hubId={hubId} lien={lien} fermer={() => setOuvert(false)} retour={declencheur} />}
    </>
  );
}

function DialogueNouveauDirect({ hubId, lien, fermer, retour }: { hubId: number | null; lien: (id: number) => string; fermer: () => void; retour: RefObject<HTMLElement | null> }) {
  const sansRetour = useRef(false);
  const ouvrir = useOuvrirDirect(hubId);
  const naviguer = useNavigate();
  const [choisies, setChoisies] = useState<number[]>([]);
  const [nom, setNom] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const basculer = (id: number) => {
    setErreur(null);
    setChoisies((c) => (c.includes(id) ? c.filter((x) => x !== id) : [...c, id]));
  };
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ouvrir.isPending) return;
    if (choisies.length === 0) return setErreur("Choisis au moins une personne à qui écrire.");
    ouvrir.mutate(
      { personnes: choisies, nom: choisies.length > 1 ? nom.trim() : "" },
      {
        onSuccess: (c) => {
          // Le focus ne revient pas au bouton : la conversation ouverte le
          // prend sur son titre (#fil-titre), une fois chargée.
          sansRetour.current = true;
          fermer();
          naviguer(lien(c.id), { state: { focusTitre: true } });
        },
        onError: (err) =>
          setErreur(err instanceof ApiError && err.code === "users_not_pingable" ? "Tu ne peux pas écrire à l'une de ces personnes." : "La conversation n'a pas pu s'ouvrir. Réessaie."),
      },
    );
  };
  return (
    <Dialogue titre="Nouveau message direct" fermer={fermer} retour={retour} sansRetour={sansRetour}>
      <form onSubmit={envoyer} className="flex flex-col gap-3">
        <ChoixDePersonnes hubId={hubId} choisies={choisies} basculer={basculer} />
        {choisies.length > 1 && (
          <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
            Nom du groupe (facultatif)
            <input value={nom} onChange={(e) => setNom(e.target.value)} maxLength={80} className={`${champ} font-normal`} />
          </label>
        )}
        {erreur && (
          <p role="alert" className="m-0 text-sm font-bold text-alerte">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={fermer} className={`${bouton} text-encre-douce underline`}>
            Annuler
          </button>
          <button type="submit" aria-disabled={ouvrir.isPending || choisies.length === 0} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            {ouvrir.isPending ? "Ouverture…" : "Écrire"}
          </button>
        </div>
      </form>
    </Dialogue>
  );
}

// ── Nouveau canal ──────────────────────────────────────────────────────────
// Comme `messaging_channels#new` : le projet (seulement ceux dont on est
// membre), puis le nom ; le canal créé s'ouvre, le focus sur son titre.
export function NouveauCanal({ hubId, lien, compact = false }: { hubId: number | null; lien: (id: number) => string; compact?: boolean }) {
  const [ouvert, setOuvert] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  return (
    <>
      {compact ? (
        <BoutonIcone ref={declencheur} libelle="Nouveau canal" icone="canal" onClick={() => setOuvert(true)} />
      ) : (
        <button
          ref={declencheur}
          type="button"
          onClick={() => setOuvert(true)}
          aria-haspopup="dialog"
          className={`inline-flex min-h-11 items-center gap-1 rounded-lg px-2 text-xs font-bold text-prune hover:bg-survol-liste ${focus}`}
        >
          <span aria-hidden="true" className="text-base leading-none">
            +
          </span>
          Nouveau canal
        </button>
      )}
      {ouvert && <DialogueNouveauCanal hubId={hubId} lien={lien} fermer={() => setOuvert(false)} retour={declencheur} />}
    </>
  );
}

function DialogueNouveauCanal({ hubId, lien, fermer, retour }: { hubId: number | null; lien: (id: number) => string; fermer: () => void; retour: RefObject<HTMLElement | null> }) {
  const projets = useProjetsPourCanal(hubId, true);
  const creer = useCreerCanal(hubId);
  const naviguer = useNavigate();
  const sansRetour = useRef(false);
  const [projet, setProjet] = useState("");
  const [nom, setNom] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const liste = projets.data?.projets ?? [];
  useChampAuChargement(liste.length > 0, "nouveau-canal-projet");
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    if (!projet) return setErreur("Choisis le projet du canal.");
    if (!nom.trim()) return setErreur("Donne un nom au canal.");
    creer.mutate(
      { projet: Number(projet), nom: nom.trim() },
      {
        onSuccess: (c) => {
          sansRetour.current = true;
          fermer();
          naviguer(lien(c.id), { state: { focusTitre: true } });
        },
        onError: (err) =>
          setErreur(
            err instanceof ApiError && err.code === "project_required"
              ? "Choisis le projet du canal."
              : err instanceof ApiError && err.code === "name_required"
                ? "Donne un nom au canal."
                : "Le canal n'a pas pu être créé. Réessaie.",
          ),
      },
    );
  };
  return (
    <Dialogue titre="Nouveau canal" fermer={fermer} retour={retour} sansRetour={sansRetour}>
      {projets.isPending ? (
        <p className="m-0 text-sm text-texte-discret">Chargement des projets…</p>
      ) : projets.isError ? (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          Impossible de charger les projets.
        </p>
      ) : liste.length === 0 || !projets.data?.offert ? (
        <p className="m-0 text-[15px] text-encre-douce">Tu n'es membre d'aucun projet actif. Pour créer un canal, il faut d'abord faire partie du projet.</p>
      ) : (
        <form onSubmit={envoyer} className="flex flex-col gap-3">
          <div className="flex flex-col gap-1">
            <ListeCherchable
              etiquette="Projet"
              etiquetteVisible="text-sm font-bold text-encre-douce"
              inputId="nouveau-canal-projet"
              describedBy="nouveau-canal-projet-aide"
              options={[{ valeur: "", libelle: "Choisir un projet…" }, ...liste.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
              valeur={projet}
              onChoisir={(v) => {
                setErreur(null);
                setProjet(v);
              }}
            />
            <span id="nouveau-canal-projet-aide" className="text-sm font-normal text-texte-discret">
              Seuls les projets dont tu es membre sont proposés.
            </span>
          </div>
          <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
            Nom du canal
            <input
              value={nom}
              onChange={(e) => {
                setErreur(null);
                setNom(e.target.value);
              }}
              maxLength={80}
              placeholder="ex. organisation, idées, logistique"
              className={`${champ} font-normal`}
            />
          </label>
          {erreur && (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              {erreur}
            </p>
          )}
          <div className="flex flex-wrap justify-end gap-2">
            <button type="button" onClick={fermer} className={`${bouton} text-encre-douce underline`}>
              Annuler
            </button>
            <button type="submit" aria-disabled={creer.isPending} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
              {creer.isPending ? "Création…" : "Créer le canal"}
            </button>
          </div>
        </form>
      )}
    </Dialogue>
  );
}

// ── Le menu ··· d'une conversation ────────────────────────────────────────
type Item = { cle: string; libelle: string; agir: () => void; danger?: boolean };

function MenuEnPortail({ etiquette, items }: { etiquette: string; items: Item[] }) {
  const [ouvert, setOuvert] = useState(false);
  const [feuille, setFeuille] = useState(false);
  const [place, setPlace] = useState<CSSProperties>({ visibility: "hidden" });
  const declencheur = useRef<HTMLButtonElement>(null);
  const liste = useRef<HTMLDivElement>(null);
  const entrees = () => [...(liste.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  useLayoutEffect(() => {
    if (!ouvert || feuille) return;
    const caler = () => {
      const b = declencheur.current?.getBoundingClientRect();
      const h = liste.current?.offsetHeight ?? 0;
      if (!b) return;
      const marge = 8;
      const top = window.innerHeight - b.bottom - marge >= h + 4 ? b.bottom + 4 : Math.max(marge, b.top - h - 4);
      setPlace({ position: "fixed", top, right: Math.max(marge, window.innerWidth - b.right) });
    };
    caler();
    window.addEventListener("resize", caler);
    return () => window.removeEventListener("resize", caler);
  }, [ouvert, feuille]);

  const focusPose = useRef(false);
  useLayoutEffect(() => {
    if (!ouvert) {
      focusPose.current = false;
      return;
    }
    if (focusPose.current || (!feuille && place.visibility === "hidden")) return;
    focusPose.current = true;
    entrees()[0]?.focus({ preventScroll: true });
  }, [ouvert, feuille, place]);

  useEffect(() => {
    if (!ouvert || feuille) return;
    const dehors = (e: MouseEvent) => {
      const cible = e.target as Node;
      if (!liste.current?.contains(cible) && !declencheur.current?.contains(cible)) setOuvert(false);
    };
    document.addEventListener("mousedown", dehors);
    return () => document.removeEventListener("mousedown", dehors);
  }, [ouvert, feuille]);

  const fermer = () => {
    setOuvert(false);
    declencheur.current?.focus();
  };
  const clavier = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = entrees();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const aller = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown") aller(i + 1);
    else if (e.key === "ArrowUp") aller(i - 1);
    else if (e.key === "Home") aller(0);
    else if (e.key === "End") aller(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      fermer();
    }
  };

  const classe = `flex min-h-11 w-full items-center px-4 text-left text-[15px] hover:bg-survol-liste ${focus}`;
  return (
    <>
      <button
        ref={declencheur}
        type="button"
        aria-haspopup="menu"
        aria-expanded={ouvert}
        aria-label={etiquette}
        title={etiquette}
        onClick={() => {
          if (!ouvert) {
            setFeuille(petitEcran());
            setPlace({ visibility: "hidden" });
          }
          setOuvert((o) => !o);
        }}
        className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste md:h-[29px] md:w-[29px] md:rounded-icone md:border md:border-encre/20 md:bg-white md:text-prune md:hover:bg-canevas md:hover:text-encre-douce text-xl leading-none md:text-base ${focus}`}
      >
        <span aria-hidden="true">···</span>
      </button>
      {ouvert &&
        createPortal(
          <>
            {feuille && <div aria-hidden="true" onClick={fermer} className="fixed inset-0 z-40 bg-encre/30" />}
            <div
              ref={liste}
              role="menu"
              aria-label={etiquette}
              onKeyDown={clavier}
              data-feuille={feuille || undefined}
              style={feuille ? undefined : place}
              className={
                feuille
                  ? "fixed inset-x-0 bottom-0 z-50 rounded-t-2xl border-t border-encre/10 bg-white pb-[max(0.5rem,env(safe-area-inset-bottom))] pt-2 shadow-lg"
                  : "z-50 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white py-1 shadow-lg"
              }
            >
              {items.map((it) => (
                <button
                  key={it.cle}
                  type="button"
                  role="menuitem"
                  onClick={() => {
                    setOuvert(false);
                    declencheur.current?.focus();
                    it.agir();
                  }}
                  className={`${classe} ${it.danger ? "text-alerte" : "text-encre"}`}
                >
                  {it.libelle}
                </button>
              ))}
            </div>
          </>,
          document.body,
        )}
    </>
  );
}

export function OptionsConversation({
  hubId,
  c,
  dire,
  partir,
}: {
  hubId: number | null;
  c: Conversation;
  dire: (phrase: string) => void;
  // Revenir à la Messagerie, qui fait l'annonce (la conversation se démonte).
  partir: (annonce: string) => void;
}) {
  const sourdine = useSourdine(hubId);
  const favori = useFavori(hubId);
  const direct = c.lieu === "direct";
  const gerer = useGererDirect(hubId, c.id);
  const canal = useGererCanal(hubId, c.id);
  const archiver = useArchiverDirect(hubId, c.id);
  const [dialogue, setDialogue] = useState<"renommer" | "ajouter" | "renommer-canal" | "couverture" | "fichiers" | null>(null);

  const items: Item[] = [];
  if (!c.archive) {
    items.push({ cle: "favori", libelle: c.favori ? "Retirer des favoris" : "Ajouter aux favoris", agir: () => basculerFavori(favori, c, dire) });
  }
  // Comme la v1 : pas de sourdine sur le canal d'un projet archivé (on n'y écrit plus).
  if (!c.archive) {
    items.push({
      cle: "sourdine",
      libelle: c.sourdine ? "Réactiver les notifications" : "Mettre en sourdine",
      agir: () =>
        sourdine.mutate(
          { lieu: c.lieu, id: c.id, muet: !c.sourdine },
          {
            onSuccess: () => dire(c.sourdine ? "Notifications réactivées." : "Conversation en sourdine : plus de notification ni de pastille, sauf si l'on te mentionne."),
            onError: () => dire("Le réglage n'a pas pu être changé. Réessaie."),
          },
        ),
    });
  }
  if (direct) {
    items.push({ cle: "fichiers", libelle: "Voir tous les fichiers", agir: () => setDialogue("fichiers") });
    if (c.groupe) items.push({ cle: "renommer", libelle: "Renommer", agir: () => setDialogue("renommer") });
    // v1 (ISC-71) : seul un groupe a une image ; à deux, c'est la personne.
    if (c.groupe) items.push({ cle: "couverture", libelle: "Image de couverture", agir: () => setDialogue("couverture") });
    items.push({ cle: "ajouter", libelle: "Ajouter quelqu'un", agir: () => setDialogue("ajouter") });
  }
  // Comme la v1 (`pings/show`, `if group?`) : on ne quitte qu'un groupe ; une
  // conversation à deux reste à deux.
  if (direct && c.groupe) {
    items.push({
      cle: "quitter",
      libelle: "Quitter la conversation",
      danger: true,
      agir: () => {
        if (!window.confirm("Quitter cette conversation ?")) return;
        gerer.mutate(
          { quoi: "quitter" },
          {
            // L'annonce, c'est la Messagerie qui la fait (`partir` la lui
            // passe) : dite ici, elle partirait avec la conversation démontée.
            onSuccess: () => partir("Tu as quitté cette conversation."),
            onError: () => dire("Tu n'as pas pu quitter la conversation. Réessaie."),
          },
        );
      },
    });
  }
  // Archiver (`pings/show`, ISC-73) : pour tout le monde, sans retour ; la
  // confirmation est celle de la v1 (`ui.ping_archive_confirm`).
  if (direct) {
    items.push({
      cle: "archiver",
      libelle: "Archiver",
      danger: true,
      agir: () => {
        if (archiver.isPending || !window.confirm("Archiver cette conversation ? Elle sera retirée pour tout le monde et c'est irréversible.")) return;
        archiver.mutate(undefined, {
          onSuccess: () => partir("Conversation archivée."),
          onError: () => dire("La conversation n'a pas pu être archivée. Réessaie."),
        });
      },
    });
  }
  // Un canal : renommer (membre du projet ou admin du hub) et supprimer
  // (créateur ou admin du hub) ; le serveur dit ce qui m'est permis.
  if (!direct && c.renommable) items.push({ cle: "renommer-canal", libelle: "Renommer le canal", agir: () => setDialogue("renommer-canal") });
  if (!direct && c.supprimable) {
    const nom = c.nom_du_canal || c.nom;
    items.push({
      cle: "supprimer",
      libelle: "Supprimer le canal",
      danger: true,
      agir: () => {
        if (!window.confirm(`Supprimer le canal « ${nom} » ? Il disparaît de la Messagerie pour tout le monde. Il reste dans la corbeille du projet, d'où il peut être restauré.`)) return;
        canal.mutate(
          { quoi: "supprimer" },
          {
            onSuccess: () => partir(`Canal « ${nom} » supprimé. Il reste dans la corbeille du projet, d'où il peut être restauré.`),
            onError: () => dire("Le canal n'a pas pu être supprimé. Réessaie."),
          },
        );
      },
    });
  }
  if (items.length === 0) return null;

  return (
    <>
      <MenuEnPortail etiquette="Options de la conversation" items={items} />
      {dialogue === "renommer" && <DialogueRenommer hubId={hubId} c={c} dire={dire} fermer={() => setDialogue(null)} />}
      {dialogue === "ajouter" && <DialogueAjouter hubId={hubId} c={c} dire={dire} fermer={() => setDialogue(null)} />}
      {dialogue === "renommer-canal" && <DialogueRenommerCanal hubId={hubId} c={c} dire={dire} fermer={() => setDialogue(null)} />}
      {dialogue === "couverture" && <DialogueCouverture hubId={hubId} c={c} dire={dire} fermer={() => setDialogue(null)} />}
      {dialogue === "fichiers" && <DialogueFichiers hubId={hubId} c={c} fermer={() => setDialogue(null)} />}
    </>
  );
}

function DialogueRenommer({ hubId, c, dire, fermer }: { hubId: number | null; c: Conversation; dire: (p: string) => void; fermer: () => void }) {
  const gerer = useGererDirect(hubId, c.id);
  const [nom, setNom] = useState(c.nom_du_groupe ?? "");
  const [erreur, setErreur] = useState<string | null>(null);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (gerer.isPending) return;
    gerer.mutate(
      { quoi: "renommer", nom: nom.trim() },
      {
        onSuccess: () => {
          dire(nom.trim() ? `Conversation renommée « ${nom.trim()} ».` : "Le nom du groupe est retiré.");
          fermer();
        },
        onError: () => setErreur("Le nom n'a pas pu être changé. Réessaie."),
      },
    );
  };
  return (
    <Dialogue titre="Renommer la conversation" fermer={fermer}>
      <form onSubmit={envoyer} className="flex flex-col gap-3">
        <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
          Nom du groupe
          <input value={nom} onChange={(e) => setNom(e.target.value)} maxLength={80} className={`${champ} font-normal`} />
        </label>
        <p className="m-0 text-sm text-texte-discret">Vide, la conversation prend le nom de ses participants.</p>
        {erreur && (
          <p role="alert" className="m-0 text-sm font-bold text-alerte">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={fermer} className={`${bouton} text-encre-douce underline`}>
            Annuler
          </button>
          <button type="submit" aria-disabled={gerer.isPending} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            Renommer
          </button>
        </div>
      </form>
    </Dialogue>
  );
}

function DialogueRenommerCanal({ hubId, c, dire, fermer }: { hubId: number | null; c: Conversation; dire: (p: string) => void; fermer: () => void }) {
  const canal = useGererCanal(hubId, c.id);
  const [nom, setNom] = useState(c.nom_du_canal ?? "");
  const [erreur, setErreur] = useState<string | null>(null);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (canal.isPending) return;
    if (!nom.trim()) return setErreur("Donne un nom au canal.");
    canal.mutate(
      { quoi: "renommer", nom: nom.trim() },
      {
        onSuccess: () => {
          dire(`Canal renommé « ${nom.trim()} ».`);
          fermer();
        },
        onError: () => setErreur("Le nom n'a pas pu être changé. Réessaie."),
      },
    );
  };
  return (
    <Dialogue titre="Renommer le canal" fermer={fermer}>
      <form onSubmit={envoyer} className="flex flex-col gap-3">
        <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
          Nom du canal
          <input value={nom} onChange={(e) => setNom(e.target.value)} maxLength={80} className={`${champ} font-normal`} />
        </label>
        {erreur && (
          <p role="alert" className="m-0 text-sm font-bold text-alerte">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={fermer} className={`${bouton} text-encre-douce underline`}>
            Annuler
          </button>
          <button type="submit" aria-disabled={canal.isPending} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            Renommer
          </button>
        </div>
      </form>
    </Dialogue>
  );
}

function DialogueAjouter({ hubId, c, dire, fermer }: { hubId: number | null; c: Conversation; dire: (p: string) => void; fermer: () => void }) {
  const gerer = useGererDirect(hubId, c.id);
  const deja = useMemo(() => new Set((c.participants ?? []).map((p) => p.id)), [c.participants]);
  const nomChoisi = useRef("");
  const [choisie, setChoisie] = useState<number | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (gerer.isPending) return;
    if (choisie === null) return setErreur("Choisis la personne à ajouter.");
    const nom = nomChoisi.current;
    gerer.mutate(
      { quoi: "ajouter", personne: choisie },
      {
        onSuccess: () => {
          dire(`${nom} rejoint la conversation.`);
          fermer();
        },
        onError: (err) => setErreur(err instanceof ApiError && err.code === "users_not_pingable" ? "Tu ne peux pas ajouter cette personne." : "La personne n'a pas pu être ajoutée. Réessaie."),
      },
    );
  };
  return (
    <Dialogue titre="Ajouter quelqu'un" fermer={fermer}>
      <form onSubmit={envoyer} className="flex flex-col gap-3">
        <ChoixDePersonnes
          hubId={hubId}
          exclure={deja}
          choisies={choisie === null ? [] : [choisie]}
          basculer={(id, nom) => {
            setErreur(null);
            nomChoisi.current = nom;
            setChoisie(id);
          }}
          unSeul
        />
        {erreur && (
          <p role="alert" className="m-0 text-sm font-bold text-alerte">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={fermer} className={`${bouton} text-encre-douce underline`}>
            Annuler
          </button>
          <button type="submit" aria-disabled={gerer.isPending || choisie === null} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            Ajouter
          </button>
        </div>
      </form>
    </Dialogue>
  );
}
