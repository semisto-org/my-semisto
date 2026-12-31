# frozen_string_literal: true

require "test_helper"

# La Bibliothèque est pilotable par un agent : chaque route de
# MyBibliothequeController est décrite dans l'OpenAPI, donc dans le catalogue du
# MCP (`list_operations library`). Sans ça, un Claude connecté ne trouvait ni
# comment créer un dossier ni comment y envoyer un fichier (2026-12-16).
class ApiLibraryOpenapiTest < ActiveSupport::TestCase
  def routes_de_la_bibliotheque
    Rails.application.routes.routes.filter_map do |route|
      next unless route.defaults[:controller] == "api/v1/my_bibliotheque"

      path = route.path.spec.to_s.sub("(.:format)", "").delete_prefix("/api/v1").gsub(/:(\w+)/, '{\1}')
      [ route.verb.downcase, path ]
    end
  end

  test "every Library route is described in the OpenAPI spec" do
    spec = OpenapiGenerator.call.fetch("paths")
    routes = routes_de_la_bibliotheque
    assert_operator routes.size, :>=, 20

    missing = routes.reject { |verb, path| spec.dig(path, verb) }
    assert_empty missing, "Routes de la Bibliothèque absentes de l'OpenAPI : #{missing.inspect}"
  end

  test "Library URLs are in English" do
    routes_de_la_bibliotheque.each do |_verb, path|
      assert path.start_with?("/my/library"), "#{path} : la Bibliothèque se route sous /my/library"
    end
  end

  test "an agent finds how to create a folder and send files" do
    catalogue = Mcp::ApiCatalog.new
    keys = catalogue.search(query: "library").map(&:key)
    assert_includes keys, "POST /my/library/folders"
    assert_includes keys, "POST /my/library/uploads"
    assert_includes catalogue.search(query: "bibliotheque").map(&:key), "POST /my/library/uploads"
    assert catalogue.find("post", "/my/library/folders/12/archive")
  end
end
