import { useEffect, useRef, useState } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import type { GestePrix } from "../../api/academyPrix";
import { useCoutsType, useEnregistrerCouts, type CoutsDuType } from "../../api/academyTypeCouts";
import { useMe } from "../../api/me";
import { AccesReserve, Ariane, ErreurChargement, focus, Introuvable, Lien } from "./Entete";
import { messageEchec } from "./Prix";
import { BlocCalcul } from "./PrixCalcul";
import type { Agir, Echo } from "./PrixCommun";

// Le modèle de coûts d'un type d'activité, d'après le calculateur de l'écran v1
// `/academio/types/:id/edit` : les coûts habituels d'une session du type, qui
// pré-remplissent le calcul du prix de chaque nouvelle session (elle s'ajuste
// ensuite). C'est le calculateur d'une session, sans prix à appliquer : un seul
// bouton enregistre tout le modèle (PATCH /academio/types/:id/cost_model).

const lien = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
const CLE = "calcul";

export function TypeCouts() {
  const { id: brut } = useParams();
  const id = Number(brut);
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const couts = useCoutsType(id, lentille === true && Number.isInteger(id));

  const refuse = lentille === false || (couts.error instanceof ApiError && couts.error.status === 403);
  const absent = !Number.isInteger(id) || (couts.error instanceof ApiError && couts.error.status === 404);

  return (
    <div className="flex max-w-[1280px] flex-col gap-6 pb-10">
      <Ariane
        miettes={[
          { libelle: "Academy", vers: "/academy" },
          { libelle: "Types d'activité", vers: "/academy/types" },
          { libelle: couts.data?.type.nom ?? "Type d'activité", vers: Number.isInteger(id) ? `/academy/types/${id}` : undefined },
          { libelle: "Modèle de coûts" },
        ]}
      />
      {refuse ? (
        <AccesReserve />
      ) : absent ? (
        <Introuvable retour="/academy/types" />
      ) : couts.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du modèle de coûts…
        </p>
      ) : couts.isError ? (
        <ErreurChargement quoi="le modèle de coûts" reessayer={() => void couts.refetch()} />
      ) : (
        <Contenu id={id} couts={couts.data} />
      )}
    </div>
  );
}

function Contenu({ id, couts }: { id: number; couts: CoutsDuType }) {
  const t = couts.type;
  const ecrire = useEnregistrerCouts(id);
  const titre = useRef<HTMLHeadingElement>(null);
  const [erreur, setErreur] = useState<Echo>(null);
  const [fait, setFait] = useState<Echo>(null);
  const minuteur = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(minuteur.current), []);

  // Vidée puis reposée : la même phrase deux fois de suite s'annonce encore.
  const confirmer = (message: string) => {
    setFait(null);
    clearTimeout(minuteur.current);
    minuteur.current = setTimeout(() => setFait({ cle: CLE, message }), 50);
  };

  // Seul geste : « calcul » (enregistrer le modèle). Le calculateur le demande
  // comme pour une session ; ici il part vers le modèle du type.
  const agir: Agir = (g: GestePrix, succes, _cle, retour) => {
    if (ecrire.isPending || g.geste !== "calcul") return;
    setErreur(null);
    ecrire.mutate(g.champs, {
      onSuccess: (reponse) => {
        confirmer(typeof succes === "string" ? succes : succes(reponse));
      },
      onError: (e) => {
        setFait(null);
        setErreur({ cle: CLE, message: messageEchec(e) });
        const actif = document.activeElement;
        if (!actif || actif === document.body || !actif.isConnected) document.getElementById(retour)?.focus();
      },
    });
  };
  const echos = (cle: string) => ({ refus: erreur?.cle === cle ? erreur.message : null, ok: fait?.cle === cle ? fait.message : "" });

  return (
    <>
      <header className="flex min-w-0 flex-col gap-1">
        <h1 ref={titre} tabIndex={-1} className="m-0 break-words text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight text-encre focus:outline-none">
          Modèle de coûts
        </h1>
        <p className="m-0 max-w-2xl text-encre-douce">
          Les coûts habituels d'une session de « <span className="font-bold">{t.nom}</span> ». Chaque nouvelle session part de ce modèle dans son calcul du prix, puis s'ajuste.
        </p>
      </header>
      <ul aria-label="Autour du modèle de coûts" className="m-0 -mt-3 flex list-none flex-wrap gap-x-5 p-0 text-sm">
        <li>
          <Lien url={couts.liens.fiche} className={lien}>
            Fiche du type d'activités
          </Lien>
        </li>
        <li>
          <Lien url={couts.liens.activite} className={lien}>
            Voir les sessions de ce type d'activités
          </Lien>
        </li>
      </ul>
      <BlocCalcul modele page={{ calcul: couts.calcul, base: null }} occupe={ecrire.isPending} agir={agir} echos={echos} />
    </>
  );
}
