require "application_system_test_case"

# #1323 (ISC-1358→1361) — CRÉER LA FICHE QUI MANQUE SANS QUITTER L'ÉCRAN.
#
# Ce que seul un vrai navigateur peut prouver ici : que la modale s'OUVRE (le
# `<dialog>` natif ne s'ouvre que par JS, patron `modal` + `openOnConnect`), que
# la palette reste DERRIÈRE (on ne quitte ni l'URL de l'éditeur ni l'onglet), et
# que la ligne créée se voit à l'arrivée. L'intégration tient déjà le fond
# (catalogue, palette, trace, droits) ; le banc système tient le geste.
class ConceptioCatalogueTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Jardin-forêt catalogue", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @design.install_tool!(kind: "plan", name: "Plan", creator: @user)
  end

  test "une recherche sans résultat mène à la modale, et la fiche créée entre dans le tableur" do
    sign_in_as @user
    visit project_conception_editor_path(@design, tab: "palette")

    find("[data-testid=add-from-nursery]").click
    find("[data-testid=nursery-search]").set("Diospyros kaki")

    # Le mur d'avant : « aucun résultat », et rien. Désormais, la porte.
    assert_selector "[data-testid=nursery-create]", text: /Aucune fiche pour « Diospyros kaki »/
    find("[data-testid=nursery-create-species]").click

    # La modale s'ouvre DANS l'écran — la palette est toujours là, derrière.
    assert_selector "[data-testid=catalogue-modal]"
    assert_selector "[data-testid=palette-table]"
    assert_equal "Diospyros kaki", find("[data-testid=catalogue-latin-name]").value
    assert_equal "Diospyros", find("[data-testid=catalogue-genus]").value

    find("[data-testid=catalogue-common-name]").set("Plaqueminier")
    find("[data-testid=catalogue-submit]").click

    # Retour sur l'onglet Palette, même écran : la modale est partie, la ligne
    # neuve est là et se désigne toute seule.
    # Le nom commun vit dans un champ éditable (tableur vivant) : c'est le nom
    # LATIN qui se lit en texte sur la ligne.
    assert_selector "[data-testid=palette-row-new]", text: "Diospyros kaki"
    assert_no_selector "[data-testid=catalogue-modal]"
    assert_selector "[data-testid=palette-new-complete]"
    assert_equal project_conception_editor_path(@design), URI.parse(current_url).path,
      "on n'a jamais quitté l'écran de l'éditeur"

    species = Plant::Species.find_by!(latin_name: "Diospyros kaki")
    assert_equal "Diospyros", species.genus.latin_name
    assert_equal 1, @design.recordings.active.where(recordable_type: "PaletteItem").count
  end

  # ISC-1359 — LE REFUS NE DOIT PAS COÛTER L'ÉCRAN. Le formulaire vise `_top`
  # (le succès recharge la palette) : sans le Turbo Stream de refus, un 422
  # remplacerait la page entière et la modale serait perdue avec la saisie. Ce
  # banc est là pour ça — l'intégration ne voit pas ce que le navigateur fait
  # d'une réponse.
  test "un nom latin déjà pris laisse la modale ouverte et propose la fiche existante" do
    species = Plant::Species.create!(latin_name: "Zanthoxylum simulans", common_names_fr: "Poivrier de Sichuan",
                                    plant_type: "shrub")
    sign_in_as @user
    visit project_conception_editor_path(@design, tab: "palette")

    find("[data-testid=add-from-nursery]").click
    find("[data-testid=nursery-search]").set("Zanthoxylum simulans")
    assert_selector "[data-testid=nursery-result]"
    find("[data-testid=nursery-create-species]").click
    assert_selector "[data-testid=catalogue-modal]"
    find("[data-testid=catalogue-submit]").click

    assert_selector "[data-testid=catalogue-duplicate]", text: "Zanthoxylum simulans"
    assert_selector "[data-testid=catalogue-modal]", visible: :all
    assert_equal 1, Plant::Species.where(latin_name: "Zanthoxylum simulans").count

    # Et la sortie proposée fait le geste : l'existante rejoint la palette.
    find("[data-testid=catalogue-duplicate-add]").click
    assert_selector "[data-testid=palette-table]", text: "Zanthoxylum simulans"
    item = @design.recordings.active.where(recordable_type: "PaletteItem").sole.recordable
    assert_equal species.id, item.species_id
  end
end
