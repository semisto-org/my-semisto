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

      chemin = route.path.spec.to_s.sub("(.:format)", "").delete_prefix("/api/v1").gsub(/:(\w+)/, '{\1}')
      [ route.verb.downcase, chemin ]
    end
  end

  test "every Library route is described in the OpenAPI spec" do
    spec = OpenapiGenerator.call.fetch("paths")
    routes = routes_de_la_bibliotheque
    assert_operator routes.size, :>=, 20

    manquantes = routes.reject { |verbe, chemin| spec.dig(chemin, verbe) }
    assert_empty manquantes, "Routes de la Bibliothèque absentes de l'OpenAPI : #{manquantes.inspect}"
  end

  test "Library URLs are in English" do
    routes_de_la_bibliotheque.each do |_verbe, chemin|
      assert chemin.start_with?("/my/library"), "#{chemin} : la Bibliothèque se route sous /my/library"
    end
  end

  test "an agent finds how to create a folder and send files" do
    catalogue = Mcp::ApiCatalog.new
    cles = catalogue.search(query: "library").map(&:key)
    assert_includes cles, "POST /my/library/folders"
    assert_includes cles, "POST /my/library/uploads"
    assert_includes catalogue.search(query: "bibliotheque").map(&:key), "POST /my/library/uploads"
    assert catalogue.find("post", "/my/library/folders/12/archive")
  end
end
