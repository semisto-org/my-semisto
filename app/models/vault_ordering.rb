# L'ORDRE D'AFFICHAGE d'un coffre, écrit UNE fois.
#
# #970 — la liste du coffre et les flèches précédent/suivant de la page d'un
# fichier doivent lire le même ordre. Deux tris parallèles finiraient par
# diverger, et la flèche « suivant » mènerait alors ailleurs que la ligne d'en
# dessous : l'utilisateur perdrait sa place au lieu d'avancer.
class VaultOrdering
  SORTS = %w[kind name recent manual].freeze
  DEFAULT = "kind".freeze

  # Le tri demandé, ou celui par défaut. Un paramètre inconnu ne fait pas d'erreur :
  # il retombe sur « par type », l'ordre naturel du coffre.
  def self.normalize(sort) = SORTS.include?(sort.to_s) ? sort.to_s : DEFAULT

  def self.apply(scope, sort = nil)
    case normalize(sort)
    when "name"   then scope.order(:title)
    when "recent" then scope.order(created_at: :desc)
    else scope.order(:created_at) # « kind » — ordre naturel dans chaque groupe
    end
  end
end
