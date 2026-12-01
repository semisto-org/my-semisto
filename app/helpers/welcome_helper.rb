# #1045 — le fil du parcours d'accueil, rendu par le layout `welcome`.
#
# L'étape courante est DÉDUITE de l'action, pas passée par chaque vue : six vues
# qui déclarent chacune leur numéro, c'est six occasions de le laisser périmer
# quand une étape s'ajoute. Ici, la liste ci-dessous est la seule vérité.
module WelcomeHelper
  # L'ordre du parcours, du premier clic à la dernière découverte.
  ETAPES = %w[people password projects nova tools meeting].freeze

  def welcome_step_key
    case action_name
    when "index", "hubs", "confirm", "identify" then "people"
    when "password", "create_password"          then "password"
    when "projects"                             then "projects"
    when "discover"                             then params[:step].to_s.presence_in(ETAPES)
    end
  end

  def welcome_step_position
    key = welcome_step_key
    key && ETAPES.index(key)&.succ
  end
end
