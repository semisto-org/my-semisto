require "test_helper"

# #873 — `vault_thumbnail_path` rend `nil` pour TROIS raisons distinctes, et
# l'écart de gravité entre elles est considérable : un type sans rendu est
# normal, un blob absent du stockage veut dire que les octets ont disparu.
#
# Le coffre des Griants n'affichait aucune vignette sur 96 fichiers repris de
# Notion, et rien ne permettait de trancher laquelle des trois s'appliquait —
# le helper n'était couvert par aucun test. Chaque condition a maintenant le
# sien, dont celle qu'on ne pense jamais à écrire : le blob présent en base
# mais absent du disque.
class VaultsHelperTest < ActionView::TestCase
  include VaultsHelper
  include MediaHelper # #873 — `vault_thumbnail_path` délègue au proxy cachable

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
  end

  def upload_with(name:, type:, bytes: "\xFF\xD8\xFF\xE0 faux jpeg".b)
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                             recordable: Upload.new, title: name)
    rec.recordable.file.attach(io: StringIO.new(bytes), filename: name, content_type: type)
    rec.recordable.file
  end

  test "une image dont les octets sont là rend un chemin de vignette" do
    f = upload_with(name: "photo.jpg", type: "image/jpeg")

    assert f.representable?, "une image doit être représentable"
    assert_not_nil vault_thumbnail_path(f)
  end

  # Cas 1 — un type sans rendu possible. `nil` est ici le comportement JUSTE :
  # l'écran retombe sur l'icône de type, il ne montre pas une image cassée.
  test "une archive ne rend aucune vignette, et c'est normal" do
    f = upload_with(name: "nuage.laz", type: "application/octet-stream", bytes: "PK\x03\x04 pas une image".b)

    assert_not f.representable?
    assert_nil vault_thumbnail_path(f)
  end

  # Cas 1 bis — MESURÉ pour #873, et le résultat écarte une hypothèse.
  #
  # L'issue soupçonnait un `content_type` inexploitable posé à l'import
  # (« application/octet-stream » au lieu de « image/jpeg »), qui rendrait le
  # fichier non représentable. Ce n'est pas ce qui se passe : ActiveStorage
  # RÉ-IDENTIFIE le type au moment de l'attachement (`identify: true` par
  # défaut) à partir des octets réels, et écrase le type déclaré. Un import qui
  # déclare mal son type se corrige donc tout seul, pourvu que les octets soient
  # vrais.
  #
  # Conséquence pour le diagnostic : si une image du coffre n'a pas de vignette,
  # ce n'est pas parce que son type a été mal déclaré — c'est que ses OCTETS ne
  # sont pas ceux d'une image, ou qu'ils ne sont plus là. Ce test est le garde-
  # fou de cette conclusion : s'il devient rouge un jour, l'hypothèse écartée
  # redevient plausible.
  test "un type mal déclaré se corrige tout seul — ActiveStorage lit les octets" do
    f = upload_with(name: "photo.jpg", type: "application/octet-stream")

    assert_equal "image/jpeg", f.blob.content_type, "le type déclaré est écrasé par les octets"
    assert f.representable?
    assert_not_nil vault_thumbnail_path(f)
  end

  # Cas 3 — le blob existe en base, le fichier a disparu du service. Sans ce
  # garde-fou, l'`<img>` partirait chercher une représentation impossible et
  # répondrait 404 au lieu de laisser la place à l'icône.
  test "un blob dont les octets manquent du stockage ne rend aucune vignette" do
    f = upload_with(name: "photo.jpg", type: "image/jpeg")
    assert_not_nil vault_thumbnail_path(f), "témoin : la vignette existe tant que les octets sont là"

    f.blob.service.delete(f.blob.key)

    assert f.representable?, "le type reste représentable — seul le fichier manque"
    assert_nil vault_thumbnail_path(f)
  end

  test "un upload sans pièce jointe ne rend aucune vignette" do
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                             recordable: Upload.new, title: "vide")

    assert_nil vault_thumbnail_path(rec.recordable.file)
  end
end
