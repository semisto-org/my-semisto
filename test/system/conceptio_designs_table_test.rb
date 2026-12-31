require "application_system_test_case"

# ISC-954 (#1060) — LA LIGNE SE LIT ET S'UTILISE, SUR DESKTOP COMME SUR MOBILE.
#
# Deux questions que seul un navigateur peut trancher :
#
#   1. Le champ « prochaine étape » vit DANS la ligne. Un `<tr>` rendu cliquable
#      — ou un tableau dont la mise en page écraserait le champ — volerait le
#      clic destiné à l'écriture. On écrit donc pour de vrai, depuis la ligne,
#      et on relit après rechargement.
#
#   2. À 390 px, le tableau à neuf colonnes ne tient pas : il doit défiler DANS
#      son conteneur, et le DOCUMENT ne doit pas bouger. L'oracle est `scrollX`
#      sur le document — pas une inspection de classes CSS, qui dirait seulement
#      ce qu'on a écrit. Le 390 px se mesure par ÉMULATION CDP : `resize_window`
#      ment sous 500 px (piège connu du dépôt), et une mesure qui ment vaut moins
#      que pas de mesure du tout.
class ConceptioDesignsTableSystemTest < ApplicationSystemTestCase
  # Dix chantiers, avec des chiffres et des noms de VRAIE réunion : à deux lignes
  # vides, ni la lisibilité ni le débordement ne se mesurent — et une capture de
  # dix lignes à zéro ne prouve rien de ce que l'écran doit rendre lisible.
  DECOR = [
    [ "Beauvechain",      "pre_design",       8_200, "Wendy Wilmotte",  "Wendy chiffre la strate arbustive" ],
    [ "Chiny",            "detailed_design", 14_500, "Marc Deville",     "Envoyer le plan détaillé avant vendredi" ],
    [ "Genappe",          "implementation",   3_400, "Anne Lemaire",   "Commander les plants à la pépinière" ],
    [ "Havelange",        "detailed_design",   950,  "Luc Pinchart",      "Caler la visite de calage d'échelle" ],
    [ "Jodoigne",         "pre_design",       6_100, "Sophie Renard",  "" ],
    [ "Louvain-la-Neuve", "implementation",  21_000, "Karim Belhadj",  "Replanifier la journée de plantation" ],
    [ "Marche-en-Famenne", "completed",       5_600, "Julie Dethier",    "Passer en co-gestion au printemps" ],
    [ "Nivelles",         "pre_design",      12_300, "Pierre Gobert",   "Relancer pour l'analyse de sol" ],
    [ "Rochefort",        "detailed_design", 33_000, "Claire Noel",    "Arbitrer les densités de la canopée" ],
    [ "Yvoir",            "implementation",   1_800, "Michel Brasseur",   "Livrer le paillage" ]
  ].freeze

  # LA VALEUR QU'ON ÉCRIT, ET QUE LE DÉCOR NE PORTE PAS (#1362). Le banc écrivait
  # « Wendy chiffre la strate arbustive » — la chaîne que le décor pose déjà sur
  # Beauvechain. Ses trois assertions étaient donc vraies AVANT le geste : champ
  # débranché, formulaire cassé, `requestSubmit` muet, le banc restait vert (3,26 s,
  # sans même atteindre le seuil d'`attendre_en_base!`). Une valeur qui n'existe
  # nulle part dans le décor ne peut arriver en base et à l'écran que par l'écriture.
  ETAPE_ECRITE = "Wendy recompte la strate arbustive — écrit par ISC-954"

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)
    pole = Pole.create!(hub: @hub, canonical_key: "design_lab", label: "Design Lab")
    species = Plant::Species.create!(latin_name: "Ribes nigrum", plant_type: "shrub")

    @chantiers = DECOR.each_with_index.map do |(name, phase, surface, bearer, step), i|
      design = Project.create!(hub: @hub, name: name, kind: "design", creator: @user,
                               access: "all_access", design_phase: phase, design_area_m2: surface,
                               design_next_step: step, pole: pole)
      first_name, family = bearer.split(" ", 2)
      design.project_holders.create!(contact: Contact.create!(hub: @hub, first_name: first_name, last_name: family))
      garnir!(design, species, i)
      design
    end
  end

  # Espèces, part cataloguée, prévu, composé et heures — les cinq chiffres de la
  # ligne. Ils varient d'une ligne à l'autre : une colonne qui répète le même
  # nombre ne dit rien de ce qu'on cherche à lire en la descendant.
  def garnir!(design, species, i)
    concept = design.install_tool!(kind: "plan", creator: @user).root_recording
    concept.recordable.update!(width_m: 40, height_m: 25)

    items = (1 + i % 5).times.map do |n|
      attached = n.even? # une part seulement est rattachée au catalogue
      Recording.compose!(bucket: design, creator: @user, title: "Specimen #{n}",
                         recordable: PaletteItem.new(name: "Specimen #{n}", strata: "shrub",
                                                     species_id: (species.id if attached),
                                                     quantity: 7 * (n + 1) + i))
    end
    patch = Recording.compose!(bucket: design, creator: @user, parent: concept, title: "Verger",
                               recordable: Patch.new(name: "Verger", vertices: [ [ 0.1, 0.1 ], [ 0.6, 0.1 ], [ 0.6, 0.6 ], [ 0.1, 0.6 ] ]))
    Recording.compose!(bucket: design, creator: @user, parent: patch, title: nil,
                       recordable: PatchItem.new(palette_item: items.first.recordable, quantity: 3 * (i + 1)))
    Recording.compose!(bucket: design, creator: @user, title: "Relevé",
                       recordable: Timesheet.new(user: @user, worked_on: Date.new(2026, 8, 1), hours: 1.5 * (i + 1)))
  end

  test "ISC-954 : la prochaine étape s'écrit depuis une ligne du tableau et survit au rechargement" do
    target = @chantiers.min_by(&:name) # le tableau est alphabétique
    sign_in_as @user
    visit conceptio_designs_path

    assert_selector "[data-testid=designs-table] [data-testid=design-row]", count: 10
    assert_equal target.name, premiere_ligne.find("[data-testid=design-row-link]").text

    # #1350 — la ligne n'est plus tenue en variable d'un geste à l'autre : chaque
    # geste refait `first(…)` DANS son bloc de reprise.
    # L'état de départ, mesuré et non supposé : si le décor portait déjà la valeur
    # qu'on s'apprête à écrire, tout ce qui suit serait vrai sans le geste (#1362).
    refute_equal ETAPE_ECRITE, premiere_ligne.find("[data-testid=next-step-input]").value,
      "le décor porte déjà la valeur écrite : le banc redeviendrait tautologique"
    refute_equal ETAPE_ECRITE, target.design_next_step

    saisir_prochaine_etape! ETAPE_ECRITE
    js_submit_dans "[data-testid=next-step-save]"

    attendre_en_base!("la prochaine étape n'a pas atterri") do
      target.reload.design_next_step == ETAPE_ECRITE
    end
    visit conceptio_designs_path
    assert_equal ETAPE_ECRITE,
                 first("[data-testid=design-row] [data-testid=next-step-input]").value
  end

  test "ISC-954 : à 390 px c'est le CONTENEUR qui défile, jamais le document" do
    sign_in_as @user
    visit conceptio_designs_path
    assert_selector "[data-testid=designs-table]"

    en_mobile do |viewport|
      assert_equal 390, viewport, "le viewport doit vraiment faire 390 px, sinon la mesure ment"
      assert_selector "[data-testid=designs-table]"

      statement = page.evaluate_script(<<~JS)
        (() => {
          const table = document.querySelector('[data-testid=designs-table]')
          const boite = table.parentElement
          const s = getComputedStyle(boite)
          window.scrollTo(99999, 0) // on POUSSE le document : s'il peut bouger, il bougera
          return {
            documentScrollX: Math.round(window.scrollX),
            documentLargeur: Math.round(document.documentElement.scrollWidth),
            viewport: Math.round(document.documentElement.clientWidth),
            boiteOverflowX: s.overflowX,
            boiteDefile: boite.scrollWidth > boite.clientWidth + 1,
            nomLisible: Math.round(table.querySelector('[data-testid=design-row-link]')
                                        .getBoundingClientRect().width)
          }
        })()
      JS

      assert_equal 0, statement["documentScrollX"],
        "le document ne doit pas défiler horizontalement — c'est le conteneur du tableau qui défile"
      assert_operator statement["documentLargeur"], :<=, statement["viewport"] + 1,
        "le tableau pousse le document : le conteneur ne le contient pas"
      assert_equal "auto", statement["boiteOverflowX"], "le conteneur doit pouvoir défiler à 390 px"
      assert statement["boiteDefile"],
        "à 390 px les neuf colonnes ne tiennent pas : le conteneur doit vraiment avoir de quoi défiler"
      assert_operator statement["nomLisible"], :>, 80,
        "la colonne du nom doit rester lisible — un nom écrasé à quelques pixels ne se lit pas"
    end
  end

  test "captures du tableau, 1440 et 390" do
    sign_in_as @user
    visit conceptio_designs_path
    assert_selector "[data-testid=design-row]", count: 10

    folder = Rails.root.join("tmp/screenshots")
    FileUtils.mkdir_p(folder)
    page.driver.browser.manage.window.resize_to(1440, 1100)
    assert_selector "[data-testid=designs-table]"
    puts "SHOT desktop: #{page.save_screenshot(folder.join('1060-projets-tableau-1440.png').to_s)}"

    en_mobile do |viewport|
      assert_equal 390, viewport
      assert_selector "[data-testid=designs-table]"
      puts "SHOT mobile: #{page.save_screenshot(folder.join('1060-projets-tableau-390.png').to_s)}"
    end
  end

  private

  # Le tableau est alphabétique et le sujet de ce banc est sa PREMIÈRE ligne :
  # on la redemande à chaque geste plutôt que de la garder (#1350).
  def premiere_ligne = first("[data-testid=design-row]")

  # `js_fill` du socle passe par `find_field` et cherche dans la PAGE ; ici le
  # champ n'a que son testid, et dix lignes le portent. Le geste reste écrit ici,
  # mais sous la reprise PARTAGÉE, `find` compris.
  def saisir_prochaine_etape!(text)
    sur_le_noeud_vivant!("prochaine étape de la première ligne") do
      page.execute_script(
        "arguments[0].value = arguments[1]; arguments[0].dispatchEvent(new Event('input', {bubbles: true}))",
        premiere_ligne.find("[data-testid=next-step-input]").native, text
      )
    end
  end

  # `js_submit` du socle cherche le bouton dans la PAGE ; ici il faut celui de
  # CETTE ligne — dix formulaires portent le même testid. Un seul geste à effet
  # sous l'enveloppe (ISC-1433).
  def js_submit_dans(selector)
    sur_le_noeud_vivant!("js_submit #{selector} dans la première ligne") do
      el = premiere_ligne.find(selector, visible: :all)
      page.execute_script("arguments[0].form.requestSubmit(arguments[0])", el.native)
    end
  end
end
