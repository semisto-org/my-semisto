import { useParams } from "react-router";
import { ApiError } from "../../../api/client";
import { useFormulaireEditionContact } from "../../../api/academyContact";
import { bouton, useLentille } from "../annuaire/Cadre";
import { AccesReserve, ACCENT, Ariane, Message, OngletsAcademy } from "./Commun";
import { Formulaire } from "./Nouveau";

// « Modifier le contact » vu depuis l'Academy, d'après l'écran v1
// `/academio/contacts/:id/edit` : le formulaire de création, pré-rempli, dans
// le même périmètre que la fiche (hors de l'Academy ou d'un autre hub : 404).
// « Enregistrer » ramène à la fiche, qui annonce « Contact mis à jour. ».
export function Modifier() {
  const id = Number(useParams().id);
  const lentille = useLentille();
  const requete = useFormulaireEditionContact(id, lentille === true);
  const refuse = lentille === false || (requete.error instanceof ApiError && requete.error.status === 403);
  const absent = !Number.isInteger(id) || id <= 0 || (requete.error instanceof ApiError && requete.error.status === 404);
  const d = requete.data;

  return (
    <div className="flex min-w-0 max-w-[1080px] flex-col gap-6">
      <Ariane etapes={d ? [d.retour] : []} courant="Modifier le contact" />
      {refuse ? (
        <AccesReserve />
      ) : absent ? (
        <Message titre="Contact introuvable">Ce contact n'est pas dans l'Annuaire de l'Academy de ce hub.</Message>
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      ) : requete.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void requete.refetch()} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <>
          <OngletsAcademy onglets={d.onglets} />
          <h1 className="m-0 text-[clamp(1.8rem,6vw,2.6rem)] font-black leading-tight" style={{ color: ACCENT }}>
            {d.titre}
          </h1>
          <Formulaire key={d.contact_id} d={d} />
        </>
      ) : null}
    </div>
  );
}
