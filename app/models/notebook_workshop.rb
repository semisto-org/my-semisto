# v2 : l'ATELIER DES CARNETS, ce que montre l'écran My Semisto
# `MySemisto::NotebookWorkshopController#index` : les propositions en cours des
# hubs où le membre est de l'équipe éditoriale (ou admin), rangées par qui doit
# agir (relecteurs, graphiste, auteur), et les dix dernières issues.
#
# Aucune règle n'est réécrite ici : l'équipe est `NotebookTeamMember`, les gestes
# sont ceux de `Notebook::Editorial`, et chaque geste se vérifie avec `peut?`, la
# règle du contrôleur v1 (admin du hub, ou le rôle dans l'équipe du hub).
# Chaque carte dit les gestes que le membre peut faire, pas plus.
class NotebookWorkshop
  GROUPS = %i[review design author].freeze

  def initialize(member_notebooks)
    @member = member_notebooks.member
  end

  def team? = team_hubs.any?

  def notebook(id) = proposed.find_by(id: id)

  # Le geste revient-il à ce membre pour ce carnet ? (`can?` de la v1)
  def can?(notebook, role)
    hubs_admin.include?(notebook.hub_id) || NotebookTeamMember.role?(notebook.hub, @member, role)
  end

  def as_json(*)
    in_progress = proposed.in_stage(Notebook::Editorial::STAGES - %w[published declined])
                       .order(:stage_changed_at, :id)
                       .includes(:proposed_by, :hub, :rich_text_description).with_attached_manuscript.to_a
    issues = proposed.in_stage(%w[published declined]).order(stage_changed_at: :desc).limit(10).to_a
    roles = NotebookTeamMember.where(member: @member, hub_id: in_progress.map(&:hub_id).uniq).pluck(:hub_id, :role)
    {
      groups: {
        review: in_progress.select(&:awaiting_review?).map { card(_1, roles) },
        design: in_progress.select(&:awaiting_design?).map { card(_1, roles) },
        author: in_progress.select(&:awaiting_author?).map { card(_1, roles) }
      },
      issues: issues.map do |c|
        { id: c.id, title: c.title, step: c.stage, state: I18n.t("carnets.workshop.stage.#{c.stage}"), online: c.published? }
      end
    }
  end

  # Une proposition, telle que la montre l'atelier (vue `_item`).
  def card(notebook, roles = nil)
    author = notebook.proposed_by
    {
      id: notebook.id,
      title: notebook.title,
      step: notebook.stage,
      state: I18n.t("carnets.workshop.stage.#{notebook.stage}"),
      propose: I18n.t("carnets.workshop.proposed_by", name: author&.display_name || "–", date: I18n.l(notebook.created_at.to_date, format: :long)),
      # Les coordonnées de l'auteur, pour le joindre : ce que montre l'atelier v1 à l'équipe.
      author: author && { email: author.email.presence, phone: author.phone.presence },
      description_html: ActionController::Base.helpers.sanitize(notebook.description&.body&.to_html.to_s),
      manuscrit: notebook.manuscript.attached? ? manuscript_url(notebook) : nil,
      last_word: notebook.review_note.presence,
      gestures: gestures(notebook, roles),
      waiting: notebook.awaiting_author? ? I18n.t("carnets.workshop.waiting_author.#{notebook.stage}") : nil
    }
  end

  private

  def team_hubs = @team_hubs ||= NotebookTeamMember.workshop_hub_ids(@member)
  def hubs_admin = @hubs_admin ||= NotebookTeamMember.admin_hub_ids(@member)

  def proposed = Notebook.where(hub_id: team_hubs).where.not(proposed_by_id: nil)

  def has_role?(notebook, role, roles)
    return can?(notebook, role) unless roles
    hubs_admin.include?(notebook.hub_id) || roles.include?([ notebook.hub_id, role.to_s ])
  end

  # Les gestes de l'étape, si le membre en a le rôle.
  def gestures(notebook, roles)
    if notebook.awaiting_review? && has_role?(notebook, :reviewer, roles)
      notebook.stage == "topic_proposed" ? %w[approve_topic decline] : %w[approve_manuscript request_changes decline]
    elsif notebook.awaiting_design? && has_role?(notebook, :designer, roles)
      %w[publish]
    else
      []
    end
  end

  def manuscript_url(notebook)
    FileDownload.payload(notebook.manuscript.blob).merge(version: I18n.t("carnets.workshop.version", n: notebook.manuscript_version))
  end
end
