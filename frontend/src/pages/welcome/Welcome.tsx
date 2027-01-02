import { Fragment, useEffect, useRef, type KeyboardEvent } from "react";
import { createPortal } from "react-dom";
import { Link, Navigate, useLocation, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMyWelcome, type MyWelcome } from "../../api/myWelcome";
import { Avatar } from "../../ui/Avatar";
import { Failure, initialFailure } from "../../ui/Failure";
import { useFocusToArrival } from "../project/arrivalAnnouncement";

// La visite d'accueil, d'après `WelcomeController#projects` et `#discover` de
// la v1 : après avoir posé son mot de passe (page publique, rendue par Rails),
// la personne voit SES projets, puis trois découvertes nourries du réel de son
// hub (Nova, les outils d'un projet, les réunions). « Passer » est visible à
// chaque écran et mène au même endroit que la dernière découverte : l'accueil,
// où la fête l'attend (`ArrivalCelebration`).

// Le fil complet est celui du layout Rails : deux étapes publiques (ton nom,
// ton mot de passe), puis les quatre d'ici.
const STEPS = ["projects", "nova", "tools", "meetings"] as const;
type Step = (typeof STEPS)[number];
const ALREADY_DONE = 2;
const TOTAL = ALREADY_DONE + STEPS.length;
const NAMES: Record<Step, string> = { projects: "Tes équipes et activités", nova: "Nova", tools: "Les outils", meetings: "Les réunions" };

// Le fond doux d'un pôle : sa couleur à 12 %, comme `pole_soft_bg` de la v1.
function softBackground(hex: string) {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16));
  return `rgba(${r},${g},${b},0.12)`;
}

const cardClass = "rounded-2xl bg-white px-4 py-3";
const subtitleClass = "mt-6 text-xs font-bold uppercase tracking-wide text-texte-discret";
const badgeClass = "rounded-full bg-tuile-pousse px-3 py-1 text-sm font-bold text-encre";
const classeButtonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full bg-encre px-6 font-bold text-white no-underline hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune sm:w-auto";
const passClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold text-texte-discret underline-offset-2 hover:text-encre hover:underline focus-visible:outline-2 focus-visible:outline-prune";

export function Welcome() {
  const { step: param } = useParams();
  const step: Step = param === undefined ? "projects" : (STEPS.find((e) => e === param) ?? "projects");
  const query = useMyWelcome();
  const navigate = useNavigate();
  const title = useRef<HTMLHeadingElement>(null);
  const w = query.data;
  const off = query.error instanceof ApiError && query.error.code === "not_found";
  const failure = initialFailure(query);
  useFocusToArrival(w ? `bienvenue-${step}` : failure ? "echec" : null, title);

  // Un pas inconnu dans l'adresse revient au premier écran.
  if (param !== undefined && !STEPS.some((e) => e === param)) return <Navigate to="/welcome" replace />;
  // Éteint, la visite n'existe pas : comme la v1, rien ne l'annonce.
  if (off) return <Navigate to="/" replace />;

  const position = STEPS.indexOf(step);
  const next = STEPS[position + 1];
  const finish = () => navigate("/", { state: { celebration: true } });
  const firstName = w ? w.person.first_name || w.person.name : "";

  return (
    <div className="flex max-w-xl flex-col gap-1 pb-10" data-testid="bienvenue">
      <p className="m-0 text-xs font-bold uppercase tracking-[.13em] text-texte-discret">Écran d'accueil</p>
      <p className="mt-1 mb-4 text-sm text-texte-discret" data-testid="bienvenue-etape">
        Étape {ALREADY_DONE + position + 1} sur {TOTAL} · {NAMES[step]}
      </p>
      {!w && !failure ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de ta visite…
        </p>
      ) : !w ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-3xl font-black text-encre focus:outline-none">
            Ta visite
          </h1>
          <Failure what="ta visite" query={query} testId="bienvenue-echec" />
        </>
      ) : (
        <Fragment key={step}>
          {step !== "projects" && (
            <p className="m-0 mb-1.5 text-sm font-bold text-ton-succes">
              Découverte {position} sur {STEPS.length - 1}
            </p>
          )}
          <Content step={step} w={w} first_name={firstName} title={title} />
          <div className="mt-8 flex flex-col gap-3 border-t border-encre/10 pt-6 sm:flex-row-reverse sm:items-center sm:justify-between">
            {next ? (
              <Link to={`/welcome/${next}`} className={classeButtonClass} data-testid="bienvenue-suivant">
                {step === "projects" ? "Trois choses à voir" : "Suivant"}
              </Link>
            ) : (
              <button type="button" onClick={finish} className={classeButtonClass} data-testid="bienvenue-finir">
                C'est parti !
              </button>
            )}
            <button type="button" onClick={finish} className={passClass} data-testid="bienvenue-passer">
              Passer
            </button>
          </div>
        </Fragment>
      )}
    </div>
  );
}

function Title({ title: title, children, under }: { title: React.RefObject<HTMLHeadingElement | null>; children: React.ReactNode; under?: string }) {
  return (
    <>
      <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(1.8rem,5vw,2.4rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">
        {children}
      </h1>
      {under && <p className="mt-2 mb-5 text-[15px] leading-relaxed text-texte-discret">{under}</p>}
    </>
  );
}

function Content({ step: step, w, first_name: firstName, title: title }: { step: Step; w: MyWelcome; first_name: string; title: React.RefObject<HTMLHeadingElement | null> }) {
  if (step === "projects")
    return (
      <>
        <Title title={title} under={w.projects.length ? "Voilà ce qui t'est ouvert aujourd'hui. Chaque équipe et chaque activité a ses membres et ses outils." : undefined}>
          {`Tes équipes et activités, ${firstName}`}
        </Title>
        {w.projects.length ? (
          <ul className="m-0 mt-2 grid list-none gap-2.5 p-0 sm:grid-cols-2" data-testid="bienvenue-projets">
            {w.projects.map((p) => (
              <li key={p.id} className="min-w-0 rounded-2xl bg-white p-4">
                <span className="flex items-center gap-2">
                  <span aria-hidden="true" className="h-2.5 w-2.5 flex-none rounded-full" style={{ backgroundColor: p.pole?.color ?? "#5b5781" }} />
                  <span className="min-w-0 font-bold text-encre [overflow-wrap:anywhere]">{p.name}</span>
                </span>
                <span
                  className={`mt-2 inline-block rounded-full px-2.5 py-0.5 text-xs font-bold ${p.pole ? "" : "bg-encre/7 text-encre-douce"}`}
                  style={p.pole ? { color: p.pole.color, background: softBackground(p.pole.color) } : undefined}
                >
                  {p.pole?.label ?? "Sans pôle"}
                </span>
              </li>
            ))}
          </ul>
        ) : (
          <div className="mt-3 rounded-[20px] bg-tuile-lavande px-5 py-6 text-center" data-testid="bienvenue-projets-vide">
            <h2 className="m-0 text-base font-bold text-encre">Rien ne t'est encore ouvert</h2>
            <p className="mx-auto mt-1.5 max-w-sm text-sm leading-relaxed text-encre">Ça viendra : quelqu'un t'y invitera. Rien ne t'empêche de continuer la visite.</p>
          </div>
        )}
      </>
    );

  if (step === "nova")
    return (
      <>
        <Title title={title} under="Elle fait partie de tes équipes et travaille avec les mêmes outils que toi. On lui parle comme aux autres.">
          Nova, ta coéquipière
        </Title>
        <div className={`${cardClass} flex items-center gap-3.5 py-3.5`}>
          <Avatar name={w.nova.name ?? "Nova"} size={44} />
          <p className="m-0 text-sm text-texte-discret">
            Elle t'accompagne déjà sur <strong>{w.nova.projects_count}</strong> de tes équipes et activités.
          </p>
        </div>
        <h2 className={subtitleClass}>Trois façons de lui parler</h2>
        <ul className="m-0 mt-3 list-none space-y-2.5 p-0">
          {[
            ["Écris @nova dans un commentaire", "Elle répond dans le fil, à sa place, et toute l'équipe lit la réponse."],
            ["Écris-lui depuis la barre latérale", "Pour une question qui ne regarde que toi. Le raccourci est ⇧ + S."],
            ["Laisse-la tenir le compte rendu", "Elle écoute la réunion, rédige le compte rendu et propose les tâches à retenir."],
          ].map(([t, b]) => (
            <li key={t} className={cardClass}>
              <p className="m-0 font-bold text-encre">{t}</p>
              <p className="m-0 mt-0.5 text-sm text-texte-discret">{b}</p>
            </li>
          ))}
        </ul>
        <h2 className={subtitleClass}>Ce qu'elle sait déjà, ici</h2>
        {w.nova.skills.length ? (
          <ul className="m-0 mt-3 flex list-none flex-wrap gap-1.5 p-0" data-testid="bienvenue-savoirs">
            {w.nova.skills.map((s) => (
              <li key={s} className={badgeClass}>
                {s}
              </li>
            ))}
          </ul>
        ) : (
          <p className="mt-3 text-sm text-texte-discret">Ton équipe ne lui a pas encore écrit de savoirs : ça se pose dans les réglages du hub.</p>
        )}
      </>
    );

  if (step === "tools")
    return (
      <>
        <Title title={title} under="Une équipe range ses outils sur sa page. Tu ouvres ce dont tu as besoin, tu ignores le reste.">
          Les outils d'une équipe
        </Title>
        {w.tools.project ? (
          <>
            <p className="m-0 text-sm text-texte-discret">
              Voici le dock de <strong>{w.tools.project.name}</strong>, tel qu'il est en ce moment.
            </p>
            {w.tools.items.length ? (
              <ul className="m-0 mt-4 grid list-none grid-cols-2 gap-2.5 p-0 sm:grid-cols-3" data-testid="bienvenue-outils">
                {w.tools.items.map((t) => (
                  <li key={t.id} className="rounded-2xl bg-white px-3 py-4 text-center text-sm font-semibold leading-snug text-encre">
                    {t.name}
                  </li>
                ))}
              </ul>
            ) : (
              <p className="mt-4 text-sm text-texte-discret">Cette équipe n'a pas encore d'outil installé.</p>
            )}
            <p className="mt-4 text-sm text-texte-discret">Chaque équipe choisit les siens, et le hub peut en éteindre pour tout le monde.</p>
          </>
        ) : (
          <div className="rounded-[20px] bg-tuile-lavande px-5 py-6 text-center">
            <h2 className="m-0 text-base font-bold text-encre">Rien ne t'est encore ouvert</h2>
            <p className="mx-auto mt-1.5 max-w-sm text-sm text-encre">Tu verras ce dock dès qu'on t'aura ouvert une équipe ou une activité.</p>
          </div>
        )}
      </>
    );

  return (
    <>
      <Title title={title} under="My Semisto tient la réunion avec toi, avant, pendant et après. Rien ne se perd entre deux séances.">
        Le facilitateur de réunion
      </Title>
      <ol className="m-0 list-none space-y-2.5 p-0">
        {[
          ["Avant", "L'ordre du jour se prépare à plusieurs, et chacun y ajoute son point."],
          ["Pendant", "Les notes s'écrivent en direct, visibles de tous les participants."],
          ["Après", "Nova rédige le compte rendu et propose les tâches à retenir, que tu tries d'un clic."],
          ["Ensuite", "La prochaine édition se planifie depuis la réunion qui vient de se terminer."],
        ].map(([t, b], i) => (
          <li key={t} className={`${cardClass} flex gap-3.5`}>
            <span className="flex h-7 w-7 flex-none items-center justify-center rounded-full bg-tuile-pousse text-xs font-bold text-encre">{i + 1}</span>
            <span>
              <span className="block font-bold text-encre">{t}</span>
              <span className="mt-0.5 block text-sm text-texte-discret">{b}</span>
            </span>
          </li>
        ))}
      </ol>
      <h2 className={subtitleClass}>Les réunions récurrentes de ton équipe</h2>
      {w.meeting_types.length ? (
        <ul className="m-0 mt-3 flex list-none flex-wrap gap-1.5 p-0" data-testid="bienvenue-reunions">
          {w.meeting_types.map((t) => (
            <li key={t.id} className={badgeClass}>
              {t.name}
            </li>
          ))}
        </ul>
      ) : (
        <p className="mt-3 text-sm text-texte-discret">Ton équipe n'a pas encore nommé ses réunions récurrentes.</p>
      )}
    </>
  );
}

// Le titre de l'accueil : la fête y rend le focus à sa fermeture.
export const HOME_TITLE = "accueil-titre";

// L'arrivée est une fête, une seule fois : la visite laisse `fete` dans l'état
// de navigation de l'accueil, effacé dès qu'on la ferme (un rechargement ou un
// retour arrière ne la rejoue pas). Pas de confettis ici : la fête est une
// modale lisible, sans mouvement.
export function ArrivalCelebration() {
  const location = useLocation();
  const navigate = useNavigate();
  const open = (location.state as { celebration?: unknown } | null)?.celebration === true;
  const box = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  // Fermée, la modale rend le focus au titre de l'accueil (repli : la zone
  // principale), jamais à BODY.
  const close = () => {
    navigate(`${location.pathname}${location.search}`, { replace: true, state: null });
    const target = document.getElementById(HOME_TITLE) ?? document.querySelector<HTMLElement>("main");
    target?.focus();
  };
  useEffect(() => {
    if (open) button.current?.focus();
  }, [open]);
  if (!open) return null;

  const keyboard = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key === "Escape") {
      e.preventDefault();
      close();
    } else if (e.key === "Tab" && box.current) {
      // Le focus reste dans la boîte (aria-modal ne l'enferme pas seul).
      const taken = [...box.current.querySelectorAll<HTMLElement>('button, input, textarea, select, a[href], [tabindex]:not([tabindex="-1"])')];
      const first = taken[0];
      const last = taken[taken.length - 1];
      const active = document.activeElement as HTMLElement | null;
      const outside = !active || !taken.includes(active);
      if (e.shiftKey && (outside || active === first)) {
        e.preventDefault();
        last?.focus();
      } else if (!e.shiftKey && (outside || active === last)) {
        e.preventDefault();
        first?.focus();
      }
    }
  };

  return createPortal(
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-encre/50 p-4" onKeyDown={keyboard}>
      <div ref={box} role="dialog" aria-modal="true" aria-labelledby="fete-titre" data-testid="bienvenue-fete" className="w-full max-w-sm rounded-2xl bg-white p-6 text-center shadow-xl">
        <h2 id="fete-titre" className="m-0 text-2xl font-semibold tracking-tight text-encre">
          Bienvenue !
        </h2>
        <p className="mx-auto mt-2 text-sm text-texte-discret">Tu es chez toi. Voici ce qui bouge aujourd'hui, et tout le reste à un clic.</p>
        <button ref={button} type="button" onClick={close} className={`${classeButtonClass} mt-6 w-full`} data-testid="bienvenue-fete-fermer">
          Commencer
        </button>
      </div>
    </div>,
    document.body,
  );
}
