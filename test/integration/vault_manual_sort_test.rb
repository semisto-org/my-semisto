require "test_helper"

# « Sort manually » — la quatrième entrée de leur tri sur Docs & Files (V2).
#
# Deux décisions que le mot « manuellement » impose et qu'on peut rater :
#   • les quatre types se mêlent dans UNE liste. Ranger « à l'intérieur de son
#     type » n'est pas ranger.
#   • l'ordre est une DONNÉE du coffre, pas une préférence de lecture : rangé
#     par l'un, il vaut pour tous. D'où le serveur — là où « garder les dossiers
#     ouverts » reste dans le navigateur.
class VaultManualSortTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)
    @vault = @projet.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    @doc = item(Document.new, "Devis clôture")
    @dossier = item(Vault.new, "Archives")
    @lien = item(CloudLink.new(url: "https://exemple.test/plan"), "Plan cadastral")
  end

  test "le tri « rangés à la main » est offert" do
    get vault_path(@vault, ancienne: 1)
    assert_select "[data-testid=vault-sort] a", text: I18n.t("ui.docs_sort_manual")
  end

  test "en tri manuel, les types se mêlent dans une seule liste ordonnée" do
    ranger([ @lien, @doc, @dossier ])

    get vault_path(@vault, sort: "manual", ancienne: 1)
    assert_response :success

    # Borné à la LISTE : la barre groupée (ISC-154) nomme aussi les dossiers
    # dans son select de destination, en amont — un index sur le body entier
    # comparerait l'option du select, pas la rangée.
    corps = response.body[response.body.index("vault-list")..]
    assert corps.index("Plan cadastral") < corps.index("Devis clôture")
    assert corps.index("Devis clôture") < corps.index("Archives"),
      "un dossier rangé en dernier reste en dernier — sinon « manuellement » ne veut rien dire"
  end

  test "les autres tris gardent le regroupement par type" do
    ranger([ @lien, @doc, @dossier ])

    get vault_path(@vault, sort: "kind", ancienne: 1)
    corps = response.body[response.body.index("vault-list")..]
    assert corps.index("Archives") < corps.index("Devis clôture"),
      "le tri par type range les dossiers en tête, quel que soit l'ordre manuel"
  end

  test "ranger écrit l'ordre pour tout le monde" do
    patch reorder_vault_path(@vault), params: { ids: [ @lien.id, @doc.id, @dossier.id ] }
    assert_response :no_content

    assert_equal [ 0, 1, 2 ], [ @lien, @doc, @dossier ].map { |r| r.reload.position }
  end

  # Le bornage : un id glissé dans la requête ne doit pas déplacer un recording
  # d'un autre coffre.
  test "on ne range que ce qui est dans ce coffre" do
    autre_vault = @projet.install_tool!(kind: "vault", name: "Autre", creator: @user).root_recording
    etranger = Recording.compose!(bucket: @projet, creator: @user, parent: autre_vault,
                                  recordable: Document.new, title: "Ailleurs")
    etranger.update!(position: 42)

    patch reorder_vault_path(@vault), params: { ids: [ etranger.id, @doc.id ] }

    assert_equal 42, etranger.reload.position, "il n'appartient pas à ce coffre"
  end

  test "on ne range pas un coffre qu'on ne peut pas voir" do
    ferme = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            access: "invite_only", creator: users(:two))
    ferme.project_memberships.find_or_create_by!(user: users(:two))
    # #1170 — le décor est écrit par son membre ; ranger, en revanche, est refusé
    # au modèle à qui ne fait que lire : 403, plus 404.
    vault, dedans = ecrire_en_tant_que(users(:two)) do
      v = ferme.install_tool!(kind: "vault", name: "Docs", creator: users(:two)).root_recording
      [ v, Recording.compose!(bucket: ferme, creator: users(:two), parent: v,
                              recordable: Document.new, title: "Privé") ]
    end
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    patch reorder_vault_path(vault), params: { ids: [ dedans.id ] }
    assert_response :forbidden
    assert_nil dedans.reload.position
  end

  # #1177 — RÈGLE RENVERSÉE, et c'est le seul endroit de ce banc qui bouge.
  #
  # Jusqu'ici, une carte n'était traînable qu'en tri manuel : ailleurs, le
  # lâcher n'aurait eu nulle part où écrire l'ordre. Depuis que le glisser RANGE
  # dans un dossier, le lâcher a une destination dans les quatre tris — la
  # raison du refus a disparu, donc le refus aussi (ISC-1105).
  #
  # Ce qui reste vrai et que le reste du fichier prouve : le RÉORDONNANCEMENT,
  # lui, n'existe qu'en tri manuel. C'est le contrôleur qui le sait
  # (`manual-value`), plus l'attribut `draggable`.
  test "les cartes se traînent dans les quatre tris, l'ordre ne s'écrit qu'en manuel" do
    VaultOrdering::SORTS.each do |tri|
      get vault_path(@vault, sort: tri, ancienne: 1)
      assert_select "[data-testid=vault-item][draggable=true]", 3, "tri « #{tri} » : les lignes doivent être traînables"
    end

    get vault_path(@vault, sort: "manual", ancienne: 1)
    assert_select "[data-testid=vault-list][data-vault-drag-manual-value=true]", 1

    get vault_path(@vault, sort: "name", ancienne: 1)
    assert_select "[data-testid=vault-list][data-vault-drag-manual-value=false]", 1
    assert_select "[data-testid=vault-list][data-vault-drag-url-value]", 0,
      "sans tri manuel, il n'y a pas d'ordre à écrire"
  end

  # #1177 — LE DÉFAUT TROUVÉ EN CHEMIN, et la raison de ce banc.
  #
  # Un élément ne porte qu'UN `data-action` : quand une balise en écrit deux, le
  # parseur garde le PREMIER et jette l'autre, sans un mot. La carte de dossier
  # écrivait le sien juste après `drag_attrs`, si bien que le glisser mangeait
  # l'ouverture en place — silencieusement, et seulement en tri manuel, le seul
  # endroit où `draggable` était posé jusqu'ici. Rendre toutes les lignes
  # traînables l'aurait rendu permanent. Prouvé au navigateur d'abord (le dossier
  # s'ouvrait sur du vide), épinglé ici pour qu'il ne revienne pas.
  test "la ligne de dossier n'écrit qu'un seul data-action, qui porte les deux gestes" do
    get vault_path(@vault, sort: "manual", ancienne: 1)

    # La balise OUVRANTE, telle qu'elle part sur le fil — pas l'arbre analysé :
    # Nokogiri dédoublonne les attributs exactement comme le navigateur, donc il
    # montrerait un seul `data-action` même quand le gabarit en écrit deux. Le
    # motif respecte les guillemets : une valeur d'action contient un `>` (`->`),
    # qu'un `[^>]*` naïf prendrait pour la fin de la balise.
    ouvrante = response.body.scan(/<details(?:[^>"']|"[^"]*"|'[^']*')*>/)
                            .find { |t| t.include?("data-kind=\"folder\"") }
    assert ouvrante, "la carte de dossier doit être rendue"
    assert_equal 1, ouvrante.scan(/\bdata-action=/).size, "un seul data-action, sinon l'un des deux est jeté"
    assert_includes ouvrante, "toggle-&gt;folder-expand#toggled"
    assert_includes ouvrante, "dragstart-&gt;vault-drag#start"
  end

  # Un élément jamais rangé passe après ceux qui l'ont été, plutôt que de
  # remonter en tête sur une position nulle.
  test "ce qui n'a jamais été rangé attend à la fin" do
    ranger([ @doc, @dossier ])
    neuf = item(Document.new, "Arrivé après")

    get vault_path(@vault, sort: "manual", ancienne: 1)
    corps = response.body
    assert corps.index("Devis clôture") < corps.index("Arrivé après")
    assert corps.index("Archives") < corps.index("Arrivé après")
    assert_nil neuf.reload.position
  end

  private

  def item(recordable, titre)
    Recording.compose!(bucket: @projet, creator: @user, parent: @vault, recordable: recordable, title: titre)
  end

  def ranger(recordings)
    recordings.each_with_index { |r, i| r.update!(position: i) }
  end
end
