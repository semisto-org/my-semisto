# v2 : le workflow d'un type d'activité, en lecture
# (`GET /api/v1/my/academy/types/:id/workflow`), comme la toile de l'écran v1
# `/academio/types/:id/workflow` : les six phases dans l'ordre de vie d'une
# session, leurs étapes (moment, et ce que chacune crée : tâches, emails,
# événements) et les emails automatiques déjà en place, allumés ou éteints.
# Les libellés sortent traduits de la v1. Régler une étape reste un geste de
# l'écran v1 (`url_v1`).
class AcademyTypeWorkflowResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers

  root_key :academy_workflow

  attribute(:type) do |t|
    { id: t.id, nom: t.name, couleur: t.color, url: "/app/academy/types/#{t.id}", url_activite: CHEMINS.academio_activity_path(t) }
  end

  attribute(:url_v1) { |t| CHEMINS.academio_type_workflow_path(t) }

  attribute :phases do |t|
    etapes = t.workflow_steps.includes(:actions).group_by(&:phase)
    remplace = Academio::LifecycleEmails.type_replaces_reminder?(t)
    WorkflowStep::PHASES.map do |phase|
      {
        cle: phase,
        libelle: WorkflowStep.phase_label(phase),
        indice: I18n.t("academio.workflow.phase_hints.#{phase}"),
        etapes: Array(etapes[phase]).map { |s| AcademyTypeWorkflowResource.etape(t, s) },
        deja_en_place: Academio::LifecycleEmails.for_phase(phase).map do |kind|
          {
            cle: kind,
            libelle: I18n.t("training.emails.kinds.#{kind}"),
            moment: I18n.t("academio.workflow.built_in.moments.#{kind}"),
            texte: I18n.t("academio.workflow.built_in.bodies.#{kind}"),
            actif: t.email_enabled?(kind),
            remplace: kind == "reminder" && remplace
          }
        end
      }
    end
  end

  def self.etape(type, step)
    {
      id: step.id,
      titre: step.title,
      moment: step.moment_label,
      moment_phrase: step.moment_sentence,
      url_v1: CHEMINS.academio_type_workflow_path(type, step: step.id),
      actions: step.actions.map do |a|
        { id: a.id, genre: a.kind, genre_libelle: I18n.t("academio.workflow.kinds.#{a.kind}"), titre: a.title }
      end
    }
  end
end
