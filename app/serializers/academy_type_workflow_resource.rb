# v2 : le workflow d'un type d'activité, en lecture
# (`GET /api/v1/my/academy/types/:id/workflow`), comme la toile de l'écran v1
# `/academio/types/:id/workflow` : les six phases dans l'ordre de vie d'une
# session, leurs étapes (moment, et ce que chacune crée : tâches, emails,
# événements) et les emails automatiques déjà en place, allumés ou éteints.
# Les libellés sortent traduits de la v1.
#
# L'écran React en fait aussi l'ÉDITEUR (étapes, actions, rôles par défaut) :
# chaque étape porte tous ses champs, et la réponse donne les listes de choix
# du formulaire v1 (repères, rôles, destinataires, vérifications, modes
# d'envoi, variables), les types d'où copier et les membres du hub pour les
# rôles. Les écritures passent par `/academio/types/:id/workflow/…`.
class AcademyTypeWorkflowResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers

  root_key :academy_workflow

  attribute(:type) do |t|
    { id: t.id, nom: t.name, couleur: t.color, url: "/app/academy/types/#{t.id}", url_activite: AcademyTypesResource.page(t.id) }
  end

  attribute(:url_v1) { |t| CHEMINS.academio_type_workflow_path(t) }

  # Les types du hub qui ont déjà un workflow, pour « copier celui de » (v1 :
  # `WorkflowCanvas#load_canvas`).
  attribute :copier_depuis do |t|
    t.hub.training_types.where.not(id: t.id).where(id: WorkflowStep.select(:training_type_id))
     .order(:name).map { |s| { id: s.id, nom: s.name } }
  end

  # Qui tient chaque rôle par défaut : les membres (humains) du hub, comme le
  # formulaire v1, et le choix courant (nil = la règle par défaut, dite par `vide`).
  attribute :roles do |t|
    WorkflowAction::ROLES.map do |role|
      { cle: role, libelle: I18n.t("academio.workflow.roles.#{role}"),
        choisi: Academio::WorkflowRoles.chosen_id(t, role),
        vide: I18n.t("academio.workflow.role_blank.#{role == 'coordination' ? 'coordination' : 'other'}") }
    end
  end
  attribute(:personnes) { |t| t.hub.users.where(kind: "human").par_nom.map { |u| { id: u.id, nom: u.full_name } } }

  attribute :options do |_|
    {
      phases: WorkflowStep::PHASES.map { |p| { cle: p, libelle: WorkflowStep.phase_label(p) } },
      ancres: WorkflowStep::ANCHORS.map { |a| { cle: a, libelle: I18n.t("academio.workflow.anchor_refs.#{a}") } },
      ancres_par_phase: WorkflowStep::PHASE_ANCHORS,
      genres: WorkflowAction::KINDS.map { |k| { cle: k, libelle: I18n.t("academio.workflow.kinds.#{k}") } },
      roles: WorkflowAction::ROLES.map { |r| { cle: r, libelle: I18n.t("academio.workflow.roles.#{r}") } },
      destinataires: WorkflowAction::RECIPIENTS.map { |r| { cle: r, libelle: I18n.t("academio.workflow.recipients.#{r}") } },
      verifications: WorkflowAction::AUTO_CHECKS.map { |c| { cle: c, libelle: I18n.t("academio.workflow.auto_checks.#{c}") } },
      envois: WorkflowAction::SEND_MODES.map { |m| { cle: m, libelle: I18n.t("academio.workflow.send_mode_options.#{m}") } },
      variables: WorkflowAction::VARIABLES
    }
  end

  attribute :phases do |t|
    etapes = t.workflow_steps.includes(actions: :rich_text_body).group_by(&:phase)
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
      phase: step.phase,
      ancre: step.anchor,
      decalage: step.offset_days,
      heure: step.at_time,
      moment: step.moment_label,
      moment_phrase: step.moment_sentence,
      url_v1: CHEMINS.academio_type_workflow_path(type, step: step.id),
      actions: step.actions.map do |a|
        { id: a.id, genre: a.kind, genre_libelle: I18n.t("academio.workflow.kinds.#{a.kind}"), titre: a.title,
          role: a.assignee_role.presence, echeance_jours: a.due_offset_days, verification: a.auto_check.presence,
          destinataires: a.recipients, objet: a.subject.to_s, message: HtmlRiche.assaini(a.body),
          # L'éditeur garde les fichiers joints : le message avec ses pièces
          # (`<action-text-attachment sgid>`, renvoyé tel quel par l'écriture) ;
          # autre chose qu'un fichier, et le message se modifie en v1.
          message_editable: EditeurRiche.relisible_avec_pieces?(a.body),
          message_source_html: (FilDuRecording.source_html_avec_pieces(a.body) if EditeurRiche.relisible_avec_pieces?(a.body)),
          envoi: a.send_mode,
          rattrapage: a.catch_up, duree_minutes: a.duration_minutes, variables_inconnues: a.unknown_variables }
      end
    }
  end
end
