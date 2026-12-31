# v2 : les SUJETS DEMANDÉS des carnets, ce que montre l'écran My Semisto
# `MySemisto::CarnetRequestsController#index` : les demandes ouvertes des hubs
# où le membre adhère (les plus votées d'abord), son vote sur chacune, et les
# dernières demandes réalisées, avec le carnet qui y répond.
#
# Aucune règle n'est réécrite ici : ce que voit le membre est
# `CarnetRequest.visible_to`, l'ordre est `by_votes`, les phrases sont les clés
# `carnets.requests.*` de la v1. Retirer SA demande reste possible tant que
# personne d'autre n'a voté (la règle du contrôleur v1, `retirable?`).
class NotebookRequests
  def initialize(member_notebooks)
    @notebooks = member_notebooks
    @member = member_notebooks.member
  end

  def demande(id) = CarnetRequest.visible_to(@member).find_by(id: id)

  # Le membre peut retirer sa demande : la sienne, ouverte, et personne d'autre n'a voté.
  def retirable?(request)
    request.member_id == @member.id && request.open? && !request.votes.where.not(member_id: @member.id).exists?
  end

  def as_json(*)
    visible = CarnetRequest.visible_to(@member)
    open = visible.unresolved.by_votes.includes(:member, :rich_text_description).to_a
    performed = visible.where(status: "fulfilled").order(resolved_at: :desc).includes(:carnet).limit(20).to_a
    my_votes = CarnetRequestVote.where(member: @member, carnet_request_id: open.map(&:id)).pluck(:carnet_request_id).to_set
    {
      hubs: @notebooks.hubs_json,
      ouvertes: open.map { ouverte(_1, my_votes.include?(_1.id)) },
      realisees: performed.map { performed(_1) }
    }
  end

  private

  def ouverte(request, vote)
    {
      id: request.id,
      titre: request.title,
      demandee: I18n.t("carnets.requests.asked_by", name: request.member&.display_name || I18n.t("carnets.requests.former_member"),
                                                    date: I18n.l(request.created_at.to_date, format: :long)),
      description_html: ActionController::Base.helpers.sanitize(request.description&.body&.to_html.to_s),
      votes: request.votes_count,
      vote: vote,
      # Ma demande, et aucun autre vote que le mien (la règle de `retirable?`,
      # sans requête : le compte et mon vote suffisent).
      retirer: request.member_id == @member.id && (request.votes_count.zero? || (request.votes_count == 1 && vote))
    }
  end

  def performed(request)
    notebook = request.carnet if request.carnet&.published?
    { id: request.id, titre: request.title, carnet: notebook && { id: notebook.id, titre: notebook.title } }
  end
end
