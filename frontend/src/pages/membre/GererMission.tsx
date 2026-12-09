import { useRef, useState, type ReactNode } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useEquipeMission, useGesteEquipe, type EquipeDeMission, type GesteEquipe } from "../../api/missionCoordination";
import { refusCarnet } from "../../api/notebooks";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { echecInitial } from "../../ui/Echec";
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
// heures. Le départ d'un Hero (pause, relais, retrait) reste dans le portail.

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
      <Link to={`/member/missions/${id}`} className="inline-flex min-h-11 items-center gap-1.5 text-sm font-medium text-loam-600 hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600">
        <span aria-hidden="true">‹</span> {e ? e.mission.title : "Retour à la mission"}
      </Link>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.9rem,5vw,2.5rem)] font-black leading-tight text-brand-600 focus:outline-none">
        Gérer la mission
      </h1>
      {e ? (
        <Contenu id={id} e={e} />
      ) : echecInitial(requete) ? (
        (refusMembre(code) ?? <Echec quoi="la gestion de la mission" relire={() => requete.refetch()} enCours={requete.isFetching} essai={requete.errorUpdateCount} />)
      ) : (
        <p role="status" className="m-0 text-loam-600">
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

  // Un geste : la phrase de la v1 est annoncée ; un refus dit son motif.
  // Le focus ne reste jamais sur le corps de la page : si le bouton qui a servi
  // a disparu (la dernière place prise, un ok donné), il va au titre du bloc.
  const faire = async (g: GesteEquipe, bloc: string) => {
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
      setAlerte(refusCarnet(err, "Le geste n'a pas abouti. Réessaie.").message);
      return null;
    }
  };

  return (
    <>
      <span role="status" className="sr-only">
        {annonce}
      </span>
      {alerte && (
        <p key={cleAlerte} role="alert" className="m-0 rounded-xl bg-danger-50 px-4 py-3 text-sm font-semibold text-danger-700" data-testid="gerer-alerte">
          {alerte}
        </p>
      )}
      {annonce && (
        <p className="m-0 rounded-xl bg-brand-50 px-4 py-3 text-sm text-brand-800" data-testid="gerer-notice" aria-hidden="true">
          {annonce}
        </p>
      )}
      {e.admin && <Equipe e={e} faire={faire} enCours={geste.isPending} />}
      {e.admin && <Projet e={e} faire={faire} enCours={geste.isPending} />}
      {e.hours && <Heures e={e} faire={faire} enCours={geste.isPending} />}
    </>
  );
}

type Faire = (g: GesteEquipe, bloc: string) => Promise<string | null>;

function Bloc({ id, titre, children }: { id: string; titre: string; children: ReactNode }) {
  return (
    <section className={carte} aria-labelledby={`${id}-titre`} id={id} data-testid={`gerer-${id}`}>
      <h2 id={`${id}-titre`} tabIndex={-1} className="m-0 mb-3 text-xl font-bold text-brand-800 focus:outline-none">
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
      <p className="m-0 text-sm text-loam-700">
        Places prises{" "}: {e.team.length} sur {e.places}
      </p>
      {e.team.length === 0 ? (
        <p className="m-0 mt-3 text-sm text-loam-600">Personne encore. Les admins confient la mission à un membre qui a levé la main.</p>
      ) : (
        <ul className="m-0 mt-3 flex list-none flex-col gap-3 p-0" data-testid="gerer-heroes">
          {e.team.map((a) => (
            <li key={a.id} className="flex flex-wrap items-center gap-3">
              <div className="min-w-0 flex-1">
                <p className="m-0 font-semibold text-loam-900">{a.member.name}</p>
                <p className={`m-0 text-xs ${a.status === "active" ? "text-brand-700" : "text-amber-800"}`}>{a.status === "active" ? "Hero" : "Appelé·e, en attente de son engagement"}</p>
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
            if (!choisi) return setManque(true);
            setManque(false);
            void faire({ geste: "assign", member_id: Number(choisi) }, "equipe").then((ok) => ok && setChoisi(""));
          }}
        >
          <ListeCherchable
            etiquette="Confier la mission à"
            etiquetteVisible="text-sm font-semibold text-loam-800"
            options={candidats}
            valeur={choisi}
            onChoisir={(v) => {
              setChoisi(v);
              setManque(false);
            }}
            inputId="gerer-confier"
            invalid={manque}
            describedBy="gerer-confier-aide"
            testId="mission-assign"
          />
          {manque && (
            <p role="alert" className="m-0 text-sm font-semibold text-danger-700">
              Choisis un membre.
            </p>
          )}
          <div>
            <button type="submit" className={pilulePleine} aria-disabled={enCours || undefined} data-testid="mission-assign-submit">
              Confier la mission
            </button>
          </div>
          <p id="gerer-confier-aide" className="m-0 text-xs text-loam-600">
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
        <p className="m-0 text-sm text-loam-700" data-testid="gerer-projet-lie">
          <strong className="text-loam-900">{projet.name}</strong>
          <span className="block text-xs text-loam-600">Les Heroes y pointent leurs heures en «{" "}Semos{" "}».</span>
        </p>
      ) : (
        <>
          <p className="m-0 text-sm text-loam-600">Relie un projet pour que les Heroes y pointent leurs heures, ou crée-le en un clic.</p>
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
              if (!choisi) return setManque(true);
              setManque(false);
              void faire({ geste: "project", project_id: Number(choisi) }, "projet");
            }}
          >
            <ListeCherchable
              etiquette="Ou relier un projet existant"
              etiquetteVisible="text-sm font-semibold text-loam-800"
              options={projets}
              valeur={choisi}
              onChoisir={(v) => {
                setChoisi(v);
                setManque(false);
              }}
              inputId="gerer-projet-choix"
              invalid={manque}
              testId="mission-project-pick"
            />
            {manque && (
              <p role="alert" className="m-0 text-sm font-semibold text-danger-700">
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
  const nombre = h.flags.length;

  return (
    <Bloc id="heures" titre="Les heures">
      {nombre > 0 ? (
        <div className="rounded-xl bg-amber-50 p-3" data-testid="mission-flags">
          <p className="m-0 text-sm font-semibold text-amber-900">
            {nombre === 1 ? "1 ligne d'heures dépasse le temps prévu et attend ton ok" : `${nombre} lignes d'heures dépassent le temps prévu et attendent ton ok`}
          </p>
          <ul className="m-0 mt-2 flex list-none flex-col gap-2 p-0">
            {h.flags.map((f) => (
              <li key={f.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-amber-900" data-testid="mission-flag">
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
        <p className="m-0 text-sm text-loam-600" data-testid="gerer-aucune-heure">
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
          void faire({ geste: "envelope", hours_envelope: valeur.trim().replace(",", ".") }, "heures");
        }}
      >
        <div>
          <label htmlFor="gerer-enveloppe" className="mb-1 block text-sm font-semibold text-loam-800">
            {h.envelope_label}
          </label>
          <input
            ref={champRef}
            id="gerer-enveloppe"
            inputMode="decimal"
            className={`${champ} w-32`}
            value={valeur}
            aria-invalid={vide || undefined}
            aria-describedby={vide ? "gerer-enveloppe-erreur" : h.only_enlarge ? "gerer-enveloppe-aide" : undefined}
            onChange={(ev) => setValeur(ev.target.value)}
          />
        </div>
        <button type="submit" className={piluleClaire} aria-disabled={enCours || undefined}>
          Mettre à jour
        </button>
        {vide && (
          <p id="gerer-enveloppe-erreur" role="alert" className="m-0 basis-full text-sm font-semibold text-danger-700">
            Indique un nombre d'heures.
          </p>
        )}
        {h.only_enlarge && (
          <p id="gerer-enveloppe-aide" className="m-0 basis-full text-xs text-loam-600">
            Un référent peut agrandir le temps prévu ; pour le réduire, demande à un admin.
          </p>
        )}
      </form>
    </Bloc>
  );
}
