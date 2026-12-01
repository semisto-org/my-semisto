module PersonCardsHelper
  # Un nom ou un avatar qui ouvre la fiche de la personne (2026-10-06). Un vrai
  # lien — sans JavaScript, il mène à la fiche en page — que
  # `person_card_controller` intercepte pour l'ouvrir en panneau flottant.
  # Un chatbot, Nova ou une absence de personne rendent le contenu tel quel :
  # ils n'ont pas de fiche.
  def person_card_link(user, content = nil, link_class: nil, testid: "person-card-link", &block)
    content = capture(&block) if block
    return content unless user.is_a?(User) && user.kind == "human"

    link_to content, person_card_path(user), class: link_class,
            aria: { haspopup: "dialog" }, data: { person_card: "", testid: testid }
  end
end
