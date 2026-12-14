import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useApercuFusion,
  useFusionner,
  usePersonnesFusionPrechoisies,
  useRechercheFusion,
  type PersonneFusionnable,
  type PorteeFusion,
  type RecapFusion,
} from "../../api/network";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { useFocusALArrivee } from "../projet/annonceDArrivee";

// « Fusionner des personnes » (v1 /adminland/people_merges, #549). Deux portées :
// `reseau` (superadmins, toutes les personnes, `/app/network/people-merges`) et
// `hub` (admins du hub, les humains de CE hub, `/app/hub/settings/people-merges` ;
// un compte présent dans un autre hub exige un superadmin, comme en v1, et les
// deux comptes choisis par la page v1 `?survivor_id=&absorbed_id=` sont repris).
// Un compte est GLOBAL : la fusion touche tous ses hubs. Le geste
// est DÉFINITIF : on choisit qui survit et qui est absorbé, l'écran dit COMBIEN
// de choses passeront de l'un à l'autre, puis une confirmation nomme les deux
// personnes avant d'envoyer. La fusion elle-même est celle du serveur (v1) ;
// elle est refusée pendant une prise d'identité.

const champ = `block min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-[15px] text-encre ${focus}`;
const intertitre = "m-0 text-sm font-semibold uppercase tracking-[0.12em] text-texte-discret";
const nombre = new Intl.NumberFormat("fr-BE");
const pluriel = (n: number, un: string, plusieurs: string) => `${nombre.format(n)} ${n > 1 ? plusieurs : un}`;

export function lignesRecap(r: RecapFusion): string[] {
  return [
    `${pluriel(r.recordings, "enregistrement créé", "enregistrements créés")} (messages, documents, tâches…)`,
    pluriel(r.events, "événement d'activité", "événements d'activité"),
    pluriel(r.comments, "commentaire", "commentaires"),
    pluriel(r.boosts, "boost", "boosts"),
    pluriel(r.subscriptions, "abonnement", "abonnements"),
    pluriel(r.assignments, "assignation de tâches et de cartes", "assignations de tâches et de cartes"),
    `${nombre.format(r.timesheet_hours)} ${r.timesheet_hours > 1 ? "heures" : "heure"} de timesheet`,
    pluriel(r.enrollments, "adhésion", "adhésions"),
  ];
}

function phraseDe(err: unknown) {
  if (err instanceof ApiError) {
    const e = err.details.error as { message?: unknown; messages?: unknown } | undefined;
    if (typeof e?.message === "string") return e.message;
    if (Array.isArray(e?.messages) && typeof e.messages[0] === "string") return e.messages[0];
    if (err.code === "same_person") return "Choisis deux personnes différentes.";
    if (err.status === 404) return "Une de ces personnes n'existe plus. Relance la recherche.";
    if (err.status === 403) return "Seuls les superadmins fusionnent des personnes, et pas pendant une prise d'identité.";
  }
  return "La fusion n'a pas pu se faire : réessaie dans un instant.";
}

// Un refus (403) se dit au niveau de la page : réservé aux superadmins, ou
// geste refusé pendant une prise d'identité (comme PrisesIdentite).
// Un compte d'un autre hub (`needs_superadmin`) n'est pas un refus de page : il se dit sous le choix.
const estRefus = (err: unknown): err is ApiError =>
  err instanceof ApiError && err.status === 403 && err.code !== "same_person" && err.code !== "needs_superadmin";

function phraseRefus(err: ApiError, portee: PorteeFusion) {
  const m = (err.details.error as { message?: unknown } | undefined)?.message;
  if (typeof m === "string") return m;
  if (err.code === "impersonation_refused") return "Pendant une prise d'identité, on ne fusionne pas de comptes.";
  return portee === "hub" ? "Cette page est réservée aux admins du hub." : "Cette page est réservée aux superadmins.";
}

function phraseRecherche(err: unknown) {
  const m = err instanceof ApiError ? (err.details.error as { message?: unknown } | undefined)?.message : undefined;
  return typeof m === "string" ? m : "La recherche n'a pas abouti : réessaie dans un instant.";
}

const hubsDe = (p: PersonneFusionnable) => {
  const noms = p.hubs.length ? p.hubs.map((h) => h.name).join(", ") : "aucun hub";
  return p.hors_portee ? `${noms}, et un autre hub : seul un superadmin la fusionne` : noms;
};

function Choix({
  etiquette,
  aide,
  choisie,
  autre,
  onChoisir,
  onChanger,
  onRefus,
  testId,
  portee,
}: {
  portee: PorteeFusion;
  etiquette: string;
  aide: string;
  choisie: PersonneFusionnable | null;
  autre: PersonneFusionnable | null;
  onChoisir: (p: PersonneFusionnable) => void;
  onChanger: () => void;
  onRefus: (err: ApiError) => void;
  testId: string;
}) {
  const uid = useId();
  const [saisie, setSaisie] = useState("");
  const [motif, setMotif] = useState("");
  const requete = useRechercheFusion(motif, portee);
  const champRef = useRef<HTMLInputElement>(null);
  const changerRef = useRef<HTMLButtonElement>(null);
  const focusApres = useRef<"changer" | "champ" | null>(null);
  const [annonce, annoncer] = useAnnouncer();
  const refus = estRefus(requete.error) ? requete.error : null;

  useEffect(() => {
    if (refus) onRefus(refus);
  }, [refus, onRefus]);

  // Le bouton cliqué (« Choisir » ou « Changer ») est démonté : le focus passe
  // au bouton « Changer » de la personne choisie, ou au champ de recherche.
  useEffect(() => {
    if (focusApres.current === "changer" && choisie) changerRef.current?.focus();
    else if (focusApres.current === "champ" && !choisie) champRef.current?.focus();
    focusApres.current = null;
  }, [choisie]);

  const chercher = (ev: FormEvent) => {
    ev.preventDefault();
    const m = saisie.trim();
    setMotif(m.length >= 2 ? m : "");
    if (m.length < 2) annoncer("Tape au moins deux lettres.");
  };

  const resultats = requete.data && requete.data.query === motif ? requete.data : null;

  return (
    <section aria-labelledby={`${uid}-t`} className={`${carte} flex min-w-0 flex-col gap-3 px-5 py-4`} data-testid={testId}>
      <h2 id={`${uid}-t`} className={intertitre}>
        {etiquette}
      </h2>
      {choisie ? (
        <div className="flex flex-wrap items-center gap-3">
          <span className="min-w-0 flex-1" data-testid={`${testId}-choisie`}>
            <strong className="block text-encre">{choisie.name}</strong>
            {choisie.email && <span className="block text-xs text-texte-discret [overflow-wrap:anywhere]">{choisie.email}</span>}
            <span className="block text-xs text-encre-douce">{hubsDe(choisie)}</span>
          </span>
          <button
            ref={changerRef}
            type="button"
            onClick={() => {
              focusApres.current = "champ";
              onChanger();
            }}
            aria-label={`Changer la personne : ${choisie.name}`} className={`${bouton} border border-encre/20 bg-white text-encre`}>
            Changer
          </button>
        </div>
      ) : (
        <>
          <p className="m-0 text-sm text-encre-douce">{aide}</p>
          <form onSubmit={chercher} role="search" aria-labelledby={`${uid}-t`} className="flex flex-col gap-2">
            <label htmlFor={`${uid}-q`} className="text-sm font-medium text-encre-douce">
              Nom, prénom ou e-mail
            </label>
            <div className="flex flex-wrap items-center gap-2">
              <input
                id={`${uid}-q`}
                ref={champRef}
                type="search"
                value={saisie}
                onChange={(e) => setSaisie(e.target.value)}
                autoComplete="off"
                className={`${champ} flex-1`}
              />
              <button type="submit" className={`${bouton} bg-encre text-white`}>
                Chercher
              </button>
            </div>
          </form>
          {requete.isError && !refus && (
            <p role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid={`${testId}-erreur`}>
              {phraseRecherche(requete.error)}
            </p>
          )}
          {motif && !resultats && !requete.isError && <p className="m-0 text-sm text-texte-discret">Recherche…</p>}
          {resultats && resultats.results.length === 0 && (
            <p className="m-0 text-sm text-texte-discret" data-testid={`${testId}-aucun`}>
              Aucune personne ne correspond.
            </p>
          )}
          {resultats && resultats.results.length > 0 && (
            <>
              {resultats.truncated && <p className="m-0 text-sm text-encre-douce">Plus de {resultats.results_max} personnes : affine la recherche.</p>}
              <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
                {resultats.results.map((p) => (
                  <li key={p.id} className="flex flex-wrap items-center gap-2 py-2 text-sm" data-testid={`${testId}-candidat`}>
                    <span className="min-w-0 flex-1">
                      <strong className="block text-encre">{p.name}</strong>
                      {p.email && <span className="block text-xs text-texte-discret [overflow-wrap:anywhere]">{p.email}</span>}
                      <span className="block text-xs text-encre-douce">{hubsDe(p)}</span>
                    </span>
                    <button
                      type="button"
                      disabled={autre?.id === p.id}
                      onClick={() => {
                        focusApres.current = "changer";
                        onChoisir(p);
                      }}
                      aria-label={`Choisir ${p.name}`}
                      className={`${bouton} bg-encre text-sm text-white disabled:cursor-not-allowed disabled:opacity-50`}
                    >
                      {autre?.id === p.id ? "Déjà choisie" : "Choisir"}
                    </button>
                  </li>
                ))}
              </ul>
            </>
          )}
        </>
      )}
      <p role="status" className="sr-only">
        {annonce}
      </p>
    </section>
  );
}

export function FusionPersonnes({ portee = "reseau" }: { portee?: PorteeFusion }) {
  const [gardee, setGardee] = useState<PersonneFusionnable | null>(null);
  const [absorbee, setAbsorbee] = useState<PersonneFusionnable | null>(null);
  const [confirmer, setConfirmer] = useState(false);
  const [fait, setFait] = useState<string | null>(null);
  const [erreur, setErreur, erreurN] = useAlertText();
  const [tour, setTour] = useState(0);
  const [refusRecherche, setRefusRecherche] = useState<ApiError | null>(null);
  const apercu = useApercuFusion(gardee?.id ?? null, absorbee?.id ?? null, portee);
  const fusionner = useFusionner(portee);

  // La page v1 emportait deux comptes déjà choisis (`?survivor_id=&absorbed_id=`) : on les reprend, relus dans le hub.
  const [params] = useSearchParams();
  const prechoix = portee === "hub" ? [params.get("survivor_id"), params.get("absorbed_id")].map((v) => Number(v)).filter((n) => Number.isInteger(n) && n > 0) : [];
  const prechoisies = usePersonnesFusionPrechoisies(prechoix);
  const reprise = useRef(false);
  useEffect(() => {
    if (reprise.current || !prechoisies.data) return;
    reprise.current = true;
    const [survivant, absorbe] = [params.get("survivor_id"), params.get("absorbed_id")].map((v) => prechoisies.data.find((p) => String(p.id) === v) ?? null);
    if (survivant) setGardee(survivant);
    if (absorbe) setAbsorbee(absorbe);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [prechoisies.data]);
  const titre = useRef<HTMLHeadingElement>(null);
  const confirmation = useRef<HTMLDivElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  useFocusALArrivee("fusion-personnes", titre);

  const refus = estRefus(apercu.error) ? apercu.error : refusRecherche;
  const hub = portee === "hub";
  const d = apercu.data;

  const demander = () => {
    setErreur(null);
    setConfirmer(true);
    window.setTimeout(() => confirmation.current?.focus(), 0);
  };
  const annuler = () => {
    setConfirmer(false);
    window.setTimeout(() => declencheur.current?.focus(), 0);
  };
  const valider = () => {
    if (!gardee || !absorbee || fusionner.isPending) return;
    setErreur(null);
    fusionner.mutate(
      { survivor_id: gardee.id, absorbed_id: absorbee.id },
      {
        onSuccess: (r) => {
          setFait(r.message);
          setConfirmer(false);
          setGardee(null);
          setAbsorbee(null);
          setTour((n) => n + 1);
          setRefusRecherche(null);
          window.setTimeout(() => titre.current?.focus(), 0);
        },
        onError: (err) => {
          setErreur(phraseDe(err));
          setConfirmer(false);
          window.setTimeout(() => declencheur.current?.focus(), 0);
        },
      },
    );
  };

  const reinitialiser = (action: () => void) => {
    setConfirmer(false);
    setFait(null);
    setErreur(null);
    action();
  };

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-6" data-testid="fusion-personnes">
      <header className="flex flex-col gap-2">
        <nav aria-label="Fil d'Ariane" className="text-sm text-texte-discret">
          <Link to={hub ? "/hub/settings/adminland" : "/network/hubs"} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            {hub ? "Adminland" : "Réseau des hubs"}
          </Link>
        </nav>
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Fusionner des personnes
        </h1>
        <p className="m-0 text-encre-douce">
          {hub
            ? "Pour réunir deux comptes en double de ce hub. Un compte est global : si l'une des deux personnes est aussi dans un autre hub, seul un superadmin peut les fusionner. "
            : "Pour réunir deux comptes en double. Un compte est global : la fusion touche tous les hubs de la personne absorbée. "}
          Elle est définitive et ne peut pas être annulée.
        </p>
      </header>

      {fait && (
        <p role="status" className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm font-semibold text-encre" data-testid="fusion-faite">
          {fait}
        </p>
      )}

      <Choix
        key={`gardee-${tour}`}
        portee={portee}
        testId="fusion-gardee"
        etiquette="Personne conservée"
        aide="Son compte reste : il reçoit tout l'historique de l'autre."
        choisie={gardee}
        autre={absorbee}
        onChoisir={(p) => reinitialiser(() => setGardee(p))}
        onChanger={() => reinitialiser(() => setGardee(null))}
        onRefus={setRefusRecherche}
      />
      <Choix
        key={`absorbee-${tour}`}
        portee={portee}
        testId="fusion-absorbee"
        etiquette="Personne absorbée"
        aide="Son compte disparaît : tout ce qu'elle a fait passe à la personne conservée."
        choisie={absorbee}
        autre={gardee}
        onChoisir={(p) => reinitialiser(() => setAbsorbee(p))}
        onChanger={() => reinitialiser(() => setAbsorbee(null))}
        onRefus={setRefusRecherche}
      />

      {erreur && (
        <p key={erreurN} role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid="fusion-erreur">
          {erreur}
        </p>
      )}

      {refus ? (
        <p role="alert" className="m-0 text-encre" data-testid="fusion-refus">
          {phraseRefus(refus, portee)}
        </p>
      ) : apercu.isError ? (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid="fusion-apercu-erreur">
          {phraseDe(apercu.error)}
        </p>
      ) : apercu.isPending && apercu.fetchStatus === "fetching" ? (
        <p role="status" className="m-0 text-texte-discret">
          Calcul du récapitulatif…
        </p>
      ) : d && gardee && absorbee ? (
        <section className={`${carte} flex flex-col gap-3 px-5 py-4`} aria-labelledby="fusion-recap-t" data-testid="fusion-recap">
          <h2 id="fusion-recap-t" className={intertitre}>
            Ce qui sera déplacé
          </h2>
          <p className="m-0 text-sm text-encre-douce">
            En validant, voici ce qui passera de {absorbee.name} à {gardee.name} :
          </p>
          <ul className="m-0 grid list-none gap-1 p-0 text-sm text-encre sm:grid-cols-2" data-testid="fusion-comptes">
            {lignesRecap(d.preview).map((l) => (
              <li key={l}>{l}</li>
            ))}
          </ul>
          {d.preview.double_paid_hubs.length > 0 && (
            <p className="m-0 rounded-lg bg-tuile-ble p-3 text-sm text-ton-attention" data-testid="fusion-double-paiement">
              Cotisation payée deux fois dans : {d.preview.double_paid_hubs.join(", ")}. La fusion garde les deux paiements visibles sur l'adhésion restante :
              l'avoir éventuel reste un geste manuel.
            </p>
          )}
          <p className="m-0 text-sm text-texte-discret" data-testid="fusion-alias">
            L'adresse {d.absorbed.alias_email} restera un alias du compte conservé : les e-mails transférés continueront d'arriver, mais elle ne permettra plus de
            se connecter.
          </p>
          <p className="m-0 text-sm font-semibold text-alerte">Cette fusion est définitive. Elle ne peut pas être annulée.</p>

          {confirmer ? (
            <div
              ref={confirmation}
              tabIndex={-1}
              role="alertdialog"
              aria-labelledby="fusion-confirme-t"
              className="flex flex-col gap-3 rounded-xl border-2 border-alerte/30 bg-tuile-rose p-4 focus:outline-none"
              data-testid="fusion-confirmation"
            >
              <p id="fusion-confirme-t" className="m-0 text-sm font-semibold text-ton-erreur">
                Fusionner {absorbee.name} dans {gardee.name} ? Le compte de {absorbee.name} disparaîtra et tout ce qui est listé ci-dessus passera à {gardee.name}.
                C'est définitif.
              </p>
              <div className="flex flex-wrap gap-2">
                <button
                  type="button"
                  onClick={valider}
                  aria-disabled={fusionner.isPending || undefined}
                  className={`${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:cursor-wait aria-disabled:opacity-70`}
                  data-testid="fusion-valider"
                >
                  {fusionner.isPending ? "Fusion en cours…" : `Oui, fusionner ${absorbee.name} dans ${gardee.name}`}
                </button>
                <button type="button" onClick={annuler} className={`${bouton} border border-encre/20 bg-white text-encre`}>
                  Annuler
                </button>
              </div>
            </div>
          ) : (
            <div>
              <button ref={declencheur} type="button" onClick={demander} className={`${bouton} border-2 border-alerte bg-white text-alerte`} data-testid="fusion-demander">
                Fusionner…
              </button>
            </div>
          )}
        </section>
      ) : null}
    </div>
  );
}
