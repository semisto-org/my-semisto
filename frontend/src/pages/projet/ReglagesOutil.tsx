import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useReglagesDuProjet, useReglerOutil, useRetirerOutil, type Outil } from "../../api/projectSettings";
import { useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { aide, bouton, boutonSecondaire, carte, champ, etiquette, focus, useAlerte } from "./ecriture";

// « Réglages de l'outil », d'après la v1 (`tools#edit`, #808 / #825) : renommer
// l'outil dans CE projet (vidé, il reprend son nom par défaut dans le hub),
// l'adresse d'un lien externe ou d'une carte du Designer, la phrase d'un lien
// externe, les cases propres au type, et le retrait d'un outil vide. Réservé
// aux admins du projet et du hub. Les onglets, le Chat (chaque salon) et le
// Calendrier ont ce même écran.

const erreurDeChamp = "m-0 text-sm font-bold text-red-700";
const ADRESSE_MANQUANTE = "Colle l'adresse du lien.";
const CARTE_MANQUANTE = "Colle l'adresse de la carte du Designer.";

const refus = (e: unknown, defaut: string) => {
  if (!(e instanceof ApiError)) return defaut;
  switch (e.code) {
    case "project_admins_only":
      return "Seuls les admins du projet, ou du hub, règlent ses outils.";
    case "tool_not_empty":
      return "Cet outil contient du travail : retire-le d'abord de la liste des onglets, ou vide-le.";
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    default: {
      const messages = (e.details as { error?: { messages?: string[] } }).error?.messages;
      return messages?.length ? `${defaut} ${messages.join(" ")}` : defaut;
    }
  }
};

export function ReglagesOutil() {
  const { id, outilId } = useParams();
  const projetId = Number(id);
  const toolId = Number(outilId);
  const valide = [projetId, toolId].every((n) => Number.isInteger(n) && n > 0);
  const requete = useReglagesDuProjet(projetId);
  const h1 = useRef<HTMLHeadingElement>(null);
  const r = requete.data;
  // Un onglet, ou le Chat et le Calendrier (hors des onglets, mêmes réglages d'instance).
  const outil = r ? [...r.outils, ...r.outils_hors_onglets].find((o) => o.id === toolId) : undefined;
  const erreur = requete.error instanceof ApiError ? requete.error : null;
  const ferme = !valide || (erreur && [403, 404].includes(erreur.status)) || (r && !outil);
  const retour = valide ? `/projets/${projetId}/reglages` : "/projets";
  const pret = Boolean(outil) || Boolean(ferme) || requete.isError;
  const pose = useRef(false);
  useEffect(() => {
    if (!pret || pose.current) return;
    pose.current = true;
    h1.current?.focus();
  }, [pret]);

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={retour} className={`inline-flex min-h-11 min-w-0 items-center gap-1 font-bold text-brand-700 no-underline [overflow-wrap:anywhere] hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          Réglages du projet
        </Link>
        {r && <span className="min-w-0 text-loam-600 [overflow-wrap:anywhere]">{r.projet.name}</span>}
      </nav>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-brand-600 focus:outline-none">
        Réglages de l'outil
      </h1>
      {ferme ? (
        <p className="m-0 text-loam-700">
          {erreur?.code === "project_admins_only" ? "Seuls les admins du projet, ou du hub, règlent ses outils." : "Cet outil est introuvable, ou tu n'y as pas accès."}{" "}
          <Link to={erreur?.status === 403 && valide ? `/projets/${projetId}` : retour} className={`font-bold text-brand-700 underline ${focus}`}>
            {erreur?.status === 403 && valide ? "Revenir au projet" : valide ? "Revenir aux réglages du projet" : "Voir les projets"}
          </Link>
        </p>
      ) : r && outil ? (
        <Formulaire key={outil.id} projetId={projetId} hubId={r.projet.hub_id} outil={outil} retour={retour} />
      ) : requete.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les réglages.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => h1.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="text-loam-500">
          Chargement des réglages…
        </p>
      )}
    </div>
  );
}

function Formulaire({ projetId, hubId, outil, retour }: { projetId: number; hubId: number; outil: Outil; retour: string }) {
  const ids = useId();
  const navigate = useNavigate();
  const regler = useReglerOutil(projetId, hubId);
  const retirer = useRetirerOutil(projetId, hubId);
  const [annonce, annoncer] = useAnnouncer();
  const [nom, setNom] = useState(outil.custom_name);
  const [url, setUrl] = useState(outil.url ?? "");
  const [description, setDescription] = useState(outil.description ?? "");
  const [cases, setCases] = useState<Record<string, boolean>>(() => Object.fromEntries(outil.reglages.map((x) => [x.cle, x.actif])));
  const [erreurUrl, setErreurUrl] = useState<string | null>(null);
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const [confirmer, setConfirmer] = useState(false);
  const champUrl = useRef<HTMLInputElement>(null);
  const boutonRetirer = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (nErreurs > 0) champUrl.current?.focus();
  }, [nErreurs]);

  const lien = outil.kind === "external_link";
  const defaut = outil.default_name;

  const enregistrer = (e: FormEvent) => {
    e.preventDefault();
    if (regler.isPending) return;
    setAlerte(null);
    if (outil.url_kind && !url.trim()) {
      setErreurUrl(outil.kind === "designer_map" ? CARTE_MANQUANTE : ADRESSE_MANQUANTE);
      setNErreurs((n) => n + 1);
      return;
    }
    setErreurUrl(null);
    regler.mutate(
      {
        outilId: outil.id,
        name: nom.trim(),
        ...(outil.url_kind ? { url: url.trim() } : {}),
        ...(lien ? { description: description.trim() } : {}),
        ...(outil.reglages.length > 0 ? { settings: cases } : {}),
      },
      {
        onSuccess: () => annoncer("Réglages de l'outil enregistrés."),
        onError: (err) => {
          // Une adresse refusée (pas une carte du Designer) se dit sur son champ.
          if (outil.url_kind && err instanceof ApiError && err.status === 422) {
            const messages = (err.details as { error?: { messages?: string[] } }).error?.messages;
            setErreurUrl(messages?.length ? messages.join(" ") : "Cette adresse n'est pas valide.");
            setNErreurs((n) => n + 1);
            return;
          }
          setAlerte(refus(err, "Les réglages n'ont pas pu être enregistrés. Ta saisie est gardée."));
        },
      },
    );
  };

  const retirerOutil = () => {
    if (retirer.isPending) return;
    setAlerte(null);
    retirer.mutate(outil.id, {
      onSuccess: () => navigate(retour, { state: { annonce: `${outil.name} retiré.` } }),
      onError: (err) => {
        setConfirmer(false);
        setAlerte(refus(err, `${outil.name} n'a pas pu être retiré.`));
        window.setTimeout(() => boutonRetirer.current?.focus());
      },
    });
  };

  return (
    <>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <form onSubmit={enregistrer} noValidate data-testid="tool-settings-form" className={`${carte} flex flex-col gap-4`}>
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-nom`} className={etiquette}>
            Nom
          </label>
          <input id={`${ids}-nom`} type="text" value={nom} placeholder={defaut} onChange={(e) => setNom(e.target.value)} aria-describedby={`${ids}-nom-aide`} className={champ} />
          <p id={`${ids}-nom-aide`} className={aide}>
            {lien
              ? "Vide, l'onglet porte l'adresse du lien."
              : `Vide, l'outil reprend son nom par défaut dans ce hub : « ${defaut} ».`}
          </p>
        </div>

        {outil.url_kind && (
          <div className="flex flex-col gap-1">
            <label htmlFor={`${ids}-url`} className={etiquette}>
              {outil.kind === "designer_map" ? "URL de la carte sur le Semisto Designer" : "Adresse du lien"}
            </label>
            <input
              ref={champUrl}
              id={`${ids}-url`}
              type="url"
              inputMode="url"
              value={url}
              onChange={(e) => setUrl(e.target.value)}
              aria-invalid={erreurUrl ? true : undefined}
              aria-describedby={erreurUrl ? `${ids}-url-erreur` : undefined}
              className={champ}
            />
            {erreurUrl && (
              <p key={nErreurs} id={`${ids}-url-erreur`} role="alert" className={erreurDeChamp}>
                {erreurUrl}
              </p>
            )}
          </div>
        )}

        {lien && (
          <div className="flex flex-col gap-1">
            <label htmlFor={`${ids}-description`} className={etiquette}>
              Description
            </label>
            <textarea
              id={`${ids}-description`}
              rows={2}
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              aria-describedby={`${ids}-description-aide`}
              className={`${champ} py-2`}
            />
            <p id={`${ids}-description-aide`} className={aide}>
              Une phrase pour dire ce qu'on trouve au bout du lien. Facultatif.
            </p>
          </div>
        )}

        {outil.reglages.length > 0 && (
          <fieldset className="m-0 flex flex-col gap-3 border-0 p-0" data-testid="tool-settings-fieldset">
            <legend className="p-0 text-sm font-bold text-loam-800">Réglages de cette instance</legend>
            <p className={aide}>Ces réglages ne valent que pour cet outil-ci, dans ce projet.</p>
            {outil.reglages.map((x) => (
              <label key={x.cle} className="flex min-h-11 cursor-pointer items-start gap-3">
                <input
                  type="checkbox"
                  checked={cases[x.cle] ?? x.actif}
                  onChange={(e) => setCases((c) => ({ ...c, [x.cle]: e.target.checked }))}
                  className="mt-1 h-5 w-5 flex-none accent-brand-600"
                />
                <span className="flex flex-col">
                  <span className="text-[15px] font-bold text-loam-800">{x.libelle}</span>
                  <span className={aide}>{x.aide}</span>
                </span>
              </label>
            ))}
          </fieldset>
        )}

        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={regler.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            {regler.isPending ? "Enregistrement…" : "Enregistrer"}
          </button>
          <Link to={retour} className={`${boutonSecondaire}`}>
            Annuler
          </Link>
        </div>
      </form>

      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-red-50 p-3 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}

      <section aria-labelledby={`${ids}-retrait`} className={`${carte} flex flex-col gap-3`}>
        <h2 id={`${ids}-retrait`} className="m-0 text-lg font-black text-brand-800">
          Retirer l'outil
        </h2>
        {outil.removable ? (
          <>
            <p className="m-0 text-sm text-loam-700">
              {lien ? "Un lien externe n'a pas de contenu à perdre : il peut quitter ce projet à tout moment." : "Cet outil ne contient rien : il peut quitter ce projet sans rien emporter."}
            </p>
            {confirmer ? (
              <ConfirmationEnLigne
                texte={`Retirer « ${outil.name} » de ce projet ? L'outil disparaît des onglets ; on peut le réinstaller plus tard.`}
                libelle="Retirer"
                danger
                nommeeParLaQuestion
                envoi={retirer.isPending}
                onConfirmer={retirerOutil}
                onAnnuler={() => {
                  setConfirmer(false);
                  window.setTimeout(() => boutonRetirer.current?.focus());
                }}
              />
            ) : (
              <div>
                <button ref={boutonRetirer} type="button" aria-expanded={false} onClick={() => setConfirmer(true)} className={`${bouton} bg-white text-red-800 ring-1 ring-inset ring-red-200`}>
                  {`Retirer ${outil.name}`}
                </button>
              </div>
            )}
          </>
        ) : (
          <p className="m-0 text-sm text-loam-700" data-testid="tool-remove-blocked">
            {`« ${outil.name} » contient du travail. Vide-le d'abord, ou laisse-le en place et masque-le dans la liste des onglets avec la case « Afficher ».`}
          </p>
        )}
      </section>

    </>
  );
}
