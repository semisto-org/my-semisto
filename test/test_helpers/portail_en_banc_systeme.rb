# Les pages v1 du portail My Semisto dont l'écran React existe renvoient vers
# lui sur /my, mais restent SERVIES sur l'adresse dédiée (MY_SEMISTO_HOST), où
# l'app (/app) n'existe pas. Un banc système qui prouve ce que la v1 rend (un
# geste, un affichage) inclut ce module : toute visite d'un chemin « /my/… »
# part vers `localhost` (même serveur, autre nom d'hôte, donc autre jar de
# cookies que l'équipe sur 127.0.0.1), déclaré adresse dédiée le temps du test,
# sans le préfixe /my. Les visites de l'équipe (`/hub_settings`, `/financio`…)
# restent sur l'adresse de l'app. La redirection elle-même est prouvée par
# `test/integration/redirections_portail_test.rb`.
module PortailEnBancSysteme
  HOTE_DEDIE = "localhost".freeze
  CHEMIN_PORTAIL = %r{\A/my(?:[/?]|\z)}

  def self.included(base)
    base.setup do
      @env_hote_avant = ENV["MY_SEMISTO_HOST"]
      ENV["MY_SEMISTO_HOST"] = HOTE_DEDIE
    end
    base.teardown do
      @env_hote_avant.nil? ? ENV.delete("MY_SEMISTO_HOST") : ENV["MY_SEMISTO_HOST"] = @env_hote_avant
    end
  end

  def visit(path, *remainder)
    return super unless path.is_a?(String) && path.match?(CHEMIN_PORTAIL)

    without_prefix = path.sub(%r{\A/my}, "")
    without_prefix = "/#{without_prefix}" unless without_prefix.start_with?("/")
    super("http://#{HOTE_DEDIE}:#{Capybara.current_session.server.port}#{without_prefix}", *remainder)
  end
end
