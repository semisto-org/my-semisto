import { useParams } from "react-router";
import { ApiError } from "../../../api/client";
import { useContactEditingForm } from "../../../api/academyContact";
import { button as buttonClass, useLens } from "../directory/Layout";
import { BookedAccess, Ariane, Message, AcademyTabs } from "./Shared";
import { Form } from "./NewContact";

// « Modifier le contact » vu depuis l'Academy, d'après l'écran v1
// `/academio/contacts/:id/edit` : le formulaire de création, pré-rempli, dans
// le même périmètre que la fiche (hors de l'Academy ou d'un autre hub : 404).
// « Enregistrer » ramène à la fiche, qui annonce « Contact mis à jour. ».
export function Edit() {
  const id = Number(useParams().id);
  const lens = useLens();
  const query = useContactEditingForm(id, lens === true);
  const refuse = lens === false || (query.error instanceof ApiError && query.error.status === 403);
  const absent = !Number.isInteger(id) || id <= 0 || (query.error instanceof ApiError && query.error.status === 404);
  const d = query.data;

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <Ariane etapes={d ? [d.retour] : []} courant="Modifier le contact" />
      {refuse ? (
        <BookedAccess />
      ) : absent ? (
        <Message titre="Contact introuvable">Ce contact n'est pas dans l'Annuaire de l'Academy de ce hub.</Message>
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      ) : query.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void query.refetch()} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <>
          <AcademyTabs onglets={d.onglets} />
          <h1 className="m-0 text-[clamp(1.8rem,6vw,2.6rem)] font-black leading-tight">
            {d.titre}
          </h1>
          <Form key={d.contact_id} d={d} />
        </>
      ) : null}
    </div>
  );
}
