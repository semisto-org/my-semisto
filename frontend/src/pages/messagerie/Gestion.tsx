import { useEffect, useId, useLayoutEffect, useMemo, useRef, useState, type CSSProperties, type FormEvent, type KeyboardEvent, type ReactNode, type RefObject } from "react";
import { createPortal } from "react-dom";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useGererDirect, useOuvrirDirect, usePersonnes, useSourdine, type Conversation, type Personne } from "../../api/messagerie";

// Gérer ses conversations, comme la v1 :
// - « Nouveau message direct » (le sélecteur `pings/_composer`) : choisir une
//   ou plusieurs personnes parmi celles à qui l'on peut écrire, et la
//   conversation qui les réunit déjà se rouvre ;
// - le menu ··· d'une conversation (`messagerie/_entete`, `pings/show`) :
//   mettre en sourdine ou réactiver ; pour un message direct, renommer le
//   groupe, ajouter quelqu'un, quitter ;
// - la pastille « En ligne » d'une personne.

const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold ${focus}`;
const champ = `min-h-11 w-full rounded-lg border border-loam-900/15 bg-white px-3 text-[15px] text-loam-900 placeholder:text-loam-500 ${focus}`;
const plat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();
const PETIT_ECRAN = "(max-width: 639px)";
const petitEcran = () => typeof window.matchMedia === "function" && window.matchMedia(PETIT_ECRAN).matches;

// ── La pastille « En ligne » ────────────────────────────────────────────────
export function PastilleEnLigne({ enLigne }: { enLigne: boolean }) {
  if (!enLigne) return null;
  return (
    <span className="inline-flex flex-none items-center">
      <span aria-hidden="true" title="En ligne" className="inline-block h-2 w-2 rounded-full bg-green-600" />
      <span className="sr-only"> (en ligne)</span>
    </span>
  );
}

// ── Une fenêtre de dialogue ─────────────────────────────────────────────────
// Modale en portail (feuille posée en bas sur un petit écran), titre, focus
// au premier champ, Tab piégé, Échap et le fond la ferment, et le focus
// revient à ce qui l'a ouverte.
export function Dialogue({ titre, fermer, retour, children }: { titre: string; fermer: () => void; retour?: RefObject<HTMLElement | null>; children: ReactNode }) {
  const boite = useRef<HTMLDivElement>(null);
  const idTitre = useId();
  const [feuille] = useState(petitEcran);
  const ouvreur = useRef<HTMLElement | null>(null);

  useEffect(() => {
    ouvreur.current = retour?.current ?? (document.activeElement as HTMLElement | null);
    // Le premier champ, sinon le premier bouton (« Fermer » est en tête).
    const premier = boite.current?.querySelector<HTMLElement>("input, textarea, select") ?? boite.current?.querySelector<HTMLElement>("button");
    premier?.focus({ preventScroll: true });
    const garde = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = garde;
      const o = ouvreur.current;
      if (o?.isConnected) o.focus({ preventScroll: true });
    };
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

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
      className={`fixed inset-0 z-[60] flex bg-loam-900/40 ${feuille ? "items-end" : "items-center justify-center p-4"}`}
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
        className={`flex max-h-[90dvh] w-full flex-col gap-3 overflow-y-auto bg-white p-4 shadow-2xl ${feuille ? "rounded-t-2xl pb-[max(1rem,env(safe-area-inset-bottom))]" : "max-w-md rounded-2xl"}`}
      >
        <div className="flex items-center gap-2">
          <h2 id={idTitre} className="m-0 min-w-0 flex-1 text-lg font-black text-brand-800">
            {titre}
          </h2>
          <button type="button" onClick={fermer} aria-label="Fermer" title="Fermer" className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-loam-600 hover:bg-loam-900/5 ${focus}`}>
            <span aria-hidden="true">✕</span>
          </button>
        </div>
        {children}
      </div>
    </div>,
    document.body,
  );
}

// ── Le sélecteur de personnes ──────────────────────────────────────────────
// Un nom filtre la liste à la frappe (accents et casse ignorés), chaque
// personne est une case à cocher ; les choisies restent en tête, en jetons
// qu'un ✕ retire.
export function ChoixDePersonnes({
  personnes,
  chargement,
  choisies,
  basculer,
  unSeul = false,
}: {
  personnes: Personne[];
  chargement: boolean;
  choisies: number[];
  basculer: (id: number) => void;
  unSeul?: boolean;
}) {
  const [filtre, setFiltre] = useState("");
  const idListe = useId();
  const motif = plat(filtre.trim());
  const visibles = motif ? personnes.filter((p) => plat(p.name).includes(motif)) : personnes;
  const nomDe = (id: number) => personnes.find((p) => p.id === id)?.name ?? "";
  return (
    <div className="flex flex-col gap-2">
      <label className="flex flex-col gap-1 text-sm font-bold text-loam-700">
        Chercher une personne
        <input type="search" value={filtre} onChange={(e) => setFiltre(e.target.value)} placeholder="Un nom…" aria-controls={idListe} autoComplete="off" className={`${champ} font-normal`} />
      </label>
      {!unSeul && choisies.length > 0 && (
        <ul aria-label="Personnes choisies" className="m-0 flex list-none flex-wrap gap-1 p-0">
          {choisies.map((id) => (
            <li key={id}>
              <button
                type="button"
                onClick={() => basculer(id)}
                aria-label={`Retirer ${nomDe(id)}`}
                className={`inline-flex min-h-11 items-center gap-1 rounded-full bg-brand-100 px-3 text-sm font-bold text-brand-800 hover:bg-brand-200 ${focus}`}
              >
                {nomDe(id)}
                <span aria-hidden="true">✕</span>
              </button>
            </li>
          ))}
        </ul>
      )}
      <p role="status" className="sr-only">
        {chargement ? "" : motif ? `${visibles.length} personne${visibles.length > 1 ? "s" : ""} trouvée${visibles.length > 1 ? "s" : ""}.` : ""}
      </p>
      {chargement ? (
        <p className="m-0 text-sm text-loam-600">Chargement des personnes…</p>
      ) : visibles.length === 0 ? (
        <p className="m-0 text-sm text-loam-600">{personnes.length === 0 ? "Personne à qui écrire pour l'instant." : `Personne ne correspond à « ${filtre.trim()} ».`}</p>
      ) : (
        <ul id={idListe} aria-label="Personnes" className="m-0 max-h-[min(18rem,40dvh)] list-none overflow-y-auto rounded-lg border border-loam-900/10 p-1">
          {visibles.map((p) => (
            <li key={p.id}>
              <label className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg px-2 text-[15px] text-loam-800 hover:bg-loam-50 has-[:checked]:bg-brand-50 has-[:checked]:font-bold">
                <input
                  type={unSeul ? "radio" : "checkbox"}
                  name={unSeul ? idListe : undefined}
                  checked={choisies.includes(p.id)}
                  onChange={() => basculer(p.id)}
                  className={`h-5 w-5 flex-none accent-brand-600 ${focus}`}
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

// ── Nouveau message direct ────────────────────────────────────────────────
export function NouveauDirect({ hubId, lien }: { hubId: number | null; lien: (id: number) => string }) {
  const [ouvert, setOuvert] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  return (
    <>
      <button
        ref={declencheur}
        type="button"
        onClick={() => setOuvert(true)}
        aria-haspopup="dialog"
        className={`inline-flex min-h-11 items-center gap-1 rounded-lg px-2 text-xs font-bold text-brand-700 hover:bg-brand-50 ${focus}`}
      >
        <span aria-hidden="true" className="text-base leading-none">
          +
        </span>
        Nouveau message direct
      </button>
      {ouvert && <DialogueNouveauDirect hubId={hubId} lien={lien} fermer={() => setOuvert(false)} retour={declencheur} />}
    </>
  );
}

function DialogueNouveauDirect({ hubId, lien, fermer, retour }: { hubId: number | null; lien: (id: number) => string; fermer: () => void; retour: RefObject<HTMLElement | null> }) {
  const personnes = usePersonnes(hubId, true);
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
          fermer();
          naviguer(lien(c.id));
          // La conversation prend le focus sur son titre (Fil le pose à l'ouverture).
        },
        onError: (err) =>
          setErreur(err instanceof ApiError && err.code === "users_not_pingable" ? "Tu ne peux pas écrire à l'une de ces personnes." : "La conversation n'a pas pu s'ouvrir. Réessaie."),
      },
    );
  };
  return (
    <Dialogue titre="Nouveau message direct" fermer={fermer} retour={retour}>
      <form onSubmit={envoyer} className="flex flex-col gap-3">
        <ChoixDePersonnes personnes={personnes.data ?? []} chargement={personnes.isPending} choisies={choisies} basculer={basculer} />
        {personnes.isError && <p className="m-0 text-sm font-bold text-humus-700">Impossible de charger les personnes.</p>}
        {choisies.length > 1 && (
          <label className="flex flex-col gap-1 text-sm font-bold text-loam-700">
            Nom du groupe (facultatif)
            <input value={nom} onChange={(e) => setNom(e.target.value)} maxLength={80} className={`${champ} font-normal`} />
          </label>
        )}
        {erreur && (
          <p role="alert" className="m-0 text-sm font-bold text-humus-700">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={fermer} className={`${bouton} text-loam-700 underline`}>
            Annuler
          </button>
          <button type="submit" aria-disabled={ouvrir.isPending || choisies.length === 0} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            {ouvrir.isPending ? "Ouverture…" : "Écrire"}
          </button>
        </div>
      </form>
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

  const classe = `flex min-h-11 w-full items-center px-4 text-left text-[15px] hover:bg-loam-900/5 ${focus}`;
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
        className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-xl leading-none text-loam-600 hover:bg-loam-900/5 ${focus}`}
      >
        <span aria-hidden="true">···</span>
      </button>
      {ouvert &&
        createPortal(
          <>
            {feuille && <div aria-hidden="true" onClick={fermer} className="fixed inset-0 z-40 bg-loam-900/30" />}
            <div
              ref={liste}
              role="menu"
              aria-label={etiquette}
              onKeyDown={clavier}
              data-feuille={feuille || undefined}
              style={feuille ? undefined : place}
              className={
                feuille
                  ? "fixed inset-x-0 bottom-0 z-50 rounded-t-2xl border-t border-loam-200 bg-white pb-[max(0.5rem,env(safe-area-inset-bottom))] pt-2 shadow-lg"
                  : "z-50 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-loam-200 bg-white py-1 shadow-lg"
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
                  className={`${classe} ${it.danger ? "text-humus-700" : "text-loam-900"}`}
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
  quitter,
}: {
  hubId: number | null;
  c: Conversation;
  dire: (phrase: string) => void;
  quitter: () => void;
}) {
  const sourdine = useSourdine(hubId);
  const direct = c.lieu === "direct";
  const gerer = useGererDirect(hubId, c.id);
  const [dialogue, setDialogue] = useState<"renommer" | "ajouter" | null>(null);

  const items: Item[] = [];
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
    if (c.groupe) items.push({ cle: "renommer", libelle: "Renommer", agir: () => setDialogue("renommer") });
    items.push({ cle: "ajouter", libelle: "Ajouter quelqu'un", agir: () => setDialogue("ajouter") });
    items.push({
      cle: "quitter",
      libelle: "Quitter la conversation",
      danger: true,
      agir: () => {
        if (!window.confirm("Quitter cette conversation ?")) return;
        gerer.mutate(
          { quoi: "quitter" },
          {
            onSuccess: () => {
              dire("Tu as quitté cette conversation.");
              quitter();
            },
            onError: () => dire("Tu n'as pas pu quitter la conversation. Réessaie."),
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
        <label className="flex flex-col gap-1 text-sm font-bold text-loam-700">
          Nom du groupe
          <input value={nom} onChange={(e) => setNom(e.target.value)} maxLength={80} className={`${champ} font-normal`} />
        </label>
        <p className="m-0 text-sm text-loam-600">Vide, la conversation prend le nom de ses participants.</p>
        {erreur && (
          <p role="alert" className="m-0 text-sm font-bold text-humus-700">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={fermer} className={`${bouton} text-loam-700 underline`}>
            Annuler
          </button>
          <button type="submit" aria-disabled={gerer.isPending} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            Renommer
          </button>
        </div>
      </form>
    </Dialogue>
  );
}

function DialogueAjouter({ hubId, c, dire, fermer }: { hubId: number | null; c: Conversation; dire: (p: string) => void; fermer: () => void }) {
  const personnes = usePersonnes(hubId, true);
  const gerer = useGererDirect(hubId, c.id);
  const deja = useMemo(() => new Set((c.participants ?? []).map((p) => p.id)), [c.participants]);
  const proposables = (personnes.data ?? []).filter((p) => !deja.has(p.id));
  const [choisie, setChoisie] = useState<number | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (gerer.isPending) return;
    if (choisie === null) return setErreur("Choisis la personne à ajouter.");
    const nom = proposables.find((p) => p.id === choisie)?.name ?? "";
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
          personnes={proposables}
          chargement={personnes.isPending}
          choisies={choisie === null ? [] : [choisie]}
          basculer={(id) => {
            setErreur(null);
            setChoisie(id);
          }}
          unSeul
        />
        {erreur && (
          <p role="alert" className="m-0 text-sm font-bold text-humus-700">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={fermer} className={`${bouton} text-loam-700 underline`}>
            Annuler
          </button>
          <button type="submit" aria-disabled={gerer.isPending || choisie === null} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            Ajouter
          </button>
        </div>
      </form>
    </Dialogue>
  );
}
