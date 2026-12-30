import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import { useEpingler, type Projet } from "../api/myProjects";
import { useDossier, useModifierDossier, useSupprimerDossier, type ActiviteDuDossier, type DossierLigne } from "../api/projectFolders";
import { ilYa, jourDe } from "../lib/dates";
import { useAnnouncer } from "../lib/announce";
import { Avatar } from "../ui/Avatar";
import { ConfirmationEnLigne } from "../ui/ConfirmationEnLigne";
import { Grille } from "./Projets";
import { useAnnonceDArrivee } from "./projet/annonceDArrivee";

// La page d'un dossier de projets, d'après `folders#show` de la v1 : le nom, la
// couleur et l'icône du dossier (« Renommer » les change), « Supprimer » (avec
// confirmation : ses projets sortent du dossier, ils ne sont pas supprimés), les
// projets du dossier que je peux ouvrir, la porte de ses archivés et l'activité
// du dossier seul. Le hub est celui de l'adresse (`?hub=`), comme « Projets
// archivés » : un dossier appartient à UN hub.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base text-encre sm:text-[15px] ${focus}`;
const etiquette = "text-sm font-bold text-encre";

const nombreDeProjets = (n: number) => `${n} projet${n > 1 ? "s" : ""}`;
const jourLong = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "Europe/Brussels" }).format(new Date(iso));

export function DossierDeProjets() {
  const { id } = useParams();
  const dossierId = Number(id);
  const [params] = useSearchParams();
  const hubParam = Number(params.get("hub"));
  const hubDemande = Number.isInteger(hubParam) && hubParam > 0 ? hubParam : null;
  const requete = useDossier(dossierId, hubDemande);
  const d = requete.data;
  const h1 = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnouncer();
  useEffect(() => h1.current?.focus(), []);
  useAnnonceDArrivee(Boolean(d), h1, annoncer);
  const err = requete.error instanceof ApiError ? requete.error : null;
  const introuvable = !Number.isInteger(dossierId) || dossierId <= 0 || (err !== null && [403, 404].includes(err.status));

  return (
    <div className="flex max-w-page flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to="/projects" className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          Projets
        </Link>
        {d && (
          <>
            <span aria-hidden="true" className="text-texte-discret">›</span>
            <span aria-current="page" className="inline-flex min-h-11 items-center gap-1.5 font-bold text-encre" data-testid="dossier-courant">
              <Glyphe dossier={d.dossier} petit />
              {d.dossier.name}
            </span>
          </>
        )}
      </nav>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {introuvable ? (
        <>
          <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre focus:outline-none">
            Dossier introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Ce dossier est introuvable, ou tu n'y as pas accès.{" "}
            <Link to="/projects" className={`font-bold text-prune underline ${focus}`}>
              Voir les projets
            </Link>
          </p>
        </>
      ) : requete.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger ce dossier.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => h1.current?.focus())} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : !d ? (
        <>
          <h1 ref={h1} tabIndex={-1} className="sr-only focus:outline-none">
            Dossier
          </h1>
          <p role="status" className="text-texte-discret">
            Chargement du dossier…
          </p>
        </>
      ) : (
        <Page d={d} h1={h1} annoncer={annoncer} />
      )}
    </div>
  );
}

type Donnees = NonNullable<ReturnType<typeof useDossier>["data"]>;

function Glyphe({ dossier, petit = false }: { dossier: DossierLigne; petit?: boolean }) {
  return (
    <span
      aria-hidden="true"
      className={`flex flex-none items-center justify-center text-white ${petit ? "size-6 rounded-md text-sm" : "size-12 rounded-xl text-2xl"}`}
      style={{ background: dossier.color }}
    >
      {dossier.icon ?? "▤"}
    </span>
  );
}

function Page({ d, h1, annoncer }: { d: Donnees; h1: React.RefObject<HTMLHeadingElement | null>; annoncer: (t: string) => void }) {
  const [mode, setMode] = useState<"lecture" | "renommer" | "supprimer">("lecture");
  const declencheurRenommer = useRef<HTMLButtonElement>(null);
  const declencheurSupprimer = useRef<HTMLButtonElement>(null);
  const supprimer = useSupprimerDossier(d.dossier.id, d.hub.id);
  const navigate = useNavigate();
  const epingler = useEpingler();
  const [alerte, setAlerte] = useState<string | null>(null);
  const [nAlerte, setNAlerte] = useState(0);
  const rendre = useRef<"renommer" | "supprimer" | null>(null);

  // Après « Annuler » ou un enregistrement, le focus retourne au bouton qui a ouvert le geste.
  useEffect(() => {
    if (mode !== "lecture" || !rendre.current) return;
    (rendre.current === "renommer" ? declencheurRenommer : declencheurSupprimer).current?.focus();
    rendre.current = null;
  }, [mode]);

  const fermer = (quoi: "renommer" | "supprimer") => {
    rendre.current = quoi;
    setMode("lecture");
  };

  const basculerEpingle = (p: Projet) => {
    if (epingler.isPending) return;
    epingler.mutate(
      { id: p.id, hubId: p.hub_id, epingle: !p.starred },
      {
        onSuccess: () => annoncer(p.starred ? `${p.name} désépinglé.` : `${p.name} épinglé.`),
        onError: () => annoncer(`Impossible de modifier l'épingle de ${p.name}.`),
      },
    );
  };

  const confirmerSuppression = () => {
    if (supprimer.isPending) return;
    setAlerte(null);
    supprimer.mutate(undefined, {
      onSuccess: () => navigate("/projects", { state: { annonce: `Dossier « ${d.dossier.name} » supprimé. Ses projets ont été déclassés.` } }),
      onError: () => {
        setAlerte("Le dossier n'a pas pu être supprimé. Réessaie.");
        setNAlerte((n) => n + 1);
        fermer("supprimer");
      },
    });
  };

  return (
    <>
      <header className="flex flex-wrap items-end justify-between gap-4 border-b border-encre/10 pb-6">
        <div className="flex items-center gap-3.5">
          <Glyphe dossier={d.dossier} />
          <div className="min-w-0">
            <h1 ref={h1} tabIndex={-1} className="m-0 break-words text-[clamp(1.6rem,5vw,2.1rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">
              {d.dossier.name}
            </h1>
            <p className="m-0 mt-1 text-sm text-texte-discret">
              {nombreDeProjets(d.projets.length)} · {d.hub.name}
            </p>
          </div>
        </div>
        {mode === "lecture" && (
          <div className="flex flex-wrap items-center gap-2.5">
            <button
              ref={declencheurRenommer}
              type="button"
              aria-expanded={false}
              onClick={() => setMode("renommer")}
              className={`${bouton} border border-encre/20 bg-white text-encre`}
            >
              Renommer
            </button>
            <button
              ref={declencheurSupprimer}
              type="button"
              onClick={() => setMode("supprimer")}
              className={`${bouton} border border-alerte/30 bg-white text-alerte`}
            >
              Supprimer
            </button>
          </div>
        )}
      </header>

      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-alerte">
          {alerte}
        </p>
      )}

      {mode === "renommer" && <Renommer d={d} onFini={(texte) => (annoncer(texte), fermer("renommer"))} onAnnuler={() => fermer("renommer")} />}
      {mode === "supprimer" && (
        <ConfirmationEnLigne
          texte="Supprimer ce dossier ? Ses projets ne seront pas supprimés, juste déclassés."
          libelle="Supprimer le dossier"
          danger
          envoi={supprimer.isPending}
          onConfirmer={confirmerSuppression}
          onAnnuler={() => fermer("supprimer")}
          testId="dossier-confirmer-suppression"
        />
      )}

      <div className="flex flex-col items-start gap-10 lg:flex-row">
        <div className="min-w-0 flex-1">
          {d.projets.length > 0 ? (
            <Grille
              projets={d.projets}
              nomDuHub={() => null}
              vue="tous"
              basculerEpingle={basculerEpingle}
              occupe={epingler.isPending}
            />
          ) : (
            <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce">Dossier vide.</p>
          )}
          {d.archives_total > 0 && (
            <p className="mt-8">
              <Link
                to={`/projects/archives?dossier=${d.dossier.id}&hub=${d.hub.id}`}
                data-testid="folder-archived-link"
                className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}
              >
                {d.archives_total > 1 ? `Voir les projets archivés (${d.archives_total})` : "Voir le projet archivé (1)"}
              </Link>
            </p>
          )}
        </div>
        <aside aria-labelledby="dossier-activite" className="w-full flex-none lg:w-[330px]">
          <h2 id="dossier-activite" className="m-0 mb-3.5 text-xs font-bold uppercase tracking-[0.12em] text-texte-discret">
            Activité du dossier
          </h2>
          <Activite lignes={d.activite} />
        </aside>
      </div>
    </>
  );
}

function Renommer({ d, onFini, onAnnuler }: { d: Donnees; onFini: (annonce: string) => void; onAnnuler: () => void }) {
  const ids = useId();
  const modifier = useModifierDossier(d.dossier.id, d.hub.id);
  const [nom, setNom] = useState(d.dossier.name);
  const [couleur, setCouleur] = useState(d.dossier.color);
  const [icone, setIcone] = useState(d.dossier.icon ?? "");
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const champNom = useRef<HTMLInputElement>(null);
  useEffect(() => champNom.current?.focus(), []);

  const echouer = (texte: string) => {
    setErreur(texte);
    setNErreur((n) => n + 1);
    champNom.current?.focus();
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (modifier.isPending) return;
    const intitule = nom.trim();
    if (!intitule) return echouer("Donne un nom au dossier.");
    setErreur(null);
    modifier.mutate(
      { name: intitule, color: couleur, icon: icone.trim() },
      {
        onSuccess: () => onFini("Dossier mis à jour."),
        onError: (e) => echouer(e instanceof ApiError && e.status === 422 ? "Le dossier n'a pas pu être enregistré : vérifie le nom et l'icône." : "Le dossier n'a pas pu être enregistré. Réessaie."),
      },
    );
  };

  return (
    <form
      noValidate
      aria-label="Renommer le dossier"
      onSubmit={envoyer}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onAnnuler();
        }
      }}
      className="flex max-w-xl flex-col gap-4 rounded-2xl border border-encre/10 bg-white p-4 shadow-sm"
    >
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className={etiquette}>
          Nom du dossier
        </label>
        <input
          ref={champNom}
          id={`${ids}-nom`}
          type="text"
          value={nom}
          maxLength={200}
          autoComplete="off"
          aria-invalid={erreur ? true : undefined}
          aria-describedby={erreur ? `${ids}-erreur` : undefined}
          onChange={(e) => setNom(e.target.value)}
          className={champ}
        />
        {erreur && (
          <p key={nErreur} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {erreur}
          </p>
        )}
      </div>
      <div className="flex flex-wrap items-end gap-4">
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-couleur`} className={etiquette}>
            Couleur
          </label>
          <input id={`${ids}-couleur`} type="color" value={couleur} onChange={(e) => setCouleur(e.target.value)} className={`h-11 w-16 cursor-pointer rounded-lg border border-filet-champ bg-white p-1 ${focus}`} />
        </div>
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-icone`} className={etiquette}>
            Icône du dossier (emoji)
          </label>
          <input
            id={`${ids}-icone`}
            type="text"
            value={icone}
            maxLength={8}
            placeholder="🌱"
            autoComplete="off"
            onChange={(e) => setIcone(e.target.value)}
            className={`${champ} w-24 text-center`}
          />
        </div>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={modifier.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {modifier.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onAnnuler} className={`${bouton} border border-encre/14 bg-white text-encre-douce`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function Activite({ lignes }: { lignes: ActiviteDuDossier[] }) {
  if (lignes.length === 0) {
    return <p className="m-0 rounded-2xl border border-encre/7 bg-fond-vide/60 px-4 py-8 text-center text-texte-discret">Rien de récent pour l'instant.</p>;
  }
  const jours: { jour: string; lignes: ActiviteDuDossier[] }[] = [];
  for (const l of lignes) {
    const jour = jourDe(l.le);
    const dernier = jours[jours.length - 1];
    if (dernier && dernier.jour === jour) dernier.lignes.push(l);
    else jours.push({ jour, lignes: [l] });
  }
  return (
    <div className="flex flex-col gap-2 rounded-2xl border border-encre/7 bg-fond-vide/60 px-3.5 pb-3.5 pt-1.5" data-testid="folder-activity">
      {jours.map((j) => (
        <section key={j.jour} aria-label={jourLong(j.lignes[0]!.le)}>
          <h3 className="m-0 px-1 pb-1 pt-3.5 text-xs font-bold uppercase tracking-[0.08em] text-texte-discret">{jourLong(j.lignes[0]!.le)}</h3>
          <ul className="m-0 flex list-none flex-col p-0">
            {j.lignes.map((l) => (
              <li key={l.id}>
                <Ligne l={l} />
              </li>
            ))}
          </ul>
        </section>
      ))}
    </div>
  );
}

function Ligne({ l }: { l: ActiviteDuDossier }) {
  const contenu = (
    <>
      <Avatar name={l.acteur ?? "?"} size={28} />
      <span className="min-w-0 flex-1">
        <span className="block text-xs leading-snug text-encre-douce">
          <span className="font-bold">{l.acteur ?? "Quelqu'un"}</span> {l.texte}
        </span>
        <span className="mt-0.5 flex items-center gap-1.5 text-xs text-texte-discret">
          <span className="min-w-0 truncate">{l.contexte}</span>
          <span className="ml-auto flex-none">{ilYa(l.le)}</span>
        </span>
      </span>
    </>
  );
  const classe = `flex min-h-11 gap-3 rounded-lg px-1.5 py-2 no-underline hover:bg-white ${focus}`;
  if (!l.lien) return <div className={classe}>{contenu}</div>;
  return "app" in l.lien ? (
    <Link to={l.lien.app} className={classe}>
      {contenu}
    </Link>
  ) : (
    <a href={l.lien.v1} className={classe}>
      {contenu}
    </a>
  );
}
