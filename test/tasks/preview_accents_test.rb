require "test_helper"
require "rake"

# Bug Michael 2026-10-07 : l'aperçu de designer.semisto.org affichait
# « conÃ§ois » — la page ne dit son charset que dans l'en-tête HTTP et le
# parseur lisait ses octets en Latin-1. Les cartes déjà stockées se réparent
# en place, sans retourner sur le web.
class PreviewAccentsTest < ActiveSupport::TestCase
  setup do
    Terranova2026::Application.load_tasks unless Rake::Task.task_defined?("link_previews:accents")
    Rake::Task["link_previews:accents"].reenable
  end

  def broken(text) = text.dup.force_encoding("ISO-8859-1").encode("UTF-8")

  test "reparer_accents rend le texte d'origine, et laisse le texte sain tel quel" do
    assert_equal "conÃ§ois", broken("conçois")
    assert_equal "Cartographie ton terrain, conçois ton jardin-forêt · L’atelier",
                 LinkPreview.repair_accents(broken("Cartographie ton terrain, conçois ton jardin-forêt · L’atelier"))
    [ "Forêt comestible", "À la une", "São Paulo", "" ].each do |healthy|
      assert_equal healthy, LinkPreview.repair_accents(healthy), healthy.inspect
    end
    assert_nil LinkPreview.repair_accents(nil)
  end

  test "la tâche est à blanc sans CONFIRM, puis répare la carte cassée et elle seule" do
    broken = LinkPreview.create!(url: "https://designer.semisto.org/", url_digest: LinkPreview.digest("https://designer.semisto.org/"),
                                 status: "ready", title: broken("Conçois ton jardin-forêt"),
                                 description: broken("L'atelier en ligne de Semisto : comprends-le"), site_name: "Semisto Designer")
    healthy = LinkPreview.create!(url: "https://semisto.org/", url_digest: LinkPreview.digest("https://semisto.org/"),
                                status: "ready", title: "Forêts comestibles")

    assert_output(/À BLANC.*1 carte/m) { Rake::Task["link_previews:accents"].invoke }
    assert_equal broken("Conçois ton jardin-forêt"), broken.reload.title

    Rake::Task["link_previews:accents"].reenable
    ENV["CONFIRM"] = "oui-apercus"
    assert_output(/ÉCRIT.*1 carte/m) { Rake::Task["link_previews:accents"].invoke }
    assert_equal "Conçois ton jardin-forêt", broken.reload.title
    assert_equal "L'atelier en ligne de Semisto : comprends-le", broken.description
    assert_equal "Forêts comestibles", healthy.reload.title
  ensure
    ENV.delete("CONFIRM")
  end
end
