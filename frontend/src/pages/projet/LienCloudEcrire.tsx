import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useAjouterLienCloud, useComposeurLienCloud, type ComposeurLienCloud, type Service } from "../../api/projectCloudLink";
import { lienDuDossier } from "../../api/projectDocument";
import { type EditeurHandle } from "../messagerie/EditeurRiche";
import { corpsVide } from "../messagerie/riche";
import { useFocusApres } from "../hub/CadreReglages";
import {
  aide,
  bouton,
  carte,
  champ,
  Chargement,
  ChoixNotification,
  Corps,
  Entete,
  etiquette,
  Introuvable,
  lienDiscret,
  useAlerte,
  type ModeNotification,
} from "./ecriture";

// « Lien cloud » d'un dossier, d'après la v1 (cloud_links/new, ISC-157, #817) :
// l'adresse, le titre (l'adresse par défaut), le service (déduit de l'adresse
// si on ne le choisit pas), les notes, et « En publiant, prévenir… ». Les champs
// sont partagés avec « Modifier ce lien » (LienCloud.tsx), comme en v1.

export const ADRESSE_MANQUANTE = "Donne l'adresse du lien.";
export const ADRESSE_INVALIDE = "Cette adresse n'est pas une adresse web : elle commence par https://";

// Le refus du serveur : celui de l'adresse va au champ, le reste à l'alerte.
export const refusLien = (e: unknown, defaut: string): { champ?: string; alerte?: string } => {
  if (!(e instanceof ApiError)) return { alerte: defaut };
  switch (e.code) {
    case "url_required":
      return { champ: ADRESSE_MANQUANTE };
    case "url_invalid":
      return { champ: ADRESSE_INVALIDE };
    case "read_only_project":
      return { alerte: "Tu lis ce projet sans pouvoir y écrire." };
    case "notes_not_editable":
      return { alerte: "Les notes de ce lien portent un contenu que cet éditeur ne sait pas garder : modifie-les dans l'ancienne version." };
    case "invalid_signed_id":
    case "upload_incomplete":
      return { alerte: "Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau." };
    default:
      return { alerte: defaut };
  }
};

export type ValeursLien = { url: string; title: string; service: string };

export function ChampsDuLien({
  ids,
  valeurs,
  changer,
  erreurAdresse,
  cle,
  occupe,
  champAdresse,
  services,
  notes,
  televerser,
  lienV1,
}: {
  ids: string;
  valeurs: ValeursLien;
  changer: (v: Partial<ValeursLien>) => void;
  erreurAdresse?: string;
  cle: number;
  occupe: boolean;
  champAdresse: React.RefObject<HTMLInputElement | null>;
  services: Service[];
  notes: { editeur: React.RefObject<EditeurHandle | null>; initial: string } | null;
  // Les fichiers joints aux notes (à la modification) : voir EditeurRiche.
  televerser?: (fichier: File) => Promise<string>;
  // La modification dans l'ancienne version, pour des notes que cet éditeur ne garde pas.
  lienV1?: string;
}) {
  return (
    <>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-url`} className={etiquette}>
          Adresse du lien
        </label>
        <input
          ref={champAdresse}
          id={`${ids}-url`}
          type="url"
          inputMode="url"
          autoComplete="url"
          placeholder="https://…"
          value={valeurs.url}
          onChange={(e) => changer({ url: e.target.value })}
          readOnly={occupe}
          aria-invalid={erreurAdresse ? true : undefined}
          aria-describedby={erreurAdresse ? `${ids}-url-erreur` : undefined}
          className={champ}
        />
        {erreurAdresse && (
          <p key={cle} id={`${ids}-url-erreur`} role="alert" className="m-0 text-sm font-bold text-red-700">
            {erreurAdresse}
          </p>
        )}
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-titre`} className={etiquette}>
          Titre <span className="font-normal text-loam-600">(facultatif : l'adresse sinon)</span>
        </label>
        <input id={`${ids}-titre`} type="text" value={valeurs.title} onChange={(e) => changer({ title: e.target.value })} readOnly={occupe} className={champ} />
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-service`} className={etiquette}>
          Service
        </label>
        <select
          id={`${ids}-service`}
          value={valeurs.service}
          onChange={(e) => {
            if (!occupe) changer({ service: e.target.value });
          }}
          aria-disabled={occupe || undefined}
          aria-describedby={`${ids}-service-aide`}
          className={champ}
        >
          <option value="">Déduit de l'adresse</option>
          {services.map((s) => (
            <option key={s.cle} value={s.cle}>
              {s.libelle}
            </option>
          ))}
        </select>
        <p id={`${ids}-service-aide`} className={aide}>
          Laissé vide, le service se déduit de l'adresse (Drive, Dropbox, Notion, Figma…).
        </p>
      </div>
      {notes ? (
        <Corps ids={ids} editeur={notes.editeur} initial={notes.initial} libelle="Notes" televerser={televerser} />
      ) : (
        <p className="m-0 rounded-xl border border-loam-200 bg-loam-50 px-4 py-3 text-sm text-loam-700">
          Les notes de ce lien portent un contenu que cet éditeur ne sait pas garder : elles se modifient dans l'ancienne version, pour ne pas le perdre.
          {lienV1 && (
            <>
              {" "}
              <a href={lienV1} className={`font-bold text-brand-700 underline ${focus}`}>
                Modifier les notes dans l'ancienne version
              </a>
            </>
          )}
        </p>
      )}
    </>
  );
}

// Les notes à envoyer : un éditeur vide part vide.
export const notesDe = (editeur: React.RefObject<EditeurHandle | null>, initial: string) => {
  const html = editeur.current?.html() ?? initial;
  return corpsVide(html) ? "" : html;
};

export function NouveauLienCloud() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const [params] = useSearchParams();
  const requete = useComposeurLienCloud(projetId, params.get("dossier"));
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const c = requete.data;
  const retour = c ? lienDuDossier(projetId, c.vault.id) : `/projets/${projetId}/documents`;
  const refus = requete.error instanceof ApiError ? requete.error : null;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {!valide || (!c && refus && [403, 404].includes(refus.status)) ? (
        <Introuvable
          h1={h1}
          lien={valide ? `/projets/${projetId}/documents` : "/projets"}
          lienLibelle={valide ? "Voir les documents du projet" : "Voir les projets"}
          texte={
            refus?.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas y ajouter de lien."
              : "Ce dossier est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : c ? (
        <>
          <Entete retour={retour} retourLibelle={c.vault.title} projet={c.project.name} titre="Lien cloud" h1={h1} />
          <Formulaire projetId={projetId} retour={retour} composeur={c} />
        </>
      ) : (
        <>
          <Entete retour={retour} retourLibelle="Documents" titre="Lien cloud" h1={h1} />
          <Chargement texte="Chargement du dossier…" erreur={requete.isError} reessayer={() => void requete.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function Formulaire({ projetId, retour, composeur }: { projetId: number; retour: string; composeur: ComposeurLienCloud }) {
  const ids = useId();
  const navigate = useNavigate();
  const ajouter = useAjouterLienCloud(projetId);
  const champAdresse = useRef<HTMLInputElement>(null);
  const editeur = useRef<EditeurHandle>(null);
  const [valeurs, setValeurs] = useState<ValeursLien>({ url: "", title: "", service: "" });
  const [mode, setMode] = useState<ModeNotification>("subscribers");
  const [choisis, setChoisis] = useState<number[]>([]);
  const [erreur, setErreur] = useState<string | undefined>();
  const [nErreur, setNErreur] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const rendreFocus = useFocusApres();
  const occupe = ajouter.isPending;

  const refuserAdresse = (t: string) => {
    setErreur(t);
    setNErreur((n) => n + 1);
    rendreFocus(() => champAdresse.current);
  };

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    setAlerte(null);
    if (!valeurs.url.trim()) return refuserAdresse(ADRESSE_MANQUANTE);
    setErreur(undefined);
    ajouter.mutate(
      {
        vaultId: composeur.vault.id,
        url: valeurs.url.trim(),
        title: valeurs.title.trim(),
        service: valeurs.service,
        notes: notesDe(editeur, ""),
        notify: mode,
        notifyUserIds: choisis,
      },
      {
        onSuccess: () => navigate(retour, { state: { annonce: "Lien cloud ajouté." } }),
        onError: (err) => {
          const r = refusLien(err, "Le lien n'a pas pu être ajouté. Ta saisie est gardée.");
          if (r.champ) refuserAdresse(r.champ);
          else setAlerte(r.alerte ?? null);
        },
      },
    );
  };

  return (
    <form noValidate onSubmit={envoyer} className={`${carte} flex flex-col gap-5`}>
      <ChampsDuLien
        ids={ids}
        valeurs={valeurs}
        changer={(v) => setValeurs((x) => ({ ...x, ...v }))}
        erreurAdresse={erreur}
        cle={nErreur}
        occupe={occupe}
        champAdresse={champAdresse}
        services={composeur.services}
        notes={{ editeur, initial: "" }}
      />
      <ChoixNotification
        ids={ids}
        abonnes={composeur.subscribers}
        personnes={composeur.people}
        mode={mode}
        setMode={setMode}
        choisis={choisis}
        setChoisis={setChoisis}
      />
      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            {occupe ? "Ajout…" : "Ajouter le lien"}
          </button>
          <Link to={retour} className={lienDiscret}>
            Annuler
          </Link>
        </div>
        {alerte && (
          <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-red-700">
            {alerte}
          </p>
        )}
      </div>
    </form>
  );
}
