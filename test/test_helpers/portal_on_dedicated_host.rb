# Les pages v1 du portail My Semisto dont l'écran React existe renvoient vers
# lui sur /my (`ReactRedirect`). Elles restent pourtant SERVIES, en entier,
# sur l'adresse dédiée du portail (MY_SEMISTO_HOST), où l'app (/app) n'existe pas.
#
# Un banc qui prouve ce que la v1 rend (une vue, un droit, un état vide, un geste)
# inclut ce module : toute requête vers le portail (un chemin « /my/… », comme avant)
# part vers l'adresse dédiée, sans le préfixe /my ; les requêtes de l'équipe
# (`/hub_settings`, `/academio`…) restent sur l'adresse de l'app, avec leur session.
# Les liens de la page rendue s'écrivent donc sans /my (`href="/missions"`), et
# `assert_redirected_to "/my/…"` s'entend sur l'adresse dédiée.
# La redirection de /my vers l'app est prouvée par
# `test/integration/portal_redirects_test.rb`.
#
# Ce que l'adresse dédiée ne porte pas (le cadre de l'app, ses liens, `/app`) se prouve
# sur l'adresse de l'app, avec `on_app_address { … }` : dans le bloc, « /my/… »
# reste « /my/… », sur la page encore servie là (prise d'identité, page sans écran React).
#
# Les liens que la page écrit avec un helper de route brut (`my_semisto_semos_path`,
# `my_semisto_marketplace_outlet_path`…) gardent leur préfixe « /my » même sur l'adresse
# dédiée : seuls `my_semisto_path` et les helpers de `MySemistoRouting::HOST_AWARE_PATHS`
# le retirent. `assert_redirected_to` et `follow_redirect!` lisent donc les deux écritures.
module PortalOnDedicatedHost
  DEDICATED_HOST = "my.semisto.example".freeze
  PORTAL_PATH = %r{\A/my(?:[/?]|\z)}
  # Le pont de la connexion unique n'existe que sur l'adresse de l'app.
  BRIDGE = %r{\A/my/from-app(?:[/?]|\z)}

  %i[get post patch put delete head].each do |verb|
    define_method(verb) do |path, **options|
      if portal_query?(path)
        env_before = ENV["MY_SEMISTO_HOST"]
        host_before = integration_session.host
        ENV["MY_SEMISTO_HOST"] = DEDICATED_HOST
        host! DEDICATED_HOST
        begin
          super(portal_path(path), **options)
        ensure
          env_before.nil? ? ENV.delete("MY_SEMISTO_HOST") : ENV["MY_SEMISTO_HOST"] = env_before
          host! host_before
        end
      else
        super(path, **options)
      end
    end
  end

  # Une redirection vers l'adresse dédiée se suit sur l'adresse dédiée.
  def follow_redirect!(**options)
    return super(**options) unless portal_query?(response.location)

    raise "not a redirect! #{status} #{status_message}" unless response.redirect?

    # Par `get` du module : « /my/semos » (écrit par un helper brut) se suit à « /semos ».
    verb = [ 307, 308 ].include?(response.status) ? request.method.downcase.to_sym : :get
    public_send(verb, response.location, **options)
    status
  end

  def assert_redirected_to(target = {}, *remainder)
    return super unless request&.host == DEDICATED_HOST && target.is_a?(String) && response.redirect? &&
                        (response.location.start_with?("/") || response.location.match?(%r{\Ahttps?://#{Regexp.escape(DEDICATED_HOST)}(?:/|\z)}))

    assert_response :redirect
    assert_equal portal_path(target), portal_path(response.location), remainder.first
  end

  # Sert ce bloc sur l'adresse de l'app : « /my/… » y reste « /my/… ».
  def on_app_address
    before = @portal_on_app_address
    @portal_on_app_address = true
    yield
  ensure
    @portal_on_app_address = before
  end

  private

  def portal_query?(path)
    !@portal_on_app_address && path.is_a?(String) && !path.match?(BRIDGE) && (path.match?(PORTAL_PATH) || path.match?(%r{\Ahttps?://#{Regexp.escape(DEDICATED_HOST)}(?:/|\z)}))
  end

  # « /my » → « / » ; « /my/missions?q=a » → « /missions?q=a » ; l'adresse dédiée
  # entière devient son chemin ; le reste est inchangé.
  def portal_path(path)
    return path unless path.is_a?(String)

    path = path.sub(%r{\Ahttps?://[^/]+(?=/my(?:[/?]|\z))}, "").sub(%r{\Ahttps?://#{Regexp.escape(DEDICATED_HOST)}(?=/|\z)}, "")
    return "/" if path.empty?
    return path unless path.match?(PORTAL_PATH)

    remainder = path.delete_prefix("/my")
    remainder.empty? || remainder.start_with?("?") ? "/#{remainder}" : remainder
  end
end
