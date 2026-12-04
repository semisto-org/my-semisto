# v2 : l'ATELIER DES CARNETS, ce que montre l'écran My Semisto
# `MySemisto::CarnetWorkshopController#index` : les propositions en cours des
# hubs où le membre est de l'équipe éditoriale (ou admin), rangées par qui doit
# agir (relecteurs, graphiste, auteur), et les dix dernières issues.
#
# Aucune règle n'est réécrite ici : l'équipe est `CarnetTeamMember`, les gestes
# sont ceux de `Carnet::Editorial`, et chaque geste se vérifie avec `peut?`, la
# règle du contrôleur v1 (admin du hub, ou le rôle dans l'équipe du hub).
# Chaque carte dit les gestes que le membre peut faire, pas plus.
class AtelierDesCarnets
  GROUPES = %i[review design author].freeze

  def initialize(carnets_membre)
    @member = carnets_membre.member
  end

  def equipe? = hubs_equipe.any?

  def carnet(id) = proposes.find_by(id: id)

  # Le geste revient-il à ce membre pour ce carnet ? (`can?` de la v1)
  def peut?(carnet, role)
    hubs_admin.include?(carnet.hub_id) || CarnetTeamMember.role?(carnet.hub, @member, role)
  end

  def as_json(*)
    en_cours = proposes.in_stage(Carnet::Editorial::STAGES - %w[published declined])
                       .order(:stage_changed_at, :id)
                       .includes(:proposed_by, :hub, :rich_text_description).with_attached_manuscript.to_a
    issues = proposes.in_stage(%w[published declined]).order(stage_changed_at: :desc).limit(10).to_a
    roles = CarnetTeamMember.where(member: @member, hub_id: en_cours.map(&:hub_id).uniq).pluck(:hub_id, :role)
    {
      groupes: {
        review: en_cours.select(&:awaiting_review?).map { carte(_1, roles) },
        design: en_cours.select(&:awaiting_design?).map { carte(_1, roles) },
        author: en_cours.select(&:awaiting_author?).map { carte(_1, roles) }
      },
      issues: issues.map do |c|
        { id: c.id, titre: c.title, etape: c.stage, etat: I18n.t("carnets.workshop.stage.#{c.stage}"), en_ligne: c.published? }
      end
    }
  end

  # Une proposition, telle que la montre l'atelier (vue `_item`).
  def carte(carnet, roles = nil)
    auteur = carnet.proposed_by
    {
      id: carnet.id,
      titre: carnet.title,
      etape: carnet.stage,
      etat: I18n.t("carnets.workshop.stage.#{carnet.stage}"),
      propose: I18n.t("carnets.workshop.proposed_by", name: auteur&.display_name || "–", date: I18n.l(carnet.created_at.to_date, format: :long)),
      # Les coordonnées de l'auteur, pour le joindre : ce que montre l'atelier v1 à l'équipe.
      auteur: auteur && { email: auteur.email.presence, telephone: auteur.phone.presence },
      description_html: ActionController::Base.helpers.sanitize(carnet.description&.body&.to_html.to_s),
      manuscrit: carnet.manuscript.attached? ? manuscrit(carnet) : nil,
      dernier_mot: carnet.review_note.presence,
      gestes: gestes(carnet, roles),
      attente: carnet.awaiting_author? ? I18n.t("carnets.workshop.waiting_author.#{carnet.stage}") : nil
    }
  end

  private

  def hubs_equipe = @hubs_equipe ||= CarnetTeamMember.workshop_hub_ids(@member)
  def hubs_admin = @hubs_admin ||= CarnetTeamMember.admin_hub_ids(@member)

  def proposes = Carnet.where(hub_id: hubs_equipe).where.not(proposed_by_id: nil)

  def a_le_role?(carnet, role, roles)
    return peut?(carnet, role) unless roles
    hubs_admin.include?(carnet.hub_id) || roles.include?([ carnet.hub_id, role.to_s ])
  end

  # Les gestes de l'étape, si le membre en a le rôle.
  def gestes(carnet, roles)
    if carnet.awaiting_review? && a_le_role?(carnet, :reviewer, roles)
      carnet.stage == "topic_proposed" ? %w[approve_topic decline] : %w[approve_manuscript request_changes decline]
    elsif carnet.awaiting_design? && a_le_role?(carnet, :designer, roles)
      %w[publish]
    else
      []
    end
  end

  def manuscrit(carnet)
    FileDownload.payload(carnet.manuscript.blob).merge(version: I18n.t("carnets.workshop.version", n: carnet.manuscript_version))
  end
end
