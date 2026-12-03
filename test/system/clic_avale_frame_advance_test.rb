require "application_system_test_case"

# #1367 — LE CLIC AVALÉ APRÈS UN FILTRAGE EN FRAME « ADVANCE ».
#
# Une personne filtre une liste, clique aussitôt sur un lien qui quitte la page,
# et rien ne se passe. Elle reclique, et se croit maladroite : ni erreur, ni
# trace console. La cause est dans Turbo (2.0.23) — la visite Drive DIFFÉRÉE
# qu'une frame `turbo_action: "advance"` lance après son rendu commence par
# `Navigator#stop()`, qui annule la navigation en vol. Toute la mécanique est
# écrite dans `app/javascript/frame_visit_guard.js`.
#
# CE BANC NE CLIQUE PAS VITE EN ESPÉRANT TOMBER DEDANS. La fenêtre mesurée fait
# ~130 ms, et un banc qui parierait sur la vitesse de la machine serait vert la
# moitié du temps pour la mauvaise raison. Le décor de socle
# (`armer_la_collision_de_visite_de_frame!`) IMPOSE l'ordre : il gare la visite
# différée, le banc attend qu'elle soit garée, clique, et le décor la relâche sur
# le `turbo:visit` du clic — dans une microtâche, donc avant que la réponse du
# clic ait pu revenir. La collision est certaine.
#
# DEUX ÉCRANS, ET C'EST LE POINT. Le dépôt compte HUIT gabarits en
# `turbo_action: "advance"` (`rg 'turbo_action: "advance"' app/views
# app/helpers`). Le garde vit dans le socle JS, donc il les couvre tous d'un
# coup ; deux gabarits sans un mot de code spécifique à l'un ou à l'autre en sont
# la démonstration — Contacto (liste des contacts) et Planto (tableur Espèces).
class ClicAvaleFrameAdvanceTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @hub = @admin.memberships.order(:created_at, :id).first.hub
  end

  test "Contacto — un lien pleine page cliqué pendant la navigation de la frame n'est pas avalé" do
    InterfaceGrant.create!(user: @admin, interface: "contacto", hub: @hub)
    # Le switch Personnes / Organisations navigue pleine page : c'est le filtre
    # d'étiquette, lui dans la frame « advance », qui ouvre la fenêtre.
    @hub.contacts.create!(kind: "person", first_name: "Nadia", last_name: "Verte").tags << @hub.tags.create!(name: "bénévole")
    @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin",
                          email: "lea.martin1367@example.com")
    @hub.contacts.create!(kind: "person", first_name: "Karim", last_name: "Bensalah",
                          email: "karim1367@example.com")

    sign_in_as @admin
    visit contacto_contacts_path
    assert_selector "[data-testid=contact-row]", count: 3

    armer_la_collision_de_visite_de_frame!

    # Filtre Étiquette = bénévole : la frame « advance » navigue, l'URL avance,
    # puis Turbo propose sa visite différée — que le décor gare.
    select "bénévole", from: "tag_id"
    assert_selector "[data-testid=contact-row]", count: 1
    attendre_la_visite_de_frame_garee!

    # Le clic part MAINTENANT, avec la visite différée sur le pas de la porte.
    click_link I18n.t("ui.contacts_clear_filters")

    # Sans le garde, la visite différée annule ce clic : la page reste sur l'URL
    # filtrée et sa ligne unique.
    assert_selector "[data-testid=contact-row]", count: 3
    refute_includes page.current_url, "tag_id=",
                    "la navigation du clic a été annulée : l'URL est restée celle de la frame filtrée"

    # Le vert ne vaut que si la collision a eu lieu : on l'asserte.
    assert_operator collision_de_visite_de_frame[:liberees], :>=, 1,
                    "aucune visite différée n'a été relâchée sur la navigation du clic — " \
                    "le banc n'a rien éprouvé"
  end

  test "Planto — le même défaut sur un autre gabarit, réglé par le même garde de socle" do
    InterfaceGrant.create!(user: @admin, interface: "planto")
    prunus = Plant::Genus.create!(latin_name: "Prunus", common_name: "Prunier")
    corylus = Plant::Genus.create!(latin_name: "Corylus", common_name: "Noisetier")
    Plant::Species.create!(genus: prunus, latin_name: "Prunus avium", common_names_fr: "Merisier",
                           plant_type: "tree", strate: "canopy")
    Plant::Species.create!(genus: corylus, latin_name: "Corylus avellana",
                           common_names_fr: "Noisetier commun", plant_type: "shrub", strate: "shrub")

    sign_in_as @admin
    visit planto_species_index_path
    assert_selector "[data-testid=planto-grid]"
    assert_text "Corylus avellana"

    armer_la_collision_de_visite_de_frame!

    # Filtre par genre : le formulaire cible `planto-results`, frame « advance ».
    select "Prunus", from: "genus_id"
    assert_no_text "Corylus avellana"
    attendre_la_visite_de_frame_garee!

    # Une pastille de la barre d'onglets — hors frame, navigation pleine page.
    find("[data-testid=tab-genera]").click

    # L'oracle d'ARRIVÉE, et il doit appartenir à la page d'après : l'onglet
    # Genres porte `aria-current="page"` une fois qu'on y est. Lire l'URL sans
    # cette attente reviendrait à la lire avant la fin de la navigation — le
    # banc rougirait alors sur sa propre précipitation, pas sur le défaut.
    assert_selector "[data-testid=tab-genera][aria-current=page]"
    assert_text "Noisetier"
    refute_includes page.current_url, "genus_id=",
                    "la navigation du clic a été annulée : l'URL est restée celle de la frame filtrée"
    assert_operator collision_de_visite_de_frame[:liberees], :>=, 1,
                    "aucune visite différée n'a été relâchée sur la navigation du clic — " \
                    "le banc n'a rien éprouvé"
  end

  # LE REVERS DE LA PARADE, et il compte autant que l'endroit. Supprimer purement
  # et simplement la visite différée fermerait la fenêtre aussi — et casserait ce
  # qu'elle fait : enregistrer dans la session l'état de la page filtrée, dont
  # vivent le retour arrière et le rechargement. Ce banc-ci tient cette garantie.
  # Sans navigation concurrente, la visite différée DOIT partir, et le garde ne
  # doit RIEN sauter.
  test "sans navigation concurrente, la visite différée de la frame part comme avant" do
    InterfaceGrant.create!(user: @admin, interface: "contacto", hub: @hub)
    # Le switch Personnes / Organisations navigue pleine page : c'est le filtre
    # d'étiquette, lui dans la frame « advance », qui ouvre la fenêtre.
    @hub.contacts.create!(kind: "person", first_name: "Nadia", last_name: "Verte").tags << @hub.tags.create!(name: "bénévole")
    @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin",
                          email: "lea.martin1367b@example.com")

    sign_in_as @admin
    visit contacto_contacts_path
    assert_selector "[data-testid=contact-row]", count: 2

    page.execute_script(<<~JS)
      window.visitesObservees = []
      addEventListener("turbo:visit", function (e) { window.visitesObservees.push(e.detail.url) })
    JS

    select "bénévole", from: "tag_id"
    assert_selector "[data-testid=contact-row]", count: 1

    attendre_en_base!("la visite différée de la frame n'est jamais partie : la parade ne doit pas " \
                      "la supprimer, seulement la faire céder à une navigation en vol") do
      page.evaluate_script("window.visitesObservees").any? { |url| url.to_s.include?("tag_id=") }
    end

    assert_equal 0, page.evaluate_script("window.Turbo.session.gardeDeVisiteDeFrame.sautees"),
                 "le garde a sauté une visite différée alors qu'aucune navigation ne lui disputait la place"
  end
end
