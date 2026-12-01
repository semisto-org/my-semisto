require "test_helper"

# #873 — la vraie cause des « carrés vides » du coffre : les représentations
# étaient servies par la route REDIRECT, sans aucun cache.
#
# Mesuré en production le 2026-08-27, à travers l'edge :
#
#     cache-control: max-age=0, private, must-revalidate
#     cf-cache-status: BYPASS
#
# Deux allers-retours par vignette, rien de gardé, 154 requêtes par visite pour
# une liste de 77 fichiers. Ce test épingle les deux propriétés qui règlent ça —
# la route servie ET l'en-tête qui en sort. Épingler la seule route ne suffirait
# pas : c'est l'en-tête qui fait la différence à l'écran, et c'est lui qu'une
# mise à jour de Rails pourrait changer sans qu'on le voie.
class RepresentationCacheTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    @upload = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                 recordable: Upload.new, title: "avatar.png")
    @upload.recordable.file.attach(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")
    @upload.recordable.save!
  end

  test "la vignette du coffre passe par le proxy, pas par le redirect" do
    chemin = ApplicationController.helpers.vault_thumbnail_path(@upload.recordable.file)

    assert_match %r{\A/rails/active_storage/representations/proxy/}, chemin,
      "la vignette doit être servie par le proxy — le redirect coûte un aller-retour de plus et ne se cache pas"
    assert_no_match %r{/redirect/}, chemin
  end

  test "le proxy sert la vignette avec un cache public et durable" do
    sign_in_as @user
    get ApplicationController.helpers.vault_thumbnail_path(@upload.recordable.file)

    assert_response :success
    cache = response.headers["Cache-Control"].to_s
    assert_includes cache, "public", "sans `public`, ni le navigateur partagé ni l'edge ne gardent l'image"
    assert_includes cache, "immutable"
    assert_operator cache[/max-age=(\d+)/, 1].to_i, :>, 1.year.to_i,
      "un max-age court ferait redemander les 77 vignettes à chaque visite — c'est exactement le défaut d'origine"
  end

  test "un téléchargement, LUI, ne devient pas cachable pour un siècle" do
    # Le fichier destiné au disque de quelqu'un garde la route blob : on ne veut
    # pas qu'un intermédiaire en conserve une copie pendant un an.
    chemin = Rails.application.routes.url_helpers.rails_blob_path(@upload.recordable.file, disposition: "attachment", only_path: true)
    assert_no_match %r{/proxy/}, chemin
  end
end
