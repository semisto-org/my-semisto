import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { ApiError } from "../api/client";
import {
  useArchiver,
  useChoix,
  useCreerTache,
  useDeplacer,
  useRangerRappel,
  type ChoixHub,
  type CompteRendu,
  type Destination,
} from "../api/myTasks";
import { ListeCherchable, type Option } from "../ui/ListeCherchable";

// Les gestes de « Mes tâches » que la v1 offrait dans sa popup, avec les mêmes
// modèles côté serveur :
//   • la création rapide (`QuickTask`) : une to-do dans un projet, un point
//     pour une réunion à venir, ou un rappel à soi ;
//   • déplacer une to-do de liste, ou ranger un rappel (`TaskMove`), dans une
//     destination cherchable ;
//   • archiver une tâche (le geste de la spine, restaurable depuis le projet).
// Chaque geste se joue dans le hub de ce qu'il touche (X-Hub-Id).

const champ =
  "min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre focus-visible:outline-2 focus-visible:outline-prune aria-[invalid=true]:border-alerte";
const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60";
const principal = `${bouton} bg-encre text-white`;
const secondaire = `${bouton} border border-encre/14 bg-white text-encre-douce`;
const erreurTexte = "m-0 text-sm font-semibold text-alerte";
const aide = "m-0 text-sm text-texte-discret";

const DESTINATIONS: { id: Destination; libelle: string }[] = [
  { id: "project", libelle: "Dans un projet" },
  { id: "meeting", libelle: "Pour une réunion" },
  { id: "reminder", libelle: "Rappel perso" },
];

// « 4 déc. », comme la v1 (`%-d %b`).
const jourCourt = (iso: string) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { day: "numeric", month: "short" });

// Ce que le serveur dit d'un refus : les phrases du modèle, sinon un message.
function messageDe(e: unknown, defaut: string) {
  if (e instanceof ApiError) {
    const err = (e.details as { error?: { messages?: string[]; message?: string } }).error;
    if (err?.messages?.length) return err.messages.join(" ");
    if (err?.message) return err.message;
    if (e.status === 404) return "Cette tâche est introuvable, ou tu n'y as plus accès.";
  }
  return defaut;
}

// Le focus se pose dans un effet, une fois la cible rendue : la clé change à
// chaque demande, même vers la même cible.
function useFocusDemande<C extends string>(ids: Record<C, string>) {
  const [demande, setDemande] = useState<{ cible: C; n: number } | null>(null);
  useEffect(() => {
    if (demande) document.getElementById(ids[demande.cible])?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [demande]);
  return (cible: C) => setDemande((d) => ({ cible, n: (d?.n ?? 0) + 1 }));
}

// ── La création rapide ──────────────────────────────────────────────────────

type ErreurChamp = { champ: "titre" | "projet" | "reunion" | "hub"; message: string };

export function NouvelleTache({
  id,
  annoncer,
  onFermer,
  destinationInitiale = "project",
}: {
  id: string;
  annoncer: (m: string) => void;
  onFermer: () => void;
  // « Nouveau rappel » (les post-it) ouvre le formulaire sur « Rappel perso ».
  destinationInitiale?: Destination;
}) {
  const choix = useChoix(true);
  const creer = useCreerTache();
  const base = useId();
  const ids = {
    titre: `${base}-titre`,
    projet: `${base}-projet`,
    reunion: `${base}-reunion`,
    hub: `${base}-hub`,
    erreur: `${base}-erreur`,
  };
  const focaliser = useFocusDemande(ids);

  const [titre, setTitre] = useState("");
  const [destination, setDestination] = useState<Destination>(destinationInitiale);
  const [projet, setProjet] = useState("");
  const [reunion, setReunion] = useState("");
  const [hubRappel, setHubRappel] = useState("");
  const [due, setDue] = useState("");
  const [erreur, setErreur] = useState<(ErreurChamp & { n: number }) | null>(null);
  const [fait, setFait] = useState<CompteRendu | null>(null);

  // Le titre prend le focus à l'ouverture, une fois le formulaire rendu.
  const pret = !!choix.data;
  useEffect(() => {
    if (pret) focaliser("titre");
  }, [pret]); // eslint-disable-line react-hooks/exhaustive-deps

  const hubs = choix.data ?? [];
  const plusieurs = hubs.length > 1;
  const prefixe = (h: ChoixHub) => (plusieurs ? `${h.name} › ` : "");
  const optionsProjets: Option[] = [
    { valeur: "", libelle: "Choisir un projet…" },
    ...hubs.flatMap((h) => h.projects.map((p) => ({ valeur: `${h.id}:${p.id}`, libelle: `${prefixe(h)}${p.name}` }))),
  ];
  const optionsReunions: Option[] = [
    { valeur: "", libelle: "Choisir une réunion…" },
    ...hubs.flatMap((h) =>
      h.meetings.map((m) => ({
        valeur: `${h.id}:${m.id}`,
        libelle: `${prefixe(h)}${m.title} · ${jourCourt(m.date)} (${m.organizes ? "tu organises" : "tu participes"})`,
      })),
    ),
  ];
  const optionsHubs: Option[] = [{ valeur: "", libelle: "Choisir un hub…" }, ...hubs.map((h) => ({ valeur: String(h.id), libelle: h.name }))];
  const aucunProjet = optionsProjets.length === 1;
  const aucuneReunion = optionsReunions.length === 1;

  const refuser = (e: ErreurChamp) => {
    setErreur((x) => ({ ...e, n: (x?.n ?? 0) + 1 }));
    focaliser(e.champ);
  };
  const erreurSur = (c: ErreurChamp["champ"]) => (erreur?.champ === c ? erreur : null);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    setFait(null);
    if (!titre.trim()) return refuser({ champ: "titre", message: "Écris d'abord ce qu'il y a à faire." });
    const [hubId, cible] = (destination === "project" ? projet : destination === "meeting" ? reunion : "").split(":").map(Number);
    if (destination === "project" && !cible) return refuser({ champ: "projet", message: "Choisis un projet." });
    if (destination === "meeting" && !cible) return refuser({ champ: "reunion", message: "Choisis une réunion." });
    const hubDuRappel = plusieurs ? Number(hubRappel) : hubs[0]?.id;
    if (destination === "reminder" && !hubDuRappel) return refuser({ champ: "hub", message: "Choisis le hub du rappel." });
    setErreur(null);
    creer.mutate(
      {
        hubId: destination === "reminder" ? hubDuRappel! : hubId!,
        title: titre.trim(),
        destination,
        due_on: destination === "meeting" ? null : due || null,
        project_id: destination === "project" ? cible : null,
        schedule_entry_id: destination === "meeting" ? cible : null,
      },
      {
        onSuccess: (cr) => {
          setFait(cr);
          annoncer(cr.message);
          // La v1 garde la destination choisie : on enchaîne la suivante.
          setTitre("");
          setDue("");
          focaliser("titre");
        },
      },
    );
  };

  return (
    <section id={id} aria-labelledby={`${base}-legende`} className="rounded-2xl border border-encre/10 bg-white p-4 shadow-sm sm:p-6">
      <h2 id={`${base}-legende`} className="m-0 text-lg font-black text-encre">
        Nouvelle tâche
      </h2>
      {choix.isPending ? (
        <p role="status" className={aide}>
          Chargement de tes projets…
        </p>
      ) : choix.isError ? (
        <div role="alert" className="mt-2 flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes projets et tes réunions.</p>
          <button type="button" onClick={() => void choix.refetch()} className={principal}>
            Réessayer
          </button>
        </div>
      ) : (
        <form noValidate onSubmit={envoyer} className="mt-3 flex flex-col gap-4" data-testid="nouvelle-tache">
          <div className="flex flex-col gap-1">
            <label htmlFor={ids.titre} className="text-sm font-bold text-encre-douce">
              Intitulé de la tâche
            </label>
            <input
              id={ids.titre}
              type="text"
              value={titre}
              placeholder="Ce qu'il y a à faire…"
              onChange={(e) => setTitre(e.target.value)}
              aria-invalid={erreurSur("titre") ? true : undefined}
              aria-describedby={erreurSur("titre") ? ids.erreur : undefined}
              className={champ}
            />
            {erreurSur("titre") && <ErreurDuChamp key={erreur!.n} id={ids.erreur} message={erreur!.message} />}
          </div>

          <fieldset className="m-0 flex flex-col gap-1 border-0 p-0">
            <legend className="mb-1 p-0 text-sm font-bold text-encre-douce">Où l'envoyer</legend>
            <div className="flex flex-wrap gap-x-4">
              {DESTINATIONS.map((d) => (
                <label key={d.id} className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-[15px]">
                  <input
                    type="radio"
                    name={`${base}-destination`}
                    value={d.id}
                    checked={destination === d.id}
                    onChange={() => {
                      setDestination(d.id);
                      setErreur(null);
                    }}
                    className="h-5 w-5 accent-prune"
                  />
                  {d.libelle}
                </label>
              ))}
            </div>
          </fieldset>

          {destination === "project" &&
            (aucunProjet ? (
              <p className={aide}>Aucun de tes projets n'a d'outil Tâches.</p>
            ) : (
              <div className="flex flex-col gap-1">
                <ListeCherchable
                  etiquette="Projet de la tâche"
                  etiquetteVisible="text-sm font-bold text-encre-douce"
                  options={optionsProjets}
                  valeur={projet}
                  onChoisir={(v) => {
                    setProjet(v);
                    if (erreur?.champ === "projet") setErreur(null);
                  }}
                  inputId={ids.projet}
                  invalid={!!erreurSur("projet")}
                  describedBy={erreurSur("projet") ? ids.erreur : `${base}-aide-projet`}
                  testId="choix-projet"
                />
                <p id={`${base}-aide-projet`} className={aide}>
                  Elle arrive dans les « Tâches libres » du projet, assignée à toi.
                </p>
                {erreurSur("projet") && <ErreurDuChamp key={erreur!.n} id={ids.erreur} message={erreur!.message} />}
              </div>
            ))}

          {destination === "meeting" &&
            (aucuneReunion ? (
              <p className={aide}>Aucune réunion à venir où tu es participant·e ou organisateur·rice dans les 60 prochains jours.</p>
            ) : (
              <div className="flex flex-col gap-1">
                <ListeCherchable
                  etiquette="Réunion de la tâche"
                  etiquetteVisible="text-sm font-bold text-encre-douce"
                  options={optionsReunions}
                  valeur={reunion}
                  onChoisir={(v) => {
                    setReunion(v);
                    if (erreur?.champ === "reunion") setErreur(null);
                  }}
                  inputId={ids.reunion}
                  invalid={!!erreurSur("reunion")}
                  describedBy={erreurSur("reunion") ? ids.erreur : `${base}-aide-reunion`}
                  testId="choix-reunion"
                />
                <p id={`${base}-aide-reunion`} className={aide}>
                  Si tu organises, le point va à l'ordre du jour ; sinon, il est proposé aux organisateurs.
                </p>
                {erreurSur("reunion") && <ErreurDuChamp key={erreur!.n} id={ids.erreur} message={erreur!.message} />}
              </div>
            ))}

          {destination === "reminder" && (
            <div className="flex flex-col gap-1">
              {plusieurs && (
                <ListeCherchable
                  etiquette="Hub du rappel"
                  etiquetteVisible="text-sm font-bold text-encre-douce"
                  options={optionsHubs}
                  valeur={hubRappel}
                  onChoisir={(v) => {
                    setHubRappel(v);
                    if (erreur?.champ === "hub") setErreur(null);
                  }}
                  inputId={ids.hub}
                  invalid={!!erreurSur("hub")}
                  describedBy={erreurSur("hub") ? ids.erreur : undefined}
                  testId="choix-hub"
                />
              )}
              <p className={aide}>Rien que pour toi, sans projet. Il reste ici, dans « Mes tâches », jusqu'à ce que tu le coches.</p>
              {erreurSur("hub") && <ErreurDuChamp key={erreur!.n} id={ids.erreur} message={erreur!.message} />}
            </div>
          )}

          {destination !== "meeting" && (
            <div className="flex flex-col gap-1 sm:max-w-xs">
              <label htmlFor={`${base}-due`} className="text-sm font-bold text-encre-douce">
                Échéance (facultative)
              </label>
              <input id={`${base}-due`} type="date" value={due} onChange={(e) => setDue(e.target.value)} className={champ} />
            </div>
          )}

          {creer.isError && (
            <p key={creer.submittedAt} role="alert" className={erreurTexte}>
              {messageDe(creer.error, "La tâche n'a pas été ajoutée. Réessaie dans un instant.")}
            </p>
          )}
          {fait && (
            <p className="m-0 text-sm font-semibold text-ton-succes" data-testid="tache-ajoutee">
              {fait.message}
              {fait.url && (
                <>
                  {" "}
                  <Link to={fait.url.replace(/^\/app/, "")} className="inline-flex min-h-11 items-center font-bold text-prune underline">
                    Ouvrir
                  </Link>
                </>
              )}
            </p>
          )}

          <div className="flex flex-wrap gap-2">
            <button type="submit" aria-disabled={creer.isPending || undefined} className={principal}>
              {creer.isPending ? "Ajout…" : "Ajouter"}
            </button>
            <button type="button" onClick={onFermer} className={secondaire}>
              Fermer
            </button>
          </div>
        </form>
      )}
    </section>
  );
}

function ErreurDuChamp({ id, message }: { id: string; message: string }) {
  return (
    <p id={id} role="alert" className={erreurTexte}>
      {message}
    </p>
  );
}

// ── Déplacer et archiver, sous une ligne ────────────────────────────────────

export type Cible =
  | { kind: "tache"; id: number; hubId: number | null; titre: string; deplacable: boolean; place: string | null }
  | { kind: "rappel"; id: number; hubId: number; titre: string };

// La barre des gestes d'une ligne, ouverte par « ⋯ ». `apresDisparition` pose
// le focus ailleurs quand la ligne va quitter l'écran (archivée, rappel rangé) ;
// `rendreFocus` le rend au bouton « ⋯ » quand la barre se referme.
export function GestesDeLigne({
  id,
  cible,
  annoncer,
  apresDisparition,
  rendreFocus,
  directDeplacer = false,
}: {
  id: string;
  cible: Cible;
  annoncer: (m: string) => void;
  apresDisparition: () => void;
  rendreFocus: () => void;
  // Ouvert droit sur le choix de la destination (le tiroir d'un rappel) : « Annuler » referme.
  directDeplacer?: boolean;
}) {
  const base = useId();
  const ids = { deplacer: `${base}-deplacer`, archiver: `${base}-archiver`, combo: `${base}-combo` };
  const focaliser = useFocusDemande(ids);
  const [mode, setMode] = useState<"barre" | "deplacer">(directDeplacer ? "deplacer" : "barre");
  const archiver = useArchiver();
  const peutDeplacer = cible.kind === "rappel" || cible.deplacable;

  // La barre s'ouvre sur son premier geste.
  useEffect(() => {
    if (!directDeplacer) focaliser(peutDeplacer ? "deplacer" : "archiver");
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <div id={id} className={`flex flex-col gap-3 pb-3 ${directDeplacer ? "" : "pl-8"}`} data-testid="gestes-ligne">
      {mode !== "deplacer" && (
        <div className="flex flex-wrap gap-2">
          {peutDeplacer && (
            <button id={ids.deplacer} type="button" onClick={() => setMode("deplacer")} className={secondaire}>
              {cible.kind === "rappel" ? "Ranger dans un projet" : "Déplacer"}
            </button>
          )}
          {cible.kind === "tache" && (
            // Archiver au clic, sans confirmation (demande de Michael, 2026-08-24) :
            // la ligne s'en va, l'annonce le dit, le focus passe à la suivante.
            <button
              id={ids.archiver}
              type="button"
              aria-disabled={archiver.isPending || undefined}
              onClick={() => {
                if (archiver.isPending) return;
                archiver.mutate(
                  { id: cible.id, hubId: cible.hubId },
                  {
                    onSuccess: () => {
                      annoncer(`« ${cible.titre} » est archivée.`);
                      apresDisparition();
                    },
                  },
                );
              }}
              className={secondaire}
            >
              {archiver.isPending ? "Archivage…" : "Archiver"}
            </button>
          )}
        </div>
      )}
      {archiver.isError && (
        <p key={archiver.submittedAt} role="alert" className={erreurTexte}>
          {messageDe(archiver.error, "La tâche n'a pas été archivée. Réessaie dans un instant.")}
        </p>
      )}
      {mode === "deplacer" && (
        <Deplacer
          cible={cible}
          comboId={ids.combo}
          annoncer={annoncer}
          onFait={() => (cible.kind === "rappel" ? apresDisparition() : rendreFocus())}
          onAnnuler={() => {
            if (directDeplacer) return rendreFocus();
            setMode("barre");
            focaliser("deplacer");
          }}
        />
      )}
    </div>
  );
}

function Deplacer({
  cible,
  comboId,
  annoncer,
  onFait,
  onAnnuler,
}: {
  cible: Cible;
  comboId: string;
  annoncer: (m: string) => void;
  onFait: () => void;
  onAnnuler: () => void;
}) {
  const choix = useChoix(true);
  const deplacer = useDeplacer();
  const ranger = useRangerRappel();
  const geste = cible.kind === "rappel" ? ranger : deplacer;
  const base = useId();
  const [valeur, setValeur] = useState("");
  const [erreur, setErreur] = useState(0);
  const titre = useRef<HTMLParagraphElement>(null);

  useEffect(() => {
    if (choix.data) document.getElementById(comboId)?.focus();
  }, [choix.data, comboId]);
  useEffect(() => {
    if (erreur) document.getElementById(comboId)?.focus();
  }, [erreur, comboId]);

  const hub = choix.data?.find((h) => h.id === cible.hubId);
  const exclue = cible.kind === "tache" ? cible.place : null;
  const options: Option[] = [
    { valeur: "", libelle: "Choisir une liste…" },
    ...(hub?.destinations ?? []).flatMap((d) =>
      d.entries.filter((e) => e.value !== exclue).map((e) => ({ valeur: e.value, libelle: `${d.project} › ${e.label}` })),
    ),
  ];

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (geste.isPending) return;
    if (!valeur) return setErreur((n) => n + 1);
    setErreur(0);
    const lieu = options.find((o) => o.valeur === valeur)?.libelle ?? "";
    if (cible.kind === "rappel") {
      ranger.mutate(
        { id: cible.id, hubId: cible.hubId, destination: valeur },
        {
          onSuccess: () => {
            annoncer(`Rappel rangé dans « ${lieu} ».`);
            onFait();
          },
        },
      );
    } else {
      deplacer.mutate(
        { id: cible.id, hubId: cible.hubId, destination: valeur },
        {
          onSuccess: (r) => {
            annoncer(r.message);
            onFait();
          },
        },
      );
    }
  };

  const titreTexte = cible.kind === "rappel" ? "Ranger ce rappel dans…" : "Déplacer cette tâche vers…";

  return (
    <form noValidate onSubmit={envoyer} aria-labelledby={`${base}-titre`} className="flex flex-col gap-2" data-testid="deplacer">
      <p ref={titre} id={`${base}-titre`} className="m-0 font-bold text-encre">
        {titreTexte}
      </p>
      {cible.kind === "rappel" && <p className={aide}>Il devient une tâche du projet choisi, assignée à toi, avec la même échéance.</p>}
      {choix.isPending ? (
        <p role="status" className={aide}>
          Chargement des listes…
        </p>
      ) : choix.isError ? (
        <p role="alert" className={erreurTexte}>
          Impossible de charger les listes.
        </p>
      ) : options.length === 1 ? (
        <p className={aide}>Aucune liste où la ranger dans ce hub.</p>
      ) : (
        <ListeCherchable
          etiquette="Chercher un projet ou une liste…"
          options={options}
          valeur={valeur}
          onChoisir={(v) => {
            setValeur(v);
            setErreur(0);
          }}
          inputId={comboId}
          invalid={erreur > 0}
          describedBy={erreur > 0 ? `${base}-erreur` : undefined}
          testId="choix-destination"
        />
      )}
      {erreur > 0 && (
        <p key={erreur} id={`${base}-erreur`} role="alert" className={erreurTexte}>
          Choisis une liste.
        </p>
      )}
      {geste.isError && (
        <p key={geste.submittedAt} role="alert" className={erreurTexte}>
          {messageDe(geste.error, "Ce déplacement n'est pas possible : la destination n'existe plus ou tu n'as pas les droits nécessaires.")}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={geste.isPending || undefined} className={principal}>
          {cible.kind === "rappel" ? "Ranger" : "Déplacer"}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}
