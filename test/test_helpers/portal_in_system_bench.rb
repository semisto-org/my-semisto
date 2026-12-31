# Les pages v1 du portail My Semisto dont l'écran React existe renvoient vers
# lui sur /my, mais restent SERVIES sur l'adresse dédiée (MY_SEMISTO_HOST), où
# l'app (/app) n'existe pas. Un banc système qui prouve ce que la v1 rend (un
# geste, un affichage) inclut ce module : toute visite d'un chemin « /my/… »
# part vers `localhost` (même serveur, autre nom d'hôte, donc autre jar de
# cookies que l'équipe sur 127.0.0.1), déclaré adresse dédiée le temps du test,
# sans le préfixe /my. Les visites de l'équipe (`/hub_settings`, `/financio`…)
# restent sur l'adresse de l'app. La redirection elle-même est prouvée par
# `test/integration/portal_redirects_test.rb`.
module PortalInSystemBench
  DEDICATED_HOST = "localhost".freeze
  PORTAL_PATH = %r{\A/my(?:[/?]|\z)}

  def self.included(base)
    base.setup do
      @previous_host_env = ENV["MY_SEMISTO_HOST"]
      ENV["MY_SEMISTO_HOST"] = DEDICATED_HOST
    end
    base.teardown do
      @previous_host_env.nil? ? ENV.delete("MY_SEMISTO_HOST") : ENV["MY_SEMISTO_HOST"] = @previous_host_env
    end
  end

  def visit(path, *remainder)
    return super unless path.is_a?(String) && path.match?(PORTAL_PATH)

    without_prefix = path.sub(%r{\A/my}, "")
    without_prefix = "/#{without_prefix}" unless without_prefix.start_with?("/")
    super("http://#{DEDICATED_HOST}:#{Capybara.current_session.server.port}#{without_prefix}", *remainder)
  end
end
