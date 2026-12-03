import { useState, type FormEvent } from "react";
import { useNotebookTeamSettings, useUpdateNotebookTeam, type NotebookTeamSettings } from "../../api/hubReglages";
import { Lien } from "../academy/CadreAcademy";
import { bouton, CadreReglages, carte, lienDiscret, raison, useAdminDuHub, useRefus } from "./CadreReglages";
import { MemberChecklist } from "./MemberChecklist";

// The carnets editorial team, after v1 `/hub_settings/carnet_team`: the
// reviewers (a pair) and the designer, among the hub's members. One form, one
// save (`CarnetTeamMember.assign!` for each role, through the API). The form is
// never remounted after a save: the focus stays on « Enregistrer ».

export function NotebookTeam() {
  const admin = useAdminDuHub();
  const query = useNotebookTeamSettings(admin === true);
  return (
    <CadreReglages titre="Équipe éditoriale" ecran="notebook_team" admin={admin} requete={query}>
      {(d) => <TeamForm settings={d} />}
    </CadreReglages>
  );
}

function TeamForm({ settings }: { settings: NotebookTeamSettings }) {
  const update = useUpdateNotebookTeam();
  const [reviewers, setReviewers] = useState(settings.reviewer_ids);
  const [designers, setDesigners] = useState(settings.designer_ids);
  const [announcement, setAnnouncement] = useState("");
  const refusal = useRefus("notebook-team-error");

  const save = (e: FormEvent) => {
    e.preventDefault();
    if (update.isPending) return;
    refusal.poser(null);
    setAnnouncement("");
    update.mutate(
      { reviewer_ids: reviewers, designer_ids: designers },
      {
        onSuccess: () => setAnnouncement("Équipe éditoriale enregistrée."),
        onError: (x) => refusal.poser(`Pas enregistré : ${raison(x, "réessaie.")}`),
      },
    );
  };

  return (
    <>
      <p role="status" className="m-0 font-bold text-loam-800 empty:sr-only">
        {announcement}
      </p>
      <p className="m-0 text-sm text-loam-600">
        Ils reçoivent les emails du circuit et travaillent dans l'atelier de My Semisto, sans droits d'admin. Sans équipe désignée, ce sont les admins du hub.
      </p>
      <form onSubmit={save} noValidate aria-label="Équipe éditoriale" className={`${carte} flex flex-col gap-6 px-4 py-4`}>
        <MemberChecklist
          idPrefix="notebook-reviewers"
          legend="Relecteurs"
          hint="Un binôme : chacun peut valider ou demander une nouvelle version."
          candidates={settings.candidates}
          selected={reviewers}
          onChange={setReviewers}
        />
        <MemberChecklist
          idPrefix="notebook-designers"
          legend="Graphiste"
          hint="Met en forme les carnets validés et les publie."
          candidates={settings.candidates}
          selected={designers}
          onChange={setDesigners}
        />
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={update.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            {update.isPending ? "Envoi…" : "Enregistrer"}
          </button>
          <Lien url="/app/hub/reglages/notebooks" className={lienDiscret}>
            Retour aux carnets
          </Lien>
        </div>
        {refusal.message}
      </form>
    </>
  );
}
