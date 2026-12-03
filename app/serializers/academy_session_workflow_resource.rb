# v2 : l'onglet « Workflow » d'une session (`GET /api/v1/my/academy/sessions/:id/workflow`),
# lu comme l'écran v1 `participant_lists/workflows#show` : avant le lancement, ce
# que le workflow du type prévoit ; ensuite la publication et ses prérequis, qui
# tient quel rôle, puis les échéances datées, phase par phase.
#
# Les libellés sortent traduits (i18n v1). Les gestes passent par les portes
# existantes `/api/v1/participant_lists/:id/workflow/…`, qui refusent qui ne fait
# que lire (403 `read_only_project`) ; `lecture` dit à l'écran de ne pas les offrir.
class AcademySessionWorkflowResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers
  WF = "academio.workflow".freeze

  root_key :academy_session_workflow

  attribute(:id) { |h| h[:list].id }
  attribute(:lecture) { |h| h[:lecture] }
  attribute :entete do |h|
    ps = h[:page_session]
    {
      session: AcademySessionResource.session(ps),
      onglets: AcademySessionResource.onglets(ps, h[:lecture]),
      reglages: h[:lecture] ? nil : "/app/academy/sessions/#{h[:list].id}/reglages"
    }
  end

  attribute :type do |h|
    type = h[:activity].training_type
    type && { nom: type.name, workflow_url: CHEMINS.academio_type_workflow_path(type),
              sous_titre: I18n.t("#{WF}.session.subtitle", type: type.name) }
  end

  attribute(:lance_le) { |h| h[:activity].workflow_started_at&.to_date&.iso8601 }
  attribute(:publiee_le) { |h| h[:activity].workflow_published_at&.to_date&.iso8601 }

  # Avant le lancement : les étapes du type, leur moment et ce qu'elles créent.
  attribute :etapes do |h|
    next [] if h[:activity].workflow_started_at

    steps = h[:activity].training_type ? h[:activity].training_type.workflow_steps.includes(:actions).to_a : []
    steps.map do |step|
      genres = step.actions.map { |a| I18n.t("#{WF}.kinds.#{a.kind}") }.tally.map { |k, n| "#{n} #{k.downcase}" }
      { id: step.id, moment: step.moment_label, titre: step.title, cree: genres.join(" · ") }
    end
  end

  attribute :verifications do |h|
    ::Academio::SessionWorkflow.checks(h[:activity]).map do |cle, ok|
      { cle: cle.to_s, libelle: I18n.t("#{WF}.auto_checks.#{cle}"), ok: ok ? true : false }
    end
  end

  attribute :roles do |h|
    a = h[:activity]
    WorkflowAction::ROLES.map do |role|
      titulaire = ::Academio::WorkflowRoles.holder(a, role)
      defaut = ::Academio::WorkflowRoles.holder(a, role, session: false)
      {
        cle: role, libelle: I18n.t("#{WF}.roles.#{role}"),
        titulaire: titulaire&.full_name,
        choisi_id: ::Academio::WorkflowRoles.chosen_id(a, role),
        defaut: I18n.t("#{WF}.session.role_default", name: defaut&.full_name)
      }
    end
  end

  # Les personnes du hub à qui confier un rôle (seulement à qui écrit, comme la v1).
  attribute :personnes do |h|
    next [] if h[:lecture]

    h[:activity].hub.users.where(kind: "human").par_nom.map { |u| { id: u.id, nom: u.full_name } }
  end

  attribute :phases do |h|
    runs = h[:runs].sort_by { |r| [ r.due_at ? 0 : 1, r.due_at || Time.zone.at(0), r.step&.position.to_i, r.id ] }.group_by(&:phase)
    WorkflowStep::PHASES.filter_map do |phase|
      liste = runs[phase]
      next if liste.blank?

      { cle: phase, libelle: I18n.t("#{WF}.phases.#{phase}"), echeances: liste.map { |r| self.class.echeance(h, r) } }
    end
  end

  def self.echeance(h, run)
    a = h[:activity]
    action = run.action
    detail =
      if run.kind == "task" && action
        I18n.t("#{WF}.session.for_role", role: I18n.t("#{WF}.roles.#{action.assignee_role.presence || 'coordination'}"),
                                         name: ::Academio::WorkflowRoles.holder(a, action.assignee_role)&.full_name)
      elsif run.kind == "email" && action
        I18n.t("#{WF}.session.to", recipients: action.recipients.map { |r| I18n.t("#{WF}.recipients.#{r}") }.join(", "))
      end
    message = run.done? && run.kind == "email" ? run.journal_message : nil
    tache = run.todo_recording if run.todo_recording&.status == "active"
    {
      id: run.id,
      genre: run.kind,
      genre_libelle: I18n.t("#{WF}.kinds.#{run.kind}"),
      titre: run.title,
      quand: quand(run),
      echeance: run.due_at&.iso8601,
      en_retard: run.overdue?,
      statut: run.display_status,
      statut_libelle: I18n.t("#{WF}.session.statuses.#{run.display_status}"),
      detail: detail,
      decale: (I18n.t("#{WF}.session.shifted", count: run.shift_days) if run.shift_days.nonzero?),
      remarque: remarque(run),
      apercu: (apercu(run) if run.review? && action),
      tache_id: tache&.id,
      message_url: message && "/app/academy/sessions/#{h[:list].id}/messages/#{message.id}",
      gestes: {
        envoyer: (if run.review? then "send" elsif run.failed? then "retry" end),
        decaler: (run.planned? || run.review? || run.blocked?) && run.due_at.present?,
        passer: run.open?,
        retablir: run.skipped?
      }
    }
  end

  # « sam. 14 nov. · 9h » ; sans date, ce qu'on attend pour en avoir une (v1 `workflow_run_when`).
  def self.quand(run)
    return I18n.t("#{WF}.session.waiting.#{run.step&.anchor == 'published' ? 'published' : 'dates'}") if run.due_at.nil?

    time = run.due_at.in_time_zone
    "#{I18n.l(time.to_date, format: :workflow_run)} · #{time.hour}h#{format('%02d', time.min) unless time.min.zero?}"
  end

  def self.remarque(run)
    if run.blocked? then I18n.t("#{WF}.session.missing", missing: run.error)
    elsif run.failed? then run.error
    elsif run.done? && run.kind == "task" && run.todo_recording.nil? then I18n.t("#{WF}.session.already_done")
    end
  end

  # L'email tel qu'il partira, avec un prénom d'exemple (v1). Le corps est
  # nettoyé comme à l'écran v1 (`sanitize`).
  def self.apercu(run)
    vars = ::Academio::WorkflowVariables.new(run)
    prenom = I18n.t("#{WF}.session.example_first_name")
    { sujet: vars.subject(run.action, first_name: prenom),
      corps_html: ActionController::Base.helpers.sanitize(vars.body(run.action, first_name: prenom)) }
  end
end
