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

  root_key :academy_workflow

  attribute(:type) do |t|
    { id: t.id, name: t.name, color: t.color, url: "/app/academy/types/#{t.id}", activity_url: AcademyTypesResource.page(t.id) }
  end

  # Les types du hub qui ont déjà un workflow, pour « copier celui de » (v1 :
  # `WorkflowCanvas#load_canvas`).
  attribute :copy_from do |t|
    t.hub.training_types.where.not(id: t.id).where(id: WorkflowStep.select(:training_type_id))
     .order(:name).map { |s| { id: s.id, name: s.name } }
  end

  # Qui tient chaque rôle par défaut : les membres (humains) du hub, comme le
  # formulaire v1, et le choix courant (nil = la règle par défaut, dite par `empty`).
  attribute :roles do |t|
    WorkflowAction::ROLES.map do |role|
      { key: role, label: I18n.t("academio.workflow.roles.#{role}"),
        chosen: Academio::WorkflowRoles.chosen_id(t, role),
        empty: I18n.t("academio.workflow.role_blank.#{role == 'coordination' ? 'coordination' : 'other'}") }
    end
  end
  attribute(:people) { |t| t.hub.users.where(kind: "human").by_name.map { |u| { id: u.id, name: u.full_name } } }

  attribute :options do |_|
    {
      phases: WorkflowStep::PHASES.map { |p| { key: p, label: WorkflowStep.phase_label(p) } },
      anchors: WorkflowStep::ANCHORS.map { |a| { key: a, label: I18n.t("academio.workflow.anchor_refs.#{a}") } },
      anchors_by_phase: WorkflowStep::PHASE_ANCHORS,
      kinds: WorkflowAction::KINDS.map { |k| { key: k, label: I18n.t("academio.workflow.kinds.#{k}") } },
      roles: WorkflowAction::ROLES.map { |r| { key: r, label: I18n.t("academio.workflow.roles.#{r}") } },
      recipients: WorkflowAction::RECIPIENTS.map { |r| { key: r, label: I18n.t("academio.workflow.recipients.#{r}") } },
      checks: WorkflowAction::AUTO_CHECKS.map { |c| { key: c, label: I18n.t("academio.workflow.auto_checks.#{c}") } },
      sendings: WorkflowAction::SEND_MODES.map { |m| { key: m, label: I18n.t("academio.workflow.send_mode_options.#{m}") } },
      variables: WorkflowAction::VARIABLES
    }
  end

  attribute :phases do |t|
    steps = t.workflow_steps.includes(actions: :rich_text_body).group_by(&:phase)
    replaced = Academio::LifecycleEmails.type_replaces_reminder?(t)
    WorkflowStep::PHASES.map do |phase|
      {
        key: phase,
        label: WorkflowStep.phase_label(phase),
        hint: I18n.t("academio.workflow.phase_hints.#{phase}"),
        steps: Array(steps[phase]).map { |s| AcademyTypeWorkflowResource.step(s) },
        already_in_place: Academio::LifecycleEmails.for_phase(phase).map do |kind|
          {
            key: kind,
            label: I18n.t("training.emails.kinds.#{kind}"),
            moment: I18n.t("academio.workflow.built_in.moments.#{kind}"),
            text: I18n.t("academio.workflow.built_in.bodies.#{kind}"),
            active: t.email_enabled?(kind),
            replaced: kind == "reminder" && replaced
          }
        end
      }
    end
  end

  def self.step(step)
    {
      id: step.id,
      title: step.title,
      phase: step.phase,
      anchor: step.anchor,
      offset: step.offset_days,
      hour: step.at_time,
      moment: step.moment_label,
      moment_sentence: step.moment_sentence,
      actions: step.actions.map do |a|
        { id: a.id, kind: a.kind, kind_label: I18n.t("academio.workflow.kinds.#{a.kind}"), title: a.title,
          role: a.assignee_role.presence, due_in_days: a.due_offset_days, check: a.auto_check.presence,
          recipients: a.recipients, subject: a.subject.to_s, message: RichHtml.sanitized_html(a.body),
          # L'éditeur garde les fichiers joints : le message avec ses pièces
          # (`<action-text-attachment sgid>`, renvoyé tel quel par l'écriture) ;
          # autre chose qu'un fichier, et le message se modifie en v1.
          message_editable: RichEditor.readable_back_with_attachments?(a.body),
          message_source_html: (RichBodyWithAttachments.source_html(a.body) if RichEditor.readable_back_with_attachments?(a.body)),
          sending: a.send_mode,
          catch_up: a.catch_up, duration_minutes: a.duration_minutes, unknown_variables: a.unknown_variables }
      end
    }
  end
end
