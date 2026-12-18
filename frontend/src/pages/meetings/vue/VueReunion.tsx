import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { useMe } from "../../../api/me";
import { useEditPoint, useFinishPoint, useMoveSlide, useMoveToPoint, useReorderPoints, type AgendaPoint, type MeetingPage } from "../../../api/meetings";
import { Visage } from "./Visage";
import { focus } from "../../academy/CadreAcademy";
import { refusal, type Feedback } from "../Common";
import { Centre } from "./Centre";
import { Cloture } from "./Cloture";
import { Decider, type DeciderHandle } from "./Decider";
import { DecisionsDeCloture, ListeDecisions, NouvelleDecision, type DecisionHandle } from "./Decisions";
import { OrdreDuJour } from "./OrdreDuJour";
import { Tiroir } from "./Tiroir";
import { VisionneuseMobile } from "./Slides";
import { VueSlides, type OngletSlides } from "./VueSlides";
import { finDeLaReunion, heure, numeros, termine } from "./calculs";

// LA VUE RÉUNION (Michael, 2026-12-17, d'après le « mode réunion » de Claudy et
// la maquette « Vue réunion en cours ») : pendant la réunion, la page laisse la
// place à un écran plein, sans rail ni My Bar. En haut, la barre sombre (la
// réunion, ses heures, qui est là, où on en est, « Terminer ») ; à gauche
// l'ordre du jour, qui se vide à mesure que les points se terminent ; au centre
// le point, son chrono et ses notes ; à droite ce qu'on en tire ; en bas, le
// tiroir des tâches de la réunion. Sur téléphone, trois onglets (Notes,
// Décider, Points) et « Traité » toujours sous le pouce.

export const VUE_REUNION_KEY = "semisto.vue-reunion";

export function vueReunionVoulue(id: number): boolean {
  try {
    return window.sessionStorage.getItem(`${VUE_REUNION_KEY}:${id}`) !== "off";
  } catch {
    return true;
  }
}

export function retenirVueReunion(id: number, on: boolean) {
  try {
    const cle = `${VUE_REUNION_KEY}:${id}`;
    if (on) window.sessionStorage.removeItem(cle);
    else window.sessionStorage.setItem(cle, "off");
  } catch {
    // Navigation privée : le choix vaut pour cet affichage.
  }
}

type Onglet = "notes" | "decider" | "points";

export function VueReunion({ m, feedback, onQuitter }: { m: MeetingPage; feedback: Feedback; onQuitter: () => void }) {
  const me = useMe().data;
  const organise = m.can_organize;
  const [vu, setVu] = useState<number | null>(null);
  const [onglet, setOnglet] = useState<Onglet>("notes");
  const [tiroir, setTiroir] = useState(false);
  const [cloture, setCloture] = useState(false);
  const [rebond, setRebond] = useState(0);
  const [rebondDecision, setRebondDecision] = useState(0);
  const decider = useRef<DeciderHandle>(null);
  const decision = useRef<DecisionHandle>(null);
  const finir = useFinishPoint(m.id);
  const passer = useMoveToPoint(m.id);
  const reordonner = useReorderPoints(m.id);
  const [ordre, setOrdre] = useState<number[] | null>(null);
  // Les slides du point : la vue 2/3 + 1/3 (ordinateur) ou la visionneuse (téléphone).
  const [slides, setSlides] = useState(false);
  const [ongletSlides, setOngletSlides] = useState<OngletSlides>("partage");
  const [visionneuse, setVisionneuse] = useState(false);
  const bougerSlide = useMoveSlide(m.id, me ? { id: me.id, name: me.first_name?.trim() || me.name } : null);
  const allonger = useEditPoint(m.id);

  // L'ordre affiché : celui qu'on vient de poser au glisser, le temps que le
  // serveur le confirme, sinon celui de la réunion.
  const agenda = useMemo(() => {
    if (!ordre) return m.agenda;
    const parId = new Map(m.agenda.map((p) => [p.id, p]));
    const tries = ordre.map((id) => parId.get(id)).filter((p): p is AgendaPoint => Boolean(p));
    return tries.length === m.agenda.length ? tries : m.agenda;
  }, [m.agenda, ordre]);
  useEffect(() => setOrdre(null), [m.agenda]);

  const courant = agenda.find((p) => p.state === "current") ?? null;
  const affiche = agenda.find((p) => p.id === vu) ?? courant ?? agenda.find((p) => !termine(p)) ?? agenda[agenda.length - 1] ?? null;
  const nums = useMemo(() => numeros(agenda), [agenda]);
  const totalPoints = nums.size;
  const traites = agenda.filter((p) => p.kind === "point" && termine(p)).length;

  // Le point vu suit le curseur : quand la réunion avance, on revient au point en cours.
  useEffect(() => setVu(null), [courant?.id]);
  // Un point sans slides ferme la vue slides.
  const deck = affiche?.slides ?? null;
  useEffect(() => {
    if (!deck) {
      setSlides(false);
      setVisionneuse(false);
    }
  }, [deck]);
  const afficherSlides = () => {
    if (window.matchMedia?.("(min-width: 1024px)").matches ?? true) {
      setOngletSlides("partage");
      setSlides(true);
    } else setVisionneuse(true);
  };
  const plus5 = () => {
    if (!courant || allonger.isPending) return;
    allonger.mutate(
      { pointId: courant.id, duration_minutes: (courant.duration_minutes ?? 0) + 5 },
      { onSuccess: () => feedback.announce(`« ${courant.title} » : 5 minutes de plus.`), onError: (e) => feedback.announce(refusal(e)) },
    );
  };

  // Sous la vue, la page ne défile plus.
  useEffect(() => {
    const avant = document.documentElement.style.overflow;
    document.documentElement.style.overflow = "hidden";
    return () => {
      document.documentElement.style.overflow = avant;
    };
  }, []);

  const terminerLePoint = () => {
    if (!courant || finir.isPending) return;
    const titre = courant.kind === "pause" ? courant.title || "La pause" : `« ${courant.title} »`;
    finir.mutate(undefined, {
      onSuccess: () => {
        feedback.announce(`${titre} ${courant.kind === "pause" ? "est terminée" : "est traité"}.`);
      },
      onError: (e) => feedback.announce(refusal(e)),
    });
  };

  const passerA = (p: AgendaPoint) => {
    if (passer.isPending) return;
    passer.mutate(p.id, {
      onSuccess: () => feedback.announce(`On passe à « ${p.title || "Pause"} ».`),
      onError: (e) => feedback.announce(refusal(e)),
    });
  };

  const deplacer = (ids: number[]) => {
    setOrdre(ids);
    reordonner.mutate(ids, {
      onError: (e) => {
        setOrdre(null);
        feedback.announce(refusal(e));
      },
    });
  };

  // Raccourcis : T traité, N une tâche, D une décision. Jamais en écrivant.
  const raccourcis = useRef({ terminerLePoint, organise, courant, ecrit: m.can_write, slides });
  raccourcis.current = { terminerLePoint, organise, courant, ecrit: m.can_write, slides };
  useEffect(() => {
    const surTouche = (e: KeyboardEvent) => {
      if (e.metaKey || e.ctrlKey || e.altKey || e.defaultPrevented) return;
      const cible = e.target as HTMLElement | null;
      if (cible && (cible.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(cible.tagName))) return;
      if (document.querySelector("dialog[open]")) return;
      const k = e.key.toLowerCase();
      if (k === "t" && raccourcis.current.organise && raccourcis.current.courant) {
        e.preventDefault();
        raccourcis.current.terminerLePoint();
      } else if (k === "n") {
        e.preventDefault();
        if (raccourcis.current.slides) setOngletSlides("taches");
        else setOnglet("decider");
        requestAnimationFrame(() => decider.current?.focusTache());
      } else if (k === "d" && raccourcis.current.ecrit) {
        e.preventDefault();
        if (raccourcis.current.slides) setOngletSlides("decisions");
        else setOnglet("decider");
        requestAnimationFrame(() => decision.current?.focus());
      }
    };
    window.addEventListener("keydown", surTouche);
    return () => window.removeEventListener("keydown", surTouche);
  }, []);

  const fin = finDeLaReunion(m);
  const presents = new Set(m.attendees);
  const visages = [...new Set([...m.organizers, ...m.participants, ...m.attendees])];

  const centre = (
    <Centre
      m={m}
      point={affiche}
      numero={affiche ? (nums.get(affiche.id) ?? null) : null}
      totalPoints={totalPoints}
      feedback={feedback}
      onTraite={terminerLePoint}
      onPasser={passerA}
      enCours={finir.isPending || passer.isPending}
      onTaches={() => setTiroir(true)}
      onAfficherSlides={afficherSlides}
    />
  );
  const ordreDuJour = (
    <OrdreDuJour
      m={m}
      agenda={agenda}
      nums={nums}
      vu={affiche?.id ?? null}
      onVoir={(p) => {
        setVu(p.id === courant?.id ? null : p.id);
        setOnglet("notes");
      }}
      onDeplacer={deplacer}
      feedback={feedback}
    />
  );
  const colonneDecider = (
    <Decider
      ref={decider}
      m={m}
      me={me}
      feedback={feedback}
      onAjout={() => setRebond((n) => n + 1)}
      decisions={m.can_write ? <NouvelleDecision ref={decision} m={m} feedback={feedback} onAjout={() => setRebondDecision((n) => n + 1)} /> : undefined}
    />
  );
  const nouvelleDecision = () => {
    setOnglet("decider");
    setTiroir(false);
    requestAnimationFrame(() => decision.current?.focus());
  };

  return createPortal(
    <div
      className="fixed inset-0 z-[60] flex flex-col bg-canevas text-encre"
      data-testid="meeting-focus-view"
      role="region"
      aria-label={`Réunion en cours : ${m.title}`}
    >
      {/* La barre du haut */}
      <header className="flex h-14 flex-none items-center gap-3 bg-encre px-3 text-white sm:h-[68px] sm:gap-5 sm:px-6" data-testid="focus-topbar">
        <span role="img" aria-label="Réunion en cours" title="Réunion en cours" className="h-3 w-3 flex-none rounded-full bg-[#5fae64] shadow-[0_0_0_4px_rgba(95,174,100,0.25)]" />
        <div className="flex min-w-0 flex-1 items-baseline gap-3">
          <h1 className="m-0 truncate text-[17px] font-black sm:text-[21px]">{m.title}</h1>
          {m.starts_at && (
            <span className="hidden flex-none text-sm text-texte-sur-encre sm:inline" data-testid="focus-hours">
              {heure(m.starts_at)}
              {fin && <> → {heure(fin)}</>}
            </span>
          )}
        </div>
        {visages.length > 0 && (
          <ul className="m-0 hidden list-none items-center p-0 xl:flex" aria-label="Qui est là" data-testid="focus-faces">
            {visages.slice(0, 10).map((nom, i) => (
              <li key={nom} title={presents.has(nom) || presents.size === 0 ? nom : `${nom} (pas encore là)`} className={i ? "-ml-[7px]" : ""}>
                <Visage name={nom} size={32} bague="var(--color-encre)" absent={presents.size > 0 && !presents.has(nom)} />
              </li>
            ))}
            {visages.length > 10 && <li className="ml-2 text-sm text-texte-sur-encre">+{visages.length - 10}</li>}
          </ul>
        )}
        {totalPoints > 0 && (
          <div className="hidden flex-none items-center gap-3 md:flex" data-testid="focus-progress">
            <span className="whitespace-nowrap text-[15px] font-black">
              {courant?.kind === "pause" ? "Pause" : `Point ${Math.min(totalPoints, courant && nums.get(courant.id) ? (nums.get(courant.id) ?? 1) : traites + 1)} sur ${totalPoints}`}
            </span>
            <span className="block h-2 w-40 overflow-hidden rounded-full bg-white/16" aria-hidden="true">
              <span className="block h-full rounded-full bg-point-miel transition-[width] duration-500" style={{ width: `${Math.max(4, (traites / totalPoints) * 100)}%` }} />
            </span>
          </div>
        )}
        {organise && (
          <button type="button" onClick={() => setCloture(true)} className={`h-10 flex-none rounded-full border-[1.5px] border-white/55 px-4 text-sm font-bold text-white hover:bg-white/10 ${focus}`} data-testid="focus-end">
            Terminer
          </button>
        )}
        <button
          type="button"
          onClick={onQuitter}
          aria-label="Quitter la vue réunion"
          title="Quitter la vue réunion"
          className={`grid h-10 w-10 flex-none place-items-center rounded-full bg-white/10 text-white hover:bg-white/20 ${focus}`}
          data-testid="focus-leave"
        >
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true">
            <path d="M9 4H5a1 1 0 0 0-1 1v4M15 4h4a1 1 0 0 1 1 1v4M9 20H5a1 1 0 0 1-1-1v-4M15 20h4a1 1 0 0 0 1-1v-4" />
          </svg>
        </button>
      </header>

      {/* Téléphone et tablette : trois onglets */}
      <div role="tablist" aria-label="Vue réunion" className="flex flex-none gap-1 border-b border-encre/9 bg-canevas px-3 pt-2 lg:hidden" data-testid="focus-tabs">
        {(
          [
            ["notes", "Notes"],
            ["decider", "Décider"],
            ["points", "Points"],
          ] as const
        ).map(([cle, libelle]) => (
          <button
            key={cle}
            type="button"
            role="tab"
            aria-selected={onglet === cle}
            onClick={() => setOnglet(cle)}
            className={`-mb-px min-h-11 flex-1 border-b-[3px] px-2 text-[15px] font-bold ${onglet === cle ? "border-encre text-encre" : "border-transparent text-texte-discret"} ${focus}`}
          >
            {libelle}
          </button>
        ))}
      </div>

      {slides && affiche && deck ? (
        <VueSlides
          m={m}
          me={me}
          point={affiche}
          deck={deck}
          feedback={feedback}
          onglet={ongletSlides}
          setOnglet={setOngletSlides}
          onFermer={() => setSlides(false)}
          onTraite={terminerLePoint}
          onPlus5={plus5}
          taches={<Decider ref={decider} m={m} me={me} feedback={feedback} onAjout={() => setRebond((n) => n + 1)} />}
          decisions={
            <div className="flex flex-col gap-8 px-4 pt-2 pb-10">
              {m.can_write && <NouvelleDecision ref={decision} m={m} feedback={feedback} onAjout={() => setRebondDecision((n) => n + 1)} />}
              <ListeDecisions m={m} feedback={feedback} onNouvelle={() => decision.current?.focus()} />
            </div>
          }
        />
      ) : (
      <div className="min-h-0 flex-1 lg:grid lg:grid-cols-[300px_minmax(0,1fr)_340px] xl:grid-cols-[312px_minmax(0,1fr)_352px]">
        <Panneau visible={onglet === "points"} className="border-encre/9 lg:border-r" label="Ordre du jour">
          {ordreDuJour}
        </Panneau>
        <Panneau visible={onglet === "notes"} className="" label="Le point" principal>
          {centre}
        </Panneau>
        <Panneau visible={onglet === "decider"} className="border-encre/9 bg-[#fbf8f2] lg:border-l" label="Décider">
          {colonneDecider}
        </Panneau>
      </div>
      )}

      <Tiroir m={m} feedback={feedback} ouvert={tiroir} onOuvrir={setTiroir} rebond={rebond + rebondDecision} barreMobile={onglet !== "notes"} nbDecisions={m.decisions?.length ?? 0} decisions={<ListeDecisions m={m} feedback={feedback} onNouvelle={nouvelleDecision} />} onNouvelle={() => {
        setOnglet("decider");
        setTiroir(false);
        requestAnimationFrame(() => decider.current?.focusTache());
      }} />

      {visionneuse && affiche && deck && (
        <VisionneuseMobile
          deck={deck}
          titre={affiche.title}
          onFermer={() => setVisionneuse(false)}
          onAller={(n) => {
            const cible = Math.max(0, Math.min(deck.count - 1, n));
            if (cible !== deck.current_index) bougerSlide.mutate({ itemId: affiche.id, index: cible }, { onError: (e) => feedback.announce(refusal(e)) });
          }}
        />
      )}

      {cloture && <Cloture m={m} feedback={feedback} onFermer={() => setCloture(false)} decisions={{ n: m.decisions?.length ?? 0, liste: <DecisionsDeCloture m={m} /> }} />}
    </div>,
    document.body,
  );
}

// Une colonne sur grand écran, un onglet sur petit : la même chose, montrée
// toujours (lg) ou seulement quand son onglet est choisi.
function Panneau({ visible, className, label, principal = false, children }: { visible: boolean; className: string; label: string; principal?: boolean; children: ReactNode }) {
  return (
    <section data-principal={principal || undefined} aria-label={label} className={`h-full min-h-0 min-w-0 overflow-y-auto overscroll-contain ${visible ? "block" : "hidden"} lg:block ${className}`}>
      {children}
    </section>
  );
}
