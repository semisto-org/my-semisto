# v2 — l'app web React parle à /api/v1 avec le cookie de session de l'écran,
# sans jeton Bearer. Cet objet joue le rôle d'ApiToken pour ces requêtes : il
# répond aux mêmes questions (`scope?`, `effective_scopes`, `hub_id`…) pour que
# AUCUN contrôleur de l'API n'ait à savoir d'où vient la requête.
#
# Règle tenue : la session ne donne jamais plus que l'écran. Elle porte tous les
# scopes d'interface, mais `scope?` les intersecte à chaque requête avec les
# droits réels de la personne (`ApiToken.grantable?`), exactement comme un jeton.
# Les scopes de SERVICE (ex. `asbl:standing`) ne sont jamais portés : ils ne
# s'émettent qu'à la main, sur un vrai jeton.
class SessionApiToken
  SCOPES = (ApiToken::SCOPES - ApiToken::SERVICE_SCOPES).freeze

  attr_reader :session

  def initialize(session, hub_choisi: nil)
    @session = session
    @hub_choisi = hub_choisi
  end

  def user = session.user
  def name = "Session web"
  def scopes = SCOPES

  # Le hub par défaut quand l'app n'envoie pas X-Hub-Id : celui que la personne a
  # choisi à l'écran (`session[:hub_id]`), sinon son premier rattachement. Même
  # règle que `Tenancy#current_membership` : v1 et v2 montrent le même hub.
  def hub_id
    memberships = user.memberships
    (@hub_choisi && memberships.where(hub_id: @hub_choisi).pick(:hub_id)) ||
      memberships.order(:created_at, :id).pick(:hub_id)
  end

  def carries?(scope) = SCOPES.include?(scope.to_s)
  def scope?(scope, hub = Current.hub) = carries?(scope) && ApiToken.grantable?(scope, user, hub)
  def effective_scopes(hub = Current.hub) = SCOPES.select { |s| ApiToken.grantable?(s, user, hub) }
end
