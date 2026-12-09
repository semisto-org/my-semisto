import { useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import { envoyerFichier } from "../api/envoiDirect";
import { useBrouillonComplet, useEnregistrerBrouillon } from "../api/brouillonLibre";
import { useMesBrouillons, useSupprimerBrouillon } from "../api/myDrafts";
import { useMesProjets } from "../api/myProjects";
import { RichText } from "../components/RichText";
import { ConfirmationEnLigne } from "../ui/ConfirmationEnLigne";
import { Echec, echecInitial } from "../ui/Echec";
import { ListeCherchable } from "../ui/ListeCherchable";
import { Corps, ChampTitre, bouton, boutonSecondaire, carte, focus, lienDiscret, refusServeur, useAlerte } from "./projet/ecriture";
import { useFocusALArrivee } from "./projet/annonceDArrivee";
import type { EditeurHandle } from "./messagerie/EditeurRiche";
import { corpsVide } from "./messagerie/riche";

// « Nouveau brouillon » et la reprise d'un brouillon sans destination (v1
// `drafts#index?ancienne=1`, `drafts#edit`) : un titre et un texte riche (fichiers
// joints compris), gardés pour plus tard. Un brouillon sans destination ne se
// publie pas ici : on choisit un projet (liste avec recherche) et on le reprend
// dans le composeur de ses messages, qui lui donne ce tableau.

export function BrouillonLibre() {
  const { id } = useParams();
  const [params] = useSearchParams();
  const brouillonId = id ? Number(id) : null;
  const h1 = useRef<HTMLHeadingElement>(null);
  const hubDemande = Number(params.get("hub")) || null;
  const liste = useMesBrouillons();
  // Sans `?hub=`, le hub est celui de la ligne du brouillon dans « Mes brouillons »
  // (tous hubs) : une personne de plusieurs hubs n'a pas de hub par défaut pour lui.
  const ligne = brouillonId === null ? undefined : liste.data?.brouillons.find((b) => b.id === brouillonId);
  const hubDeLecture = hubDemande ?? ligne?.hub_id ?? null;
  const requete = useBrouillonComplet(brouillonId, hubDeLecture, hubDemande !== null || liste.data !== undefined);
  useFocusALArrivee(brouillonId === null ? (liste.data ? "nouveau-brouillon" : null) : requete.data ? `brouillon-${brouillonId}` : null, h1);

  const titre = brouillonId === null ? "Nouveau brouillon" : "Reprendre le brouillon";
  const entete = (
    <>
      <Link to="/brouillons" className={lienDiscret}>
        Mes brouillons
      </Link>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.6rem,5vw,2.4rem)] font-black leading-tight text-brand-600 focus:outline-none">
        {titre}
      </h1>
    </>
  );

  if (brouillonId !== null) {
    if (requete.error instanceof ApiError && requete.error.status === 404) {
      return (
        <div className="flex min-w-0 max-w-3xl flex-col gap-3">
          {entete}
          <p className="m-0 text-loam-700" data-testid="brouillon-introuvable">
            Ce brouillon est introuvable : il a peut-être déjà été publié ou supprimé.
          </p>
        </div>
      );
    }
    if (echecInitial(requete)) return <Echec quoi="ce brouillon" requete={requete} testId="brouillon-echec" />;
    if (requete.data && !requete.data.editable_here) {
      return (
        <div className="flex min-w-0 max-w-3xl flex-col gap-3">
          {entete}
          <div className={`${carte} flex flex-col gap-3`} data-testid="brouillon-lecture">
            <p id="brouillon-lecture-pourquoi" className="m-0 rounded-lg bg-loam-50 px-3 py-2 text-sm text-loam-800">
              Ce brouillon contient une mise en forme que l'éditeur de l'app ne sait pas encore garder : tu le lis ici et tu le modifies
              dans l'ancienne version.
            </p>
            <a
              href={`/drafts/${requete.data.id}/edit`}
              aria-describedby="brouillon-lecture-pourquoi"
              className={`${boutonSecondaire} self-start ${focus}`}
              data-testid="brouillon-modifier-v1"
            >
              Modifier dans l'ancienne version
            </a>
            {requete.data.title && <h2 className="m-0 text-lg font-bold text-loam-900">{requete.data.title}</h2>}
            <RichText html={requete.data.body} level={3} data-testid="brouillon-lecture-corps" />
          </div>
        </div>
      );
    }
    if (!requete.data || !liste.data) {
      return (
        <div className="flex min-w-0 max-w-3xl flex-col gap-3">
          {entete}
          <p role="status" className="m-0 text-loam-600">
            Chargement…
          </p>
        </div>
      );
    }
  } else if (!liste.data) {
    return (
      <div className="flex min-w-0 max-w-3xl flex-col gap-3">
        {entete}
        <p role="status" className="m-0 text-loam-600">
          Chargement…
        </p>
      </div>
    );
  }

  const hubs = liste.data!.hubs;
  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-4">
      {entete}
      <Formulaire
        // Le formulaire part du brouillon tel qu'il était à l'ouverture.
        key={requete.data?.id ?? "nouveau"}
        brouillon={requete.data ? { id: requete.data.id, title: requete.data.title ?? "", body: requete.data.body, destination: requete.data.destination } : null}
        hubs={hubs}
        // Un brouillon existant garde SON hub (celui qu'il porte) ; un nouveau demande le sien.
        hubInitial={requete.data ? requete.data.hub_id : (hubDemande ?? (hubs.length === 1 ? hubs[0]!.id : null))}
      />
    </div>
  );
}

function Formulaire({
  brouillon,
  hubs,
  hubInitial,
}: {
  brouillon: { id: number; title: string; body: string; destination: { project: string } | null } | null;
  hubs: { id: number; name: string }[];
  hubInitial: number | null;
}) {
  const ids = useId();
  const navigate = useNavigate();
  const enregistrer = useEnregistrerBrouillon();
  const supprimer = useSupprimerBrouillon();
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const [titre, setTitre] = useState(brouillon?.title ?? "");
  const [hubId, setHubId] = useState<number | null>(hubInitial);
  const [erreurCorps, setErreurCorps] = useState<string | undefined>();
  const [erreurHub, setErreurHub] = useState<string | undefined>();
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const [confirmer, setConfirmer] = useState(false);
  const occupe = enregistrer.isPending;
  const [initial] = useState(brouillon?.body ?? "");

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    const html = editeur.current?.html() ?? initial;
    setAlerte(null);
    setErreurCorps(undefined);
    setErreurHub(undefined);
    if (hubId === null) {
      setErreurHub("Choisis le hub de ce brouillon.");
      setNErreurs((n) => n + 1);
      return document.getElementById(`${ids}-hub`)?.focus();
    }
    if (corpsVide(html)) {
      setErreurCorps("Écris ton brouillon avant de l'enregistrer.");
      setNErreurs((n) => n + 1);
      return editeur.current?.focus();
    }
    if (editeur.current?.enCours()) {
      return setAlerte("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    }
    enregistrer.mutate(
      { id: brouillon?.id ?? null, hubId, title: titre.trim(), body: html },
      {
        onSuccess: () => navigate("/brouillons", { state: { annonce: "Brouillon enregistré." } }),
        onError: (err) => setAlerte(refusServeur(err, "Le brouillon n'a pas pu être enregistré. Ton texte est gardé.", "message")),
      },
    );
  };

  return (
    <form noValidate onSubmit={envoyer} className={`${carte} flex flex-col gap-5`} data-testid="brouillon-libre">
      <p className="m-0 text-sm text-loam-700">
        {brouillon
          ? "Ce brouillon n'a pas encore de projet. Enregistre tes corrections, puis choisis où le publier."
          : "Écris maintenant, choisis où le publier plus tard : ce brouillon n'a pas de destination."}
      </p>
      {hubs.length > 1 && !brouillon && (
        <div className="flex flex-col gap-1">
          <ListeCherchable
            etiquette="Hub du brouillon"
            etiquetteVisible="text-sm font-bold text-loam-800"
            inputId={`${ids}-hub`}
            options={[{ valeur: "", libelle: "Choisir un hub" }, ...hubs.map((h) => ({ valeur: String(h.id), libelle: h.name }))]}
            valeur={hubId === null ? "" : String(hubId)}
            onChoisir={(v) => setHubId(v ? Number(v) : null)}
            invalid={Boolean(erreurHub)}
            describedBy={erreurHub ? `${ids}-hub-erreur` : undefined}
          />
          {erreurHub && (
            <p key={nErreurs} id={`${ids}-hub-erreur`} role="alert" className="m-0 text-sm font-bold text-red-700">
              {erreurHub}
            </p>
          )}
        </div>
      )}
      <ChampTitre ids={ids} titre={titre} setTitre={setTitre} cle={nErreurs} occupe={occupe} champTitre={champTitre} />
      <Corps
        ids={ids}
        editeur={editeur}
        initial={initial}
        libelle="Texte du brouillon"
        erreur={erreurCorps}
        cle={nErreurs}
        // Un nouveau brouillon n'a pas de hub tant qu'il n'est pas choisi : pas de téléversement avant.
        televerser={hubId === null ? undefined : (f) => envoyerFichier(f, { hubId })}
      />
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {occupe ? "Enregistrement…" : "Enregistrer le brouillon"}
        </button>
        <Link to="/brouillons" className={lienDiscret}>
          Annuler
        </Link>
        {brouillon && hubId !== null && !confirmer && (
          <button type="button" onClick={() => setConfirmer(true)} className={`${boutonSecondaire} text-red-700`}>
            Supprimer
          </button>
        )}
      </div>
      {confirmer && brouillon && hubId !== null && (
        <ConfirmationEnLigne
          texte="Supprimer ce brouillon ? Il disparaît pour de bon."
          libelle="Supprimer"
          danger
          nommeeParLaQuestion
          envoi={supprimer.isPending}
          onConfirmer={() =>
            supprimer.mutate(
              { id: brouillon.id, hubId },
              {
                onSuccess: () => navigate("/brouillons", { state: { annonce: "Brouillon supprimé." } }),
                onError: () => {
                  setConfirmer(false);
                  setAlerte("Le brouillon n'a pas pu être supprimé. Réessaie dans un instant.");
                },
              },
            )
          }
          onAnnuler={() => setConfirmer(false)}
        />
      )}
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}
      {brouillon && hubId !== null && <Destination brouillonId={brouillon.id} hubId={hubId} />}
    </form>
  );
}

// « Où le publier » : un projet du hub (liste avec recherche) où je peux écrire ;
// son composeur de messages reprend le brouillon et le range dans ce tableau.
function Destination({ brouillonId, hubId }: { brouillonId: number; hubId: number }) {
  const projets = useMesProjets("miens");
  const navigate = useNavigate();
  const [projet, setProjet] = useState("");
  const options = (projets.data?.projets ?? []).filter((p) => p.hub_id === hubId && !p.archived && !p.read_only);
  return (
    <section aria-labelledby="destination-titre" className="flex flex-col gap-2 border-t border-loam-200 pt-4" data-testid="brouillon-destination">
      <h2 id="destination-titre" className="m-0 text-lg font-bold text-loam-900">
        Où le publier
      </h2>
      <p className="m-0 text-sm text-loam-700">Enregistre d'abord tes corrections ci-dessus. Le projet choisi rouvre ce brouillon dans son composeur de messages.</p>
      <ListeCherchable
        etiquette="Projet de destination"
        etiquetteVisible="text-sm font-bold text-loam-800"
        options={[{ valeur: "", libelle: "Choisir un projet" }, ...options.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
        valeur={projet}
        onChoisir={setProjet}
      />
      <div>
        <button
          type="button"
          aria-disabled={!projet || undefined}
          onClick={() => projet && navigate(`/projets/${projet}/messages/nouveau?brouillon=${brouillonId}`)}
          className={`${boutonSecondaire} ${focus}`}
        >
          Reprendre dans ce projet
        </button>
      </div>
    </section>
  );
}
