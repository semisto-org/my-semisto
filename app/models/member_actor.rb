# Les écrans de l'espace membre (accueil, Semos, carnets, annuaire…) ne lisent
# QUE la fiche membre de la personne. Ils reçoivent donc indifféremment un
# `User` (session de l'équipe : on lit sa fiche `user.member`) ou un `Member`
# (session du portail seule : la fiche est déjà là, et il n'y a pas de `User`
# à qui la demander, ni à fabriquer).
module MemberActor
  module_function

  def of(acteur)
    acteur.is_a?(Member) ? acteur : acteur&.member
  end

  # Le `User` de l'acteur, s'il en a un ; une fiche membre seule n'en donne
  # jamais (on ne remonte jamais d'un membre vers son compte d'équipe).
  def user_of(acteur)
    acteur.is_a?(Member) ? nil : acteur
  end
end
