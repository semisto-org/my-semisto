require "test_helper"

# ISC-953→955 (#1060) — L'ÉCRAN « PROJETS » SE LIT EN TABLEAU.
#
# Depuis #1059 la lentille montre les trente-sept chantiers design du hub, et
# c'est l'écran qu'on ouvre en réunion opérationnelle. Trente-sept cartes sur une
# grille de trois colonnes, chacune portant huit chiffres à des positions qui
# glissent selon la longueur du nom et la présence des porteurs, ne se comparent
# pas : on les lit trente-sept fois. Le tableau met les mêmes informations sur
# une grille où l'œil descend une colonne.
#
# CE QUE CE BANC TIENT, ET POURQUOI IL LE TIENT AINSI :
#   ISC-953 — le tableau porte EXACTEMENT les informations de la carte, aucune de
#             moins. La preuve n'est pas « le tableau s'affiche » : c'est la
#             lecture, cellule par cellule, des huit chiffres d'un chantier
#             réellement garni — un tableau vide passerait n'importe quelle
#             assertion de présence.
#   ISC-954 — le NOM est le lien, la LIGNE ne l'est pas : le champ « prochaine
#             étape » vit dans la ligne, et un clic pour écrire ne doit pas
#             naviguer. Un `href` (ou un `data-action`) posé sur le `<tr>` est
#             exactement le défaut qu'on refuse ; il se lit dans le HTML rendu.
#   ISC-955 — les testids disent ce qu'ils désignent : plus une seule `card-*`
#             sur un écran qui n'a plus de carte.
class ConceptioDesignsTableTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")

    @pole = Pole.create!(hub: @hub, canonical_key: "design_lab", label: "Design Lab")
    @worksite = Project.create!(hub: @hub, name: "Beauvechain", kind: "design", creator: @user,
                                access: "all_access", design_phase: "detailed_design",
                                design_area_m2: 8200, design_next_step: "Valider la palette avec Wendy",
                                pole: @pole)
    contact = Contact.create!(hub: @hub, first_name: "Wendy", last_name: "Wilmotte")
    @worksite.project_holders.create!(contact: contact)
    fill_in_data!(@worksite)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── ISC-953 — la forme, et TOUT ce qu'elle porte ───────────────────────────

  test "ISC-953 : l'écran rend un tableau, plus une grille de cartes" do
    get conceptio_designs_path
    assert_response :success

    assert_select "[data-testid=designs-table]", count: 1
    assert_select "table[data-testid=designs-table] tbody [data-testid=design-row]", count: 1
    # La grille de cartes a bien disparu — pas seulement le tableau qui s'ajoute.
    assert_select "[data-testid=design-card]", count: 0
    assert_select "[data-testid=design-list]", count: 0
  end

  test "ISC-953 : les neuf colonnes annoncées sont là, dans l'ordre" do
    get conceptio_designs_path
    headers = css_select("[data-testid=designs-table] thead th").map { |th| th.text.strip }
    assert_equal [ "Chantier", "Phase", "Porteurs", "Pôle", "Espèces", "Plants", "Heures",
                   "Surface", "Prochaine étape" ], headers
  end

  test "ISC-953 : la ligne porte les huit informations de la carte, aucune de moins" do
    get conceptio_designs_path

    assert_select "[data-testid=design-row-link]", text: "Beauvechain"
    assert_select "[data-testid=design-row-link][href=?]", project_conception_path(@worksite)
    assert_select "[data-testid=row-phase]", text: "Design détaillé"
    assert_select "[data-testid=row-holders]", text: "Wendy WILMOTTE" # #1176 (ISC-1104)
    assert_select "[data-testid=row-pole]", text: "Design Lab"
    assert_select "[data-testid=row-species]", text: "3"
    assert_select "[data-testid=row-catalogued]", text: "2/3"
    assert_select "[data-testid=row-plants]", text: "12"
    assert_select "[data-testid=row-planned]", text: "30 prévus"
    assert_select "[data-testid=row-hours]", text: "4,5 h"
    assert_select "[data-testid=row-area]", text: "0,82 ha"
    assert_select "[data-testid=next-step-input][value=?]", "Valider la palette avec Wendy"
  end

  # Le rail SITUE le chantier dans le cycle — c'est ce qu'on regarde en réunion,
  # et c'est ce que le badge seul ne dit pas. Sept segments le jour où une phase
  # s'ajoute (#1061) : il se dérive de la constante, il n'est pas recopié.
  test "ISC-953 : le rail de phase reste, un par ligne, dérivé de la constante" do
    get conceptio_designs_path
    assert_select "[data-testid=design-row] [data-testid=phase-rail]", count: 1
    assert_select "[data-testid=phase-rail] span", count: Project::DESIGN_PHASES.size
  end

  test "ISC-953 : l'ordre reste alphabétique, et les chips de phase filtrent encore" do
    Project.create!(hub: @hub, name: "Andenne", kind: "design", creator: @user,
                    access: "all_access", design_phase: "implementation")
    get conceptio_designs_path
    assert_equal [ "Andenne", "Beauvechain" ],
                 css_select("[data-testid=design-row-link]").map { |a| a.text.strip }
    assert_select "[data-testid=phase-chip-all]", text: /2/

    get conceptio_designs_path(phase: "implementation")
    assert_select "[data-testid=design-row]", count: 1
    assert_select "[data-testid=design-row-link]", text: "Andenne"
    # Les compteurs des chips se calculent AVANT le filtre : le retour reste offert.
    assert_select "[data-testid=phase-chip-all]", text: /2/
  end

  # Les colonnes muettes de la carte le restent : une palette vide n'écrit pas
  # « 0/0 », un prévu non saisi n'écrit pas « 0 prévus ». Le tiret est la lecture
  # d'une cellule sans valeur — pas un zéro qui se lirait comme une mesure.
  test "ISC-953 : un chantier nu écrit des tirets, pas des zéros inventés" do
    bare = Project.create!(hub: @hub, name: "Andenne", kind: "design", creator: @user,
                         access: "all_access", design_phase: "pre_design")
    get conceptio_designs_path(phase: "pre_design")

    assert_select "[data-testid=design-row]", count: 1
    assert_select "[data-testid=row-holders]", text: "–"
    assert_select "[data-testid=row-pole]", text: "–"
    assert_select "[data-testid=row-area]", text: "–"
    assert_select "[data-testid=row-species]", text: "0"
    assert_select "[data-testid=row-catalogued]", count: 0
    assert_select "[data-testid=row-planned]", count: 0
    assert_equal "pre_design", bare.design_phase
  end

  test "ISC-953 : l'état vide reste celui d'avant" do
    @worksite.update!(design_phase: "reception") # il repasse en demande : plus rien à suivre
    get conceptio_designs_path
    assert_select "[data-testid=designs-table]", count: 0
    assert_select "[data-testid=designs-empty]", count: 1
  end

  # ── ISC-954 — la ligne se lit et s'utilise ─────────────────────────────────

  test "ISC-954 : le nom est le lien, la LIGNE entière ne l'est pas" do
    get conceptio_designs_path
    row = css_select("[data-testid=design-row]").first

    assert_nil row["href"], "un <tr> cliquable volerait le clic destiné au champ « prochaine étape »"
    assert_nil row["data-action"]
    assert_nil row["onclick"]
    # Le seul lien de la ligne est celui du nom.
    assert_equal 1, row.css("a").size
    assert_equal "design-row-link", row.css("a").first["data-testid"]
  end

  test "ISC-954 : le conteneur défile horizontalement, et rien qui s'ouvre ne vit dedans" do
    get conceptio_designs_path
    container = css_select("[data-testid=designs-table]").first.parent

    assert_includes container["class"].split, "overflow-x-auto",
      "sans lui, le tableau pousse le document à 390 px"
    # #1053 — `overflow-x: auto` force le rognage vertical : un menu déroulant
    # posé ici serait tranché par le bord de la boîte. Aucun aujourd'hui, et ce
    # banc est ce qui empêchera d'en poser un demain sans y penser.
    assert_empty container.css("[data-controller~=disclosure], details, [role=menu]"),
      "un menu déroulant dans un conteneur à défilement se fait rogner (#1053) — le poser HORS du conteneur"
  end

  test "ISC-954 : la prochaine étape s'écrit depuis une ligne et revient à la liste" do
    patch project_design_path(@worksite, return_to: "designs"),
          params: { project: { design_next_step: "Wendy chiffre la strate arbustive" } }
    assert_redirected_to conceptio_designs_path
    assert_equal "Wendy chiffre la strate arbustive", @worksite.reload.design_next_step

    follow_redirect!
    assert_select "[data-testid=design-row] [data-testid=next-step-input][value=?]",
                  "Wendy chiffre la strate arbustive"
  end

  # ── ISC-955 — les testids disent ce qu'ils désignent ───────────────────────

  test "ISC-955 : plus une seule `card-*` sur un écran qui n'a plus de carte" do
    get conceptio_designs_path
    leftovers = css_select("[data-testid]").map { |n| n["data-testid"] }
                                        .select { |t| t.start_with?("card-") || t.include?("design-card") }
    assert_empty leftovers,
      "garder un nom de carte sur un tableau ment au prochain lecteur (ISC-955)"
  end

  private

  # Un chantier avec de VRAIS chiffres : trois espèces dont deux rattachées au
  # catalogue, douze plants composés, trente prévus, quatre heures et demie
  # pointées. Sans eux, « le tableau s'affiche » ne prouverait rien.
  def fill_in_data!(design)
    concept = design.install_tool!(kind: "plan", creator: @user).root_recording
    concept.recordable.update!(width_m: 40, height_m: 25)

    species = Plant::Species.create!(latin_name: "Ribes nigrum #{design.id}", plant_type: "shrub")
    items = [
      PaletteItem.new(name: "Cassissier", strata: "shrub", species_id: species.id, quantity: 10),
      PaletteItem.new(name: "Pommier", strata: "canopy", species_id: species.id, quantity: 12),
      PaletteItem.new(name: "Consoude", strata: "herbaceous", quantity: 8) # non rattachée : 2/3
    ].map { |item| Recording.compose!(bucket: design, creator: @user, recordable: item, title: item.name) }

    patch = Recording.compose!(bucket: design, creator: @user, parent: concept,
                               recordable: Patch.new(name: "Verger", vertices: [ [ 0.1, 0.1 ], [ 0.6, 0.1 ], [ 0.6, 0.6 ], [ 0.1, 0.6 ] ]),
                               title: "Verger")
    Recording.compose!(bucket: design, creator: @user, parent: patch,
                       recordable: PatchItem.new(palette_item: items.first.recordable, quantity: 12),
                       title: nil)
    Recording.compose!(bucket: design, creator: @user,
                       recordable: Timesheet.new(user: @user, worked_on: Date.new(2026, 8, 1), hours: 4.5),
                       title: "Relevé")
  end
end
