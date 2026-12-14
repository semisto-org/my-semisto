import { useEffect, useRef, useState, type FormEvent } from "react";
import { useNavigate } from "react-router";
import {
  useArchiverModele,
  useCreerModele,
  useDupliquerModele,
  useJeterModele,
  useProjetDepuisModele,
  useReglagesModeles,
  useRenommerModele,
  useRestaurerModele,
  type ModeleProjet,
} from "../../api/hubReglages";
import { Lien } from "../academy/CadreAcademy";
import { bouton, CadreReglages, carte, champ, etiquette, focus, lienDiscret, raison, useAdminDuHub, useFocusApres, useRefus } from "./CadreReglages";

// Les Modèles de projet, d'après les écrans v1 `/hub_settings/templates` et
// `/hub_settings/templates/archived` : la grille des modèles actifs (filtrable),
// un projet lancé depuis l'un d'eux, renommer, dupliquer, archiver, mettre à la
// corbeille (restaurable depuis la corbeille du hub) ; en bas, les archivés, qui
// se restaurent. Admins du hub.

const sansAccents = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

export function Modeles() {
  const admin = useAdminDuHub();
  const requete = useReglagesModeles(admin === true);
  const [annonce, setAnnonce] = useState("");
  const [filtre, setFiltre] = useState("");

  return (
    <CadreReglages titre="Modèles de projet" ecran="modeles" admin={admin} requete={requete}>
      {(d) => {
        const q = sansAccents(filtre.trim());
        const modeles = q ? d.modeles.filter((m) => sansAccents(m.nom).includes(q)) : d.modeles;
        return (
          <>
            <p role="status" className="m-0 font-bold text-encre empty:sr-only">
              {annonce}
            </p>
            <p className="m-0 text-sm text-texte-discret">Crée des modèles réutilisables et lance de nouveaux projets à partir d'eux.</p>
            <NouveauModele annoncer={setAnnonce} />
            <section aria-labelledby="modeles-liste" className="flex flex-col gap-3">
              <h2 id="modeles-liste" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
                Modèles actifs <span className="font-normal text-texte-discret">({d.modeles.length})</span>
              </h2>
              <div className="flex max-w-md flex-col gap-1">
                <label htmlFor="modeles-filtre" className={etiquette}>
                  Filtrer les modèles
                </label>
                <input id="modeles-filtre" type="search" value={filtre} onChange={(e) => setFiltre(e.target.value)} className={champ} />
              </div>
              {d.modeles.length === 0 ? (
                <p className={`${carte} m-0 px-4 py-3 text-sm text-texte-discret`}>Aucun modèle pour l'instant. Crée le premier.</p>
              ) : modeles.length === 0 ? (
                <p role="status" className="m-0 text-sm text-texte-discret">
                  Aucun modèle ne correspond au filtre.
                </p>
              ) : (
                <ul className="m-0 grid list-none gap-4 p-0 [grid-template-columns:repeat(auto-fill,minmax(min(100%,300px),1fr))]">
                  {modeles.map((m, i) => (
                    <CarteModele key={m.id} modele={m} voisin={modeles[i + 1] ?? modeles[i - 1]} annoncer={setAnnonce} />
                  ))}
                </ul>
              )}
            </section>
            <Archives archives={d.archives} annoncer={setAnnonce} />
          </>
        );
      }}
    </CadreReglages>
  );
}

function NouveauModele({ annoncer }: { annoncer: (t: string) => void }) {
  const creer = useCreerModele();
  const [nom, setNom] = useState("");
  const refus = useRefus("modele-nouveau-erreur");

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    const n = nom.trim();
    if (!n) {
      refus.poser("Nom du modèle : à remplir.", "modele-nouveau-nom");
      return;
    }
    refus.poser(null);
    annoncer("");
    creer.mutateAsync(n).then(
      (r) => {
        setNom("");
        annoncer(`Modèle « ${n} » créé.`);
        requestAnimationFrame(() => document.getElementById(`modele-${r.template.id}-titre`)?.focus());
      },
      (x) => refus.poser(`Pas créé : ${raison(x, "réessaie.")}`),
    );
  };

  return (
    <section aria-labelledby="modele-nouveau" className={`${carte} p-4 sm:p-5`}>
      <h2 id="modele-nouveau" className="m-0 mb-3 text-lg font-bold text-encre">
        Nouveau modèle
      </h2>
      <form onSubmit={envoyer} noValidate aria-labelledby="modele-nouveau" className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
          <label htmlFor="modele-nouveau-nom" className={etiquette}>
            Nom du modèle
          </label>
          <input
            id="modele-nouveau-nom"
            value={nom}
            aria-required="true"
            onChange={(e) => {
              setNom(e.target.value);
              if (refus.fautif("modele-nouveau-nom")) refus.poser(null);
            }}
            {...refus.marque("modele-nouveau-nom")}
            className={champ}
          />
        </div>
        <button type="submit" aria-disabled={creer.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {creer.isPending ? "Création…" : "Créer le modèle"}
        </button>
        {refus.message}
      </form>
    </section>
  );
}

function CarteModele({ modele, voisin, annoncer }: { modele: ModeleProjet; voisin?: ModeleProjet; annoncer: (t: string) => void }) {
  const renommer = useRenommerModele();
  const dupliquer = useDupliquerModele();
  const archiver = useArchiverModele();
  const jeter = useJeterModele();
  const lancer = useProjetDepuisModele();
  const naviguer = useNavigate();
  const [mode, setMode] = useState<"lecture" | "renommer" | "archiver" | "jeter">("lecture");
  const [nom, setNom] = useState(modele.nom);
  const [nomProjet, setNomProjet] = useState("");
  const question = useRef<HTMLParagraphElement>(null);
  const idT = `modele-${modele.id}-titre`;
  const idNom = `modele-${modele.id}-nom`;
  const refus = useRefus(`modele-${modele.id}-erreur`);
  useEffect(() => {
    if (mode === "renommer") document.getElementById(idNom)?.focus();
    if (mode === "archiver" || mode === "jeter") question.current?.focus();
  }, [mode, idNom]);

  const rendreFocus = useFocusApres();
  const retour = (quoi: string) => rendreFocus(`modele-${modele.id}-${quoi}`);
  const apresDepart = () =>
    requestAnimationFrame(() => ((voisin && document.getElementById(`modele-${voisin.id}-titre`)) ?? document.getElementById("modeles-liste"))?.focus());

  const envoyerNom = (e: FormEvent) => {
    e.preventDefault();
    if (renommer.isPending) return;
    const n = nom.trim();
    if (!n) {
      refus.poser("Nom du modèle : à remplir.", idNom);
      return;
    }
    refus.poser(null);
    annoncer("");
    renommer.mutate(
      { id: modele.id, name: n },
      {
        onSuccess: () => {
          setMode("lecture");
          annoncer(`Modèle renommé en « ${n} ».`);
          retour("renommer");
        },
        onError: (x) => refus.poser(`Pas renommé : ${raison(x, "réessaie.")}`),
      },
    );
  };

  const lancerDuplication = () => {
    if (dupliquer.isPending) return;
    refus.poser(null);
    annoncer("");
    dupliquer.mutateAsync(modele.id).then(
      (r) => {
        annoncer(`Modèle « ${modele.nom} » dupliqué.`);
        requestAnimationFrame(() => document.getElementById(`modele-${r.template.id}-titre`)?.focus());
      },
      (x) => refus.poser(`Pas dupliqué : ${raison(x, "réessaie.")}`),
    );
  };

  const confirmerDepart = () => {
    const geste = mode === "archiver" ? archiver : jeter;
    if (geste.isPending) return;
    refus.poser(null);
    annoncer("");
    const archive = mode === "archiver";
    geste.mutateAsync(modele.id).then(
      () => {
        annoncer(archive ? `Modèle « ${modele.nom} » archivé.` : `Modèle « ${modele.nom} » mis à la corbeille. Il se restaure depuis la corbeille du hub.`);
        apresDepart();
      },
      (x) => {
        setMode("lecture");
        refus.poser(`${archive ? "Pas archivé" : "Pas mis à la corbeille"} : ${raison(x, "réessaie.")}`);
      },
    );
  };

  const creerProjet = (e: FormEvent) => {
    e.preventDefault();
    if (lancer.isPending) return;
    refus.poser(null);
    annoncer("");
    lancer.mutate(
      { template_id: modele.id, name: nomProjet.trim() },
      {
        onSuccess: (r) => naviguer(`/projets/${r.project.id}`),
        onError: (x) => refus.poser(`Projet pas créé : ${raison(x, "réessaie.")}`),
      },
    );
  };

  return (
    <li className={`${carte} flex flex-col gap-3 p-4`} aria-labelledby={idT}>
      <div className="flex flex-col gap-1">
        <h3 id={idT} tabIndex={-1} className="m-0 break-words text-lg font-bold focus:outline-none">
          <Lien url={modele.page} className={`inline-flex min-h-11 min-w-11 items-center text-encre underline ${focus}`}>
            {modele.nom}
          </Lien>
        </h3>
        {modele.outils.length > 0 && <p className="m-0 text-sm text-texte-discret">Outils : {modele.outils.join(", ")}</p>}
      </div>

      {mode === "renommer" ? (
        <form onSubmit={envoyerNom} noValidate aria-label={`Renommer ${modele.nom}`} className="flex flex-wrap items-end gap-2">
          <div className="flex min-w-0 flex-1 basis-40 flex-col gap-1">
            <label htmlFor={idNom} className={etiquette}>
              Nouveau nom
            </label>
            <input
              id={idNom}
              value={nom}
              onChange={(e) => {
                setNom(e.target.value);
                if (refus.fautif(idNom)) refus.poser(null);
              }}
              {...refus.marque(idNom)}
              className={champ}
            />
          </div>
          <button type="submit" aria-disabled={renommer.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            Enregistrer
          </button>
          <button
            type="button"
            onClick={() => {
              refus.poser(null);
              setNom(modele.nom);
              setMode("lecture");
              retour("renommer");
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
        </form>
      ) : (
        <div className="flex flex-wrap items-center gap-1">
          <button id={`modele-${modele.id}-renommer`} type="button" onClick={() => setMode("renommer")} aria-label={`Renommer ${modele.nom}`} className={`${bouton} px-3 text-prune hover:bg-survol-liste`}>
            Renommer
          </button>
          <button
            type="button"
            onClick={lancerDuplication}
            aria-disabled={dupliquer.isPending || undefined}
            aria-label={`Dupliquer ${modele.nom}`}
            className={`${bouton} px-3 text-prune hover:bg-survol-liste aria-disabled:opacity-60`}
          >
            {dupliquer.isPending ? "Duplication…" : "Dupliquer"}
          </button>
          {mode === "lecture" && (
            <>
              <button id={`modele-${modele.id}-archiver`} type="button" onClick={() => setMode("archiver")} aria-label={`Archiver ${modele.nom}`} className={`${bouton} px-3 text-encre-douce hover:bg-survol-liste`}>
                Archiver
              </button>
              <button
                id={`modele-${modele.id}-jeter`}
                type="button"
                onClick={() => setMode("jeter")}
                aria-label={`Mettre ${modele.nom} à la corbeille`}
                className={`${bouton} px-3 text-ton-erreur hover:bg-tuile-rose`}
              >
                Mettre à la corbeille
              </button>
            </>
          )}
        </div>
      )}

      {(mode === "archiver" || mode === "jeter") && (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-fond-vide p-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            {mode === "archiver"
              ? "Archiver ce modèle ? Il sortira de la liste et de « Créer depuis un modèle »."
              : "Mettre ce modèle à la corbeille ? Il se restaure depuis la corbeille du hub."}
          </p>
          <button
            type="button"
            onClick={confirmerDepart}
            aria-disabled={archiver.isPending || jeter.isPending || undefined}
            className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}
          >
            {mode === "archiver" ? "Archiver le modèle" : "Mettre à la corbeille"}
          </button>
          <button
            type="button"
            onClick={() => {
              const quoi = mode;
              setMode("lecture");
              retour(quoi);
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
        </div>
      )}

      <form onSubmit={creerProjet} noValidate aria-label={`Lancer un projet depuis ${modele.nom}`} className="mt-auto flex flex-wrap items-end gap-2 border-t border-encre/10 pt-3">
        <div className="flex min-w-0 flex-1 basis-40 flex-col gap-1">
          <label htmlFor={`modele-${modele.id}-projet`} className={etiquette}>
            Nom du nouveau projet
          </label>
          <input
            id={`modele-${modele.id}-projet`}
            value={nomProjet}
            onChange={(e) => setNomProjet(e.target.value)}
            placeholder={`${modele.nom} (copie)`}
            className={champ}
          />
        </div>
        <button type="submit" aria-disabled={lancer.isPending || undefined} className={`${bouton} border border-encre/10 text-prune hover:bg-survol-liste aria-disabled:opacity-60`}>
          {lancer.isPending ? "Création…" : "Lancer le projet"}
        </button>
      </form>
      {refus.message}
    </li>
  );
}

function Archives({ archives, annoncer }: { archives: ModeleProjet[]; annoncer: (t: string) => void }) {
  return (
    <section aria-labelledby="modeles-archives" className="flex flex-col gap-3">
      <div className="flex flex-col gap-1">
        <h2 id="modeles-archives" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
          Modèles archivés <span className="font-normal text-texte-discret">({archives.length})</span>
        </h2>
        <p className="m-0 text-sm text-texte-discret">Les modèles archivés n'apparaissent plus dans la liste ni dans « Créer depuis un modèle ».</p>
      </div>
      {archives.length === 0 ? (
        <p className={`${carte} m-0 px-4 py-3 text-sm text-texte-discret`}>Aucun modèle archivé.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {archives.map((m, i) => (
            <LigneArchive key={m.id} modele={m} voisin={archives[i + 1] ?? archives[i - 1]} annoncer={annoncer} />
          ))}
        </ul>
      )}
    </section>
  );
}

function LigneArchive({ modele, voisin, annoncer }: { modele: ModeleProjet; voisin?: ModeleProjet; annoncer: (t: string) => void }) {
  const restaurer = useRestaurerModele();
  const refus = useRefus(`archive-${modele.id}-erreur`);
  const lancer = () => {
    if (restaurer.isPending) return;
    refus.poser(null);
    annoncer("");
    restaurer.mutateAsync(modele.id).then(
      () => {
        annoncer(`Modèle « ${modele.nom} » restauré.`);
        requestAnimationFrame(() =>
          (document.getElementById(`modele-${modele.id}-titre`) ?? (voisin && document.getElementById(`archive-${voisin.id}-restaurer`)) ?? document.getElementById("modeles-archives"))?.focus(),
        );
      },
      (x) => refus.poser(`Pas restauré : ${raison(x, "réessaie.")}`),
    );
  };
  return (
    <li className={`${carte} flex flex-col gap-2 px-4 py-2`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span className="min-w-0 break-words text-encre">{modele.nom}</span>
        <button
          id={`archive-${modele.id}-restaurer`}
          type="button"
          onClick={lancer}
          aria-disabled={restaurer.isPending || undefined}
          aria-label={`Restaurer ${modele.nom}`}
          className={`${bouton} border border-encre/10 px-3 text-sm text-encre hover:bg-survol-liste aria-disabled:opacity-60`}
        >
          {restaurer.isPending ? "Envoi…" : "Restaurer"}
        </button>
      </div>
      {refus.message}
    </li>
  );
}
