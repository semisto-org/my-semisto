import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useLocation, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMissionTeam, useTeamAction, type MissionTeam, type TeamAction } from "../../api/missionCoordination";
import { notebookRefusal } from "../../api/notebooks";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { SearchableList } from "../../ui/SearchableList";
import { NotFound } from "../NotFound";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { card as cardClass, field as fieldClass, lightPill as lightPillClass, fullPill as fullPillClass } from "./notebooksShared";
import { Failure, memberRefusal } from "./Missions";

// L'équipe d'une mission des Food Forest Heroes, et ses heures, d'après la v1
// (my_semisto/missions/_team et _sown) : confier la mission à un membre (il
// reçoit un e-mail), retirer un appel pas encore accepté, relier ou créer le
// projet où les Heroes pointent, dire ok à des heures au-delà du temps prévu,
// régler le temps prévu. Les admins du hub voient tout ; le référent, les
// heures. Le départ d'un Hero (pause, relais, retrait) se fait sur la page de la mission.

export function ManageMission() {
  const { id = "" } = useParams();
  const query = useMissionTeam(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(query.data ? `gerer-${id}` : initialFailure(query) ? `gerer-${id}-echec` : null, h1);
  const code = query.error instanceof ApiError ? query.error.code : null;
  if (query.error instanceof ApiError && query.error.status === 404 && code !== "no_member" && !query.data) return <NotFound />;
  const e = query.data;

  return (
    <div className="mx-auto flex min-w-0 max-w-3xl flex-col gap-5 pb-10" data-testid="mission-gerer-page">
      <Breadcrumb
        items={[
          { libelle: "Accueil", to: "/" },
          { libelle: "Missions", to: "/member/missions" },
          { libelle: e?.mission.title ?? "Mission", to: `/member/missions/${id}` },
          { libelle: "Gérer la mission" },
        ]}
      />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.9rem,5vw,2.5rem)] font-black leading-tight text-encre focus:outline-none">
        Gérer la mission
      </h1>
      {e ? (
        <Content id={id} e={e} />
      ) : initialFailure(query) ? (
        (memberRefusal(code) ?? <Failure quoi="la gestion de la mission" reread={() => query.refetch()} inProgress={query.isFetching} attempt={query.errorUpdateCount} />)
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

function Content({ id, e }: { id: string; e: MissionTeam }) {
  const action = useTeamAction(id);
  const [announcement, announce] = useAnnouncer();
  const [alert, setAlert, alertKey] = useAlertText();
  const inFlight = useRef(false);
  const { hash } = useLocation();

  // Le lien « Revoir les heures » arrive sur `#heures` : la page défile jusqu'au
  // bloc et y pose le focus (le titre), au lieu de rester en haut.
  useEffect(() => {
    if (hash !== "#heures") return;
    const title = document.getElementById("heures-titre");
    title?.focus();
    title?.scrollIntoView?.({ block: "start" });
  }, [hash]);

  // Un geste : la phrase de la v1 est annoncée ; un refus dit son motif.
  // Le focus ne reste jamais sur le corps de la page : si le bouton qui a servi
  // a disparu (la dernière place prise, un ok donné), il va au titre du bloc.
  // `onRefusal` : un refus du serveur qui se rattache à un champ (l'enveloppe)
  // est rendu là, pas dans l'alerte du haut. Un second clic pendant que le
  // premier geste est en vol est ignoré (`aria-disabled` n'empêche pas le clic) :
  // la ref est posée AVANT l'await.
  const perform = async (g: TeamAction, block: string, onRefusal?: (message: string) => void) => {
    if (inFlight.current) return null;
    inFlight.current = true;
    setAlert(null);
    try {
      const r = await action.mutateAsync(g);
      announce(r.notice);
      window.setTimeout(() => {
        const active = document.activeElement;
        if (!active || active === document.body || !active.isConnected) document.getElementById(`${block}-titre`)?.focus();
      }, 0);
      return r.notice;
    } catch (err) {
      const message = notebookRefusal(err, "Le geste n'a pas abouti. Réessaie.").message;
      if (onRefusal) onRefusal(message);
      else setAlert(message);
      return null;
    } finally {
      inFlight.current = false;
    }
  };

  return (
    <>
      <span role="status" className="sr-only">
        {announcement}
      </span>
      {alert && (
        <p key={alertKey} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur" data-testid="gerer-alerte">
          {alert}
        </p>
      )}
      {announcement && (
        <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-encre" data-testid="gerer-notice" aria-hidden="true">
          {announcement}
        </p>
      )}
      {e.admin && <Team e={e} perform={perform} inProgress={action.isPending} />}
      {e.admin && <Project e={e} perform={perform} inProgress={action.isPending} />}
      {e.hours && <Hours e={e} perform={perform} inProgress={action.isPending} />}
    </>
  );
}

type Do = (g: TeamAction, block: string, onRefusal?: (message: string) => void) => Promise<string | null>;

function Block({ id, titre: title, children }: { id: string; titre: string; children: ReactNode }) {
  return (
    <section className={cardClass} aria-labelledby={`${id}-titre`} id={id} data-testid={`gerer-${id}`}>
      <h2 id={`${id}-titre`} tabIndex={-1} className="m-0 mb-3 text-xl font-bold text-encre focus:outline-none">
        {title}
      </h2>
      {children}
    </section>
  );
}

function Team({ e, perform, inProgress }: { e: MissionTeam; perform: Do; inProgress: boolean }) {
  const [chosen, setChosen] = useState("");
  const [removal, setRemoval] = useState<number | null>(null);
  const [missing, setMissing] = useState(false);
  const removed = useRef<Record<number, HTMLButtonElement | null>>({});
  const candidates = [{ valeur: "", libelle: "Chercher un membre…" }, ...(e.candidates ?? []).map((c) => ({ valeur: String(c.id), libelle: c.name }))];

  return (
    <Block id="equipe" titre="L'équipe">
      <p className="m-0 text-sm text-encre-douce">
        Places prises{" "}: {e.team.length} sur {e.places}
      </p>
      {e.team.length === 0 ? (
        <p className="m-0 mt-3 text-sm text-texte-discret">Personne encore. Les admins confient la mission à un membre qui a levé la main.</p>
      ) : (
        <ul className="m-0 mt-3 flex list-none flex-col gap-3 p-0" data-testid="gerer-heroes">
          {e.team.map((a) => (
            <li key={a.id} className="flex flex-wrap items-center gap-3">
              <div className="min-w-0 flex-1">
                <p className="m-0 font-semibold text-encre">{a.member.name}</p>
                <p className={`m-0 text-xs ${a.status === "active" ? "text-prune" : "text-ton-attention"}`}>{a.status === "active" ? "Hero" : "Appelé·e, en attente de son engagement"}</p>
              </div>
              {a.status === "pending" &&
                (removal === a.id ? (
                  <ConfirmationOnline
                    texte={`Retirer l'appel de ${a.member.name} ?`}
                    libelle="Retirer"
                    danger
                    envoi={inProgress}
                    onConfirm={() => void perform({ geste: "unassign", assignment_id: a.id }, "equipe").then(() => setRemoval(null))}
                    onCancel={() => {
                      setRemoval(null);
                      window.setTimeout(() => removed.current[a.id]?.focus(), 0);
                    }}
                  />
                ) : (
                  <button
                    type="button"
                    ref={(el) => {
                      removed.current[a.id] = el;
                    }}
                    className={lightPillClass}
                    aria-label={`Retirer l'appel de ${a.member.name}`}
                    onClick={() => setRemoval(a.id)}
                    data-testid="gerer-retirer"
                  >
                    Retirer
                  </button>
                ))}
            </li>
          ))}
        </ul>
      )}

      {e.free_places > 0 && (
        <form
          noValidate
          className="mt-4 flex flex-col gap-2"
          data-testid="mission-assign-form"
          onSubmit={(ev) => {
            ev.preventDefault();
            if (!chosen) {
              setMissing(true);
              document.getElementById("gerer-confier")?.focus();
              return;
            }
            setMissing(false);
            void perform({ geste: "assign", member_id: Number(chosen) }, "equipe").then((ok) => ok && setChosen(""));
          }}
        >
          <SearchableList
            etiquette="Confier la mission à"
            visibleLabel="text-sm font-semibold text-encre"
            options={candidates}
            valeur={chosen}
            onChoose={(v) => {
              setChosen(v);
              setMissing(false);
            }}
            inputId="gerer-confier"
            invalid={missing}
            describedBy={missing ? "gerer-confier-erreur gerer-confier-aide" : "gerer-confier-aide"}
            testId="mission-assign"
          />
          {missing && (
            <p id="gerer-confier-erreur" role="alert" className="m-0 text-sm font-semibold text-alerte">
              Choisis un membre.
            </p>
          )}
          <div>
            <button type="submit" className={fullPillClass} aria-disabled={inProgress || undefined} data-testid="mission-assign-submit">
              Confier la mission
            </button>
          </div>
          <p id="gerer-confier-aide" className="m-0 text-xs text-texte-discret">
            La personne reçoit un email et devient Hero quand elle accepte son engagement.
          </p>
        </form>
      )}
    </Block>
  );
}

function Project({ e, perform, inProgress }: { e: MissionTeam; perform: Do; inProgress: boolean }) {
  const [chosen, setChosen] = useState("");
  const [missing, setMissing] = useState(false);
  const projects = [{ valeur: "", libelle: "Chercher un projet…" }, ...(e.projects ?? []).map((p) => ({ valeur: String(p.id), libelle: p.name }))];
  const project = e.mission.project;

  return (
    <Block id="projet" titre="Projet de la mission">
      {project ? (
        <p className="m-0 text-sm text-encre-douce" data-testid="gerer-projet-lie">
          <Link to={`/projects/${project.id}`} className="inline-flex min-h-11 items-center font-semibold text-prune underline focus-visible:outline-2 focus-visible:outline-prune" data-testid="mission-project-link">
            {project.name}
          </Link>
          <span className="block text-xs text-texte-discret">
            Les Heroes y pointent leurs heures en «{" "}Semos{" "}». Seules leurs heures pendant la mission sont comptées ici.
          </span>
        </p>
      ) : (
        <>
          <p className="m-0 text-sm text-texte-discret">Relie un projet pour que les Heroes y pointent leurs heures, ou crée-le en un clic.</p>
          <div className="mt-3">
            <button type="button" className={lightPillClass} aria-disabled={inProgress || undefined} onClick={() => void perform({ geste: "create_project" }, "projet")} data-testid="mission-create-project">
              Créer le projet de la mission
            </button>
          </div>
          <form
            noValidate
            className="mt-4 flex flex-col gap-2"
            onSubmit={(ev) => {
              ev.preventDefault();
              if (!chosen) {
                setMissing(true);
                document.getElementById("gerer-projet-choix")?.focus();
                return;
              }
              setMissing(false);
              void perform({ geste: "project", project_id: Number(chosen) }, "projet");
            }}
          >
            <SearchableList
              etiquette="Ou relier un projet existant"
              visibleLabel="text-sm font-semibold text-encre"
              options={projects}
              valeur={chosen}
              onChoose={(v) => {
                setChosen(v);
                setMissing(false);
              }}
              inputId="gerer-projet-choix"
              invalid={missing}
              describedBy={missing ? "gerer-projet-erreur" : undefined}
              testId="mission-project-pick"
            />
            {missing && (
              <p id="gerer-projet-erreur" role="alert" className="m-0 text-sm font-semibold text-alerte">
                Choisis un projet.
              </p>
            )}
            <div>
              <button type="submit" className={fullPillClass} aria-disabled={inProgress || undefined}>
                Relier
              </button>
            </div>
          </form>
        </>
      )}
    </Block>
  );
}

function Hours({ e, perform, inProgress }: { e: MissionTeam; perform: Do; inProgress: boolean }) {
  const h = e.hours!;
  const [value, setValue] = useState(h.envelope === null ? "" : String(h.envelope).replace(".", ","));
  const fieldRef = useRef<HTMLInputElement>(null);
  const [empty, setEmpty] = useState(false);
  const [refusal, setRefusal] = useState<string | null>(null);
  const number = h.flags.length;

  return (
    <Block id="heures" titre="Les heures">
      {number > 0 ? (
        <div className="rounded-xl bg-tuile-ble p-3" data-testid="mission-flags">
          <p className="m-0 text-sm font-semibold text-ton-attention">
            {number === 1 ? "1 ligne d'heures dépasse le temps prévu et attend ton ok" : `${number} lignes d'heures dépassent le temps prévu et attendent ton ok`}
          </p>
          <ul className="m-0 mt-2 flex list-none flex-col gap-2 p-0">
            {h.flags.map((f) => (
              <li key={f.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-ton-attention" data-testid="mission-flag">
                <span className="min-w-[8rem] flex-1">
                  {f.who} · {f.line}
                </span>
                {f.own ? (
                  <span className="basis-full text-xs sm:basis-auto" data-testid="mission-flag-own">
                    {f.own_text}
                  </span>
                ) : (
                  <button
                    type="button"
                    className={fullPillClass}
                    aria-disabled={inProgress || undefined}
                    aria-label={`Dire ok à ces heures : ${f.who ?? ""} ${f.line ?? ""}`.trim()}
                    onClick={() => void perform({ geste: "clear_flag", flag_id: f.id }, "heures")}
                    data-testid="mission-flag-ok"
                  >
                    Ok
                  </button>
                )}
              </li>
            ))}
          </ul>
        </div>
      ) : (
        <p className="m-0 text-sm text-texte-discret" data-testid="gerer-aucune-heure">
          Aucune ligne d'heures n'attend de ok.
        </p>
      )}

      <form
        noValidate
        className="mt-4 flex flex-wrap items-end gap-3"
        data-testid="mission-envelope-form"
        onSubmit={(ev) => {
          ev.preventDefault();
          if (!value.trim()) {
            setEmpty(true);
            fieldRef.current?.focus();
            return;
          }
          setEmpty(false);
          setRefusal(null);
          void perform({ geste: "envelope", hours_envelope: value.trim().replace(",", ".") }, "heures", (message) => {
            setRefusal(message);
            fieldRef.current?.focus();
          });
        }}
      >
        <div>
          <label htmlFor="gerer-enveloppe" className="mb-1 block text-sm font-semibold text-encre">
            {h.envelope_label}
          </label>
          <input
            ref={fieldRef}
            id="gerer-enveloppe"
            inputMode="decimal"
            className={`${fieldClass} w-32`}
            value={value}
            aria-invalid={empty || refusal ? true : undefined}
            aria-describedby={[empty ? "gerer-enveloppe-erreur" : null, refusal ? "gerer-enveloppe-refus" : null, h.only_enlarge ? "gerer-enveloppe-aide" : null].filter(Boolean).join(" ") || undefined}
            onChange={(ev) => setValue(ev.target.value)}
          />
        </div>
        <button type="submit" className={lightPillClass} aria-disabled={inProgress || undefined}>
          Mettre à jour
        </button>
        {empty && (
          <p id="gerer-enveloppe-erreur" role="alert" className="m-0 basis-full text-sm font-semibold text-alerte">
            Indique un nombre d'heures.
          </p>
        )}
        {refusal && (
          <p id="gerer-enveloppe-refus" role="alert" className="m-0 basis-full text-sm font-semibold text-alerte">
            {refusal}
          </p>
        )}
        {h.only_enlarge && (
          <p id="gerer-enveloppe-aide" className="m-0 basis-full text-xs text-texte-discret">
            Un référent peut agrandir le temps prévu ; pour le réduire, demande à un admin.
          </p>
        )}
      </form>
    </Block>
  );
}
