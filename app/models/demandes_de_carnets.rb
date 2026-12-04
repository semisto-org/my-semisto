# v2 : les SUJETS DEMANDÉS des carnets, ce que montre l'écran My Semisto
# `MySemisto::CarnetRequestsController#index` : les demandes ouvertes des hubs
# où le membre adhère (les plus votées d'abord), son vote sur chacune, et les
# dernières demandes réalisées, avec le carnet qui y répond.
#
# Aucune règle n'est réécrite ici : ce que voit le membre est
# `CarnetRequest.visible_to`, l'ordre est `by_votes`, les phrases sont les clés
# `carnets.requests.*` de la v1. Retirer SA demande reste possible tant que
# personne d'autre n'a voté (la règle du contrôleur v1, `retirable?`).
class DemandesDeCarnets
  def initialize(carnets_membre)
    @carnets = carnets_membre
    @member = carnets_membre.member
  end

  def demande(id) = CarnetRequest.visible_to(@member).find_by(id: id)

  # Le membre peut retirer sa demande : la sienne, ouverte, et personne d'autre n'a voté.
  def retirable?(demande)
    demande.member_id == @member.id && demande.open? && !demande.votes.where.not(member_id: @member.id).exists?
  end

  def as_json(*)
    visibles = CarnetRequest.visible_to(@member)
    ouvertes = visibles.unresolved.by_votes.includes(:member, :rich_text_description).to_a
    realisees = visibles.where(status: "fulfilled").order(resolved_at: :desc).includes(:carnet).limit(20).to_a
    mes_votes = CarnetRequestVote.where(member: @member, carnet_request_id: ouvertes.map(&:id)).pluck(:carnet_request_id).to_set
    {
      hubs: @carnets.hubs_json,
      ouvertes: ouvertes.map { ouverte(_1, mes_votes.include?(_1.id)) },
      realisees: realisees.map { realisee(_1) }
    }
  end

  private

  def ouverte(demande, vote)
    {
      id: demande.id,
      titre: demande.title,
      demandee: I18n.t("carnets.requests.asked_by", name: demande.member&.display_name || I18n.t("carnets.requests.former_member"),
                                                    date: I18n.l(demande.created_at.to_date, format: :long)),
      description_html: ActionController::Base.helpers.sanitize(demande.description&.body&.to_html.to_s),
      votes: demande.votes_count,
      vote: vote,
      # Ma demande, et aucun autre vote que le mien (la règle de `retirable?`,
      # sans requête : le compte et mon vote suffisent).
      retirer: demande.member_id == @member.id && (demande.votes_count.zero? || (demande.votes_count == 1 && vote))
    }
  end

  def realisee(demande)
    carnet = demande.carnet if demande.carnet&.published?
    { id: demande.id, titre: demande.title, carnet: carnet && { id: carnet.id, titre: carnet.title } }
  end
end
