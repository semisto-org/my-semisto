# Les pages v1 du portail My Semisto dont l'écran React existe renvoient vers
# lui sur /my (`RedirectionReact`). Elles restent pourtant SERVIES, en entier,
# sur l'adresse dédiée du portail (MY_SEMISTO_HOST), où l'app (/app) n'existe pas.
#
# Un banc qui prouve ce que la v1 rend (une vue, un droit, un état vide, un geste)
# inclut ce module : toute requête vers le portail (un chemin « /my/… », comme avant)
# part vers l'adresse dédiée, sans le préfixe /my ; les requêtes de l'équipe
# (`/hub_settings`, `/academio`…) restent sur l'adresse de l'app, avec leur session.
# Les liens de la page rendue s'écrivent donc sans /my (`href="/missions"`), et
# `assert_redirected_to "/my/…"` s'entend sur l'adresse dédiée.
# La redirection de /my vers l'app est prouvée par
# `test/integration/redirections_portail_test.rb`.
module PortailSurHoteDedie
  HOTE_DEDIE = "my.semisto.example".freeze
  CHEMIN_PORTAIL = %r{\A/my(?:[/?]|\z)}
  # Le pont de la connexion unique n'existe que sur l'adresse de l'app.
  PONT = %r{\A/my/from-app(?:[/?]|\z)}

  %i[get post patch put delete head].each do |verbe|
    define_method(verbe) do |chemin, **options|
      if requete_du_portail?(chemin)
        env_avant = ENV["MY_SEMISTO_HOST"]
        hote_avant = integration_session.host
        ENV["MY_SEMISTO_HOST"] = HOTE_DEDIE
        host! HOTE_DEDIE
        begin
          super(chemin_du_portail(chemin), **options)
        ensure
          env_avant.nil? ? ENV.delete("MY_SEMISTO_HOST") : ENV["MY_SEMISTO_HOST"] = env_avant
          host! hote_avant
        end
      else
        super(chemin, **options)
      end
    end
  end

  # Une redirection vers l'adresse dédiée se suit sur l'adresse dédiée.
  def follow_redirect!(**options)
    return super(**options) unless requete_du_portail?(response.location)

    env_avant = ENV["MY_SEMISTO_HOST"]
    hote_avant = integration_session.host
    ENV["MY_SEMISTO_HOST"] = HOTE_DEDIE
    begin
      super(**options)
    ensure
      env_avant.nil? ? ENV.delete("MY_SEMISTO_HOST") : ENV["MY_SEMISTO_HOST"] = env_avant
      host! hote_avant
    end
  end

  def assert_redirected_to(cible = {}, *reste)
    cible = chemin_du_portail(cible) if request&.host == HOTE_DEDIE
    super(cible, *reste)
  end

  private

  def requete_du_portail?(chemin)
    chemin.is_a?(String) && !chemin.match?(PONT) && (chemin.match?(CHEMIN_PORTAIL) || chemin.match?(%r{\Ahttps?://#{Regexp.escape(HOTE_DEDIE)}(?:/|\z)}))
  end

  # « /my » → « / » ; « /my/missions?q=a » → « /missions?q=a » ; l'adresse dédiée
  # entière devient son chemin ; le reste est inchangé.
  def chemin_du_portail(chemin)
    return chemin unless chemin.is_a?(String)

    chemin = chemin.sub(%r{\Ahttps?://[^/]+(?=/my(?:[/?]|\z))}, "").sub(%r{\Ahttps?://#{Regexp.escape(HOTE_DEDIE)}(?=/|\z)}, "")
    return "/" if chemin.empty?
    return chemin unless chemin.match?(CHEMIN_PORTAIL)

    reste = chemin.delete_prefix("/my")
    reste.empty? || reste.start_with?("?") ? "/#{reste}" : reste
  end
end
