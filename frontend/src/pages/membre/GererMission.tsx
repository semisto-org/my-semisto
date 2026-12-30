import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useLocation, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useEquipeMission, useGesteEquipe, type EquipeDeMission, type GesteEquipe } from "../../api/missionCoordination";
import { refusCarnet } from "../../api/notebooks";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { Introuvable } from "../Introuvable";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { carte, champ, piluleClaire, pilulePleine } from "./carnetsCommun";
import { Echec, refusMembre } from "./Missions";

// L'équipe d'une mission des Food Forest Heroes, et ses heures, d'après la v1
// (my_semisto/missions/_team et _sown) : confier la mission à un membre (il
// reçoit un e-mail), retirer un appel pas encore accepté, relier ou créer le
// projet où les Heroes pointent, dire ok à des heures au-delà du temps prévu,
// régler le temps prévu. Les admins du hub voient tout ; le référent, les
// heures. Le départ d'un Hero (pause, relais, retrait) se fait sur la page de la mission.

export function GererMission() {
  const { id = "" } = useParams();
  const requete = useEquipeMission(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(requete.data ? `gerer-${id}` : echecInitial(requete) ? `gerer-${id}-echec` : null, h1);
  const code = requete.error instanceof ApiError ? requete.error.code : null;
  if (requete.error instanceof ApiError && requete.error.status === 404 && code !== "no_member" && !requete.data) return <Introuvable />;
  const e = requete.data;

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
        <Contenu id={id} e={e} />
      ) : echecInitial(requete) ? (
        (refusMembre(code) ?? <Echec quoi="la gestion de la mission" relire={() => requete.refetch()} enCours={requete.isFetching} essai={requete.errorUpdateCount} />)
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

function Contenu({ id, e }: { id: string; e: EquipeDeMission }) {
  const geste = useGesteEquipe(id);
  const [annonce, annoncer] = useAnnouncer();
  const [alerte, setAlerte, cleAlerte] = useAlertText();
  const enVol = useRef(false);
  const { hash } = useLocation();

  // Le lien « Revoir les heures » arrive sur `#heures` : la page défile jusqu'au
  // bloc et y pose le focus (le titre), au lieu de rester en haut.
  useEffect(() => {
    if (hash !== "#heures") return;
    const titre = document.getElementById("heures-titre");
    titre?.focus();
    titre?.scrollIntoView?.({ block: "start" });
  }, [hash]);

  // Un geste : la phrase de la v1 est annoncée ; un refus dit son motif.
  // Le focus ne reste jamais sur le corps de la page : si le bouton qui a servi
  // a disparu (la dernière place prise, un ok donné), il va au titre du bloc.
  // `surRefus` : un refus du serveur qui se rattache à un champ (l'enveloppe)
  // est rendu là, pas dans l'alerte du haut. Un second clic pendant que le
  // premier geste est en vol est ignoré (`aria-disabled` n'empêche pas le clic) :
  // la ref est posée AVANT l'await.
  const faire = async (g: GesteEquipe, bloc: string, surRefus?: (message: string) => void) => {
    if (enVol.current) return null;
    enVol.current = true;
    setAlerte(null);
    try {
      const r = await geste.mutateAsync(g);
      annoncer(r.notice);
      window.setTimeout(() => {
        const actif = document.activeElement;
        if (!actif || actif === document.body || !actif.isConnected) document.getElementById(`${bloc}-titre`)?.focus();
      }, 0);
      return r.notice;
    } catch (err) {
      const message = refusCarnet(err, "Le geste n'a pas abouti. Réessaie.").message;
      if (surRefus) surRefus(message);
      else setAlerte(message);
      return null;
    } finally {
      enVol.current = false;
    }
  };

  return (
    <>
      <span role="status" className="sr-only">
        {annonce}
      </span>
      {alerte && (
        <p key={cleAlerte} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur" data-testid="gerer-alerte">
          {alerte}
        </p>
      )}
      {annonce && (
        <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-encre" data-testid="gerer-notice" aria-hidden="true">
          {annonce}
        </p>
      )}
      {e.admin && <Equipe e={e} faire={faire} enCours={geste.isPending} />}
      {e.admin && <Projet e={e} faire={faire} enCours={geste.isPending} />}
      {e.hours && <Heures e={e} faire={faire} enCours={geste.isPending} />}
    </>
  );
}

type Faire = (g: GesteEquipe, bloc: string, surRefus?: (message: string) => void) => Promise<string | null>;

function Bloc({ id, titre, children }: { id: string; titre: string; children: ReactNode }) {
  return (
    <section className={carte} aria-labelledby={`${id}-titre`} id={id} data-testid={`gerer-${id}`}>
      <h2 id={`${id}-titre`} tabIndex={-1} className="m-0 mb-3 text-xl font-bold text-encre focus:outline-none">
        {titre}
      </h2>
      {children}
    </section>
  );
}

function Equipe({ e, faire, enCours }: { e: EquipeDeMission; faire: Faire; enCours: boolean }) {
  const [choisi, setChoisi] = useState("");
  const [retrait, setRetrait] = useState<number | null>(null);
  const [manque, setManque] = useState(false);
  const retire = useRef<Record<number, HTMLButtonElement | null>>({});
  const candidats = [{ valeur: "", libelle: "Chercher un membre…" }, ...(e.candidates ?? []).map((c) => ({ valeur: String(c.id), libelle: c.name }))];

  return (
    <Bloc id="equipe" titre="L'équipe">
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
                (retrait === a.id ? (
                  <ConfirmationEnLigne
                    texte={`Retirer l'appel de ${a.member.name} ?`}
                    libelle="Retirer"
                    danger
                    envoi={enCours}
                    onConfirmer={() => void faire({ geste: "unassign", assignment_id: a.id }, "equipe").then(() => setRetrait(null))}
                    onAnnuler={() => {
                      setRetrait(null);
                      window.setTimeout(() => retire.current[a.id]?.focus(), 0);
                    }}
                  />
                ) : (
                  <button
                    type="button"
                    ref={(el) => {
                      retire.current[a.id] = el;
                    }}
                    className={piluleClaire}
                    aria-label={`Retirer l'appel de ${a.member.name}`}
                    onClick={() => setRetrait(a.id)}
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
            if (!choisi) {
              setManque(true);
              document.getElementById("gerer-confier")?.focus();
              return;
            }
            setManque(false);
            void faire({ geste: "assign", member_id: Number(choisi) }, "equipe").then((ok) => ok && setChoisi(""));
          }}
        >
          <ListeCherchable
            etiquette="Confier la mission à"
            etiquetteVisible="text-sm font-semibold text-encre"
            options={candidats}
            valeur={choisi}
            onChoisir={(v) => {
              setChoisi(v);
              setManque(false);
            }}
            inputId="gerer-confier"
            invalid={manque}
            describedBy={manque ? "gerer-confier-erreur gerer-confier-aide" : "gerer-confier-aide"}
            testId="mission-assign"
          />
          {manque && (
            <p id="gerer-confier-erreur" role="alert" className="m-0 text-sm font-semibold text-alerte">
              Choisis un membre.
            </p>
          )}
          <div>
            <button type="submit" className={pilulePleine} aria-disabled={enCours || undefined} data-testid="mission-assign-submit">
              Confier la mission
            </button>
          </div>
          <p id="gerer-confier-aide" className="m-0 text-xs text-texte-discret">
            La personne reçoit un email et devient Hero quand elle accepte son engagement.
          </p>
        </form>
      )}
    </Bloc>
  );
}

function Projet({ e, faire, enCours }: { e: EquipeDeMission; faire: Faire; enCours: boolean }) {
  const [choisi, setChoisi] = useState("");
  const [manque, setManque] = useState(false);
  const projets = [{ valeur: "", libelle: "Chercher un projet…" }, ...(e.projects ?? []).map((p) => ({ valeur: String(p.id), libelle: p.name }))];
  const projet = e.mission.project;

  return (
    <Bloc id="projet" titre="Projet de la mission">
      {projet ? (
        <p className="m-0 text-sm text-encre-douce" data-testid="gerer-projet-lie">
          <Link to={`/projects/${projet.id}`} className="inline-flex min-h-11 items-center font-semibold text-prune underline focus-visible:outline-2 focus-visible:outline-prune" data-testid="mission-project-link">
            {projet.name}
          </Link>
          <span className="block text-xs text-texte-discret">
            Les Heroes y pointent leurs heures en «{" "}Semos{" "}». Seules leurs heures pendant la mission sont comptées ici.
          </span>
        </p>
      ) : (
        <>
          <p className="m-0 text-sm text-texte-discret">Relie un projet pour que les Heroes y pointent leurs heures, ou crée-le en un clic.</p>
          <div className="mt-3">
            <button type="button" className={piluleClaire} aria-disabled={enCours || undefined} onClick={() => void faire({ geste: "create_project" }, "projet")} data-testid="mission-create-project">
              Créer le projet de la mission
            </button>
          </div>
          <form
            noValidate
            className="mt-4 flex flex-col gap-2"
            onSubmit={(ev) => {
              ev.preventDefault();
              if (!choisi) {
                setManque(true);
                document.getElementById("gerer-projet-choix")?.focus();
                return;
              }
              setManque(false);
              void faire({ geste: "project", project_id: Number(choisi) }, "projet");
            }}
          >
            <ListeCherchable
              etiquette="Ou relier un projet existant"
              etiquetteVisible="text-sm font-semibold text-encre"
              options={projets}
              valeur={choisi}
              onChoisir={(v) => {
                setChoisi(v);
                setManque(false);
              }}
              inputId="gerer-projet-choix"
              invalid={manque}
              describedBy={manque ? "gerer-projet-erreur" : undefined}
              testId="mission-project-pick"
            />
            {manque && (
              <p id="gerer-projet-erreur" role="alert" className="m-0 text-sm font-semibold text-alerte">
                Choisis un projet.
              </p>
            )}
            <div>
              <button type="submit" className={pilulePleine} aria-disabled={enCours || undefined}>
                Relier
              </button>
            </div>
          </form>
        </>
      )}
    </Bloc>
  );
}

function Heures({ e, faire, enCours }: { e: EquipeDeMission; faire: Faire; enCours: boolean }) {
  const h = e.hours!;
  const [valeur, setValeur] = useState(h.envelope === null ? "" : String(h.envelope).replace(".", ","));
  const champRef = useRef<HTMLInputElement>(null);
  const [vide, setVide] = useState(false);
  const [refus, setRefus] = useState<string | null>(null);
  const nombre = h.flags.length;

  return (
    <Bloc id="heures" titre="Les heures">
      {nombre > 0 ? (
        <div className="rounded-xl bg-tuile-ble p-3" data-testid="mission-flags">
          <p className="m-0 text-sm font-semibold text-ton-attention">
            {nombre === 1 ? "1 ligne d'heures dépasse le temps prévu et attend ton ok" : `${nombre} lignes d'heures dépassent le temps prévu et attendent ton ok`}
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
                    className={pilulePleine}
                    aria-disabled={enCours || undefined}
                    aria-label={`Dire ok à ces heures : ${f.who ?? ""} ${f.line ?? ""}`.trim()}
                    onClick={() => void faire({ geste: "clear_flag", flag_id: f.id }, "heures")}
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
          if (!valeur.trim()) {
            setVide(true);
            champRef.current?.focus();
            return;
          }
          setVide(false);
          setRefus(null);
          void faire({ geste: "envelope", hours_envelope: valeur.trim().replace(",", ".") }, "heures", (message) => {
            setRefus(message);
            champRef.current?.focus();
          });
        }}
      >
        <div>
          <label htmlFor="gerer-enveloppe" className="mb-1 block text-sm font-semibold text-encre">
            {h.envelope_label}
          </label>
          <input
            ref={champRef}
            id="gerer-enveloppe"
            inputMode="decimal"
            className={`${champ} w-32`}
            value={valeur}
            aria-invalid={vide || refus ? true : undefined}
            aria-describedby={[vide ? "gerer-enveloppe-erreur" : null, refus ? "gerer-enveloppe-refus" : null, h.only_enlarge ? "gerer-enveloppe-aide" : null].filter(Boolean).join(" ") || undefined}
            onChange={(ev) => setValeur(ev.target.value)}
          />
        </div>
        <button type="submit" className={piluleClaire} aria-disabled={enCours || undefined}>
          Mettre à jour
        </button>
        {vide && (
          <p id="gerer-enveloppe-erreur" role="alert" className="m-0 basis-full text-sm font-semibold text-alerte">
            Indique un nombre d'heures.
          </p>
        )}
        {refus && (
          <p id="gerer-enveloppe-refus" role="alert" className="m-0 basis-full text-sm font-semibold text-alerte">
            {refus}
          </p>
        )}
        {h.only_enlarge && (
          <p id="gerer-enveloppe-aide" className="m-0 basis-full text-xs text-texte-discret">
            Un référent peut agrandir le temps prévu ; pour le réduire, demande à un admin.
          </p>
        )}
      </form>
    </Bloc>
  );
}
