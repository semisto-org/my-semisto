require "application_system_test_case"

# Filtre de l'annuaire PAR COMPÉTENCE (client-side, sans rechargement) :
#   • clic sur un tag de carte → n'affiche que les membres portant la compétence,
#     pastille « filtre actif » retirable, aria-pressed synchronisé ;
#   • combinable ET avec la recherche texte existante ;
#   • barre « compétences populaires » → même filtre ;
#   • retrait du filtre → l'annuaire complet revient ;
#   • la carte Leaflet se filtre AUSSI (épingles hors compétence masquées).
# Captures desktop + mobile jointes à la PR (dossier directory-skill-filter/).
class MySemistoDirectorySkillFilterTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  setup do
    @user = users(:one)
    @hub  = hubs(:wallonie)

    # Compétences pensées pour le filtrage : 'greffe' → Amandine+Farid ;
    # 'design' → Amandine+Bruno ; 'cartographie' → Bruno seul.
    @amandine = member("Amandine Dubois", city: "Namur", bio: "Jardinière-forêt.",
                       expertise: %w[permaculture greffe design animation], lat: 50.4674, lng: 4.8720)
    @bruno = member("Bruno Lefèvre", city: "Liège", bio: "Designer de jardins-forêts.",
                    expertise: %w[design cartographie], lat: 50.6402, lng: 5.5713)
    @chloe = member("Chloé Petit", city: "Dinant", bio: "Animatrice.", expertise: %w[animation])
    @farid = member("Farid Benali", city: "Namur", bio: "Arboriculteur.", expertise: %w[taille greffe])
  end

  def member(name, city:, bio:, expertise:, lat: nil, lng: nil)
    # portal_enabled: le membre connecté doit pouvoir vérifier son lien (opt-in P.0).
    Member.create!(email: "#{name.parameterize}@example.com", name: name, locale: "fr",
                   visible_in_directory: true, portal_enabled: true, city: city, bio: bio,
                   expertise: expertise, latitude: lat, longitude: lng)
      .tap { |m| m.member_enrollments.create!(hub: hubs(:wallonie)) } # gate ASBL #355 (#696)
  end

  def sign_in_portal(member = @amandine)
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(member))
  end

  # Clique le tag `skill` DANS la carte du membre nommé (sélecteur précis par
  # data-skill → jamais ambigu avec la barre populaire ou une autre carte).
  def click_card_skill(member_name, skill)
    card = find("[data-testid=dir-card]", text: member_name)
    within(card) { find("button[data-skill='#{skill}']").click }
  end

  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  test "clicking a card skill tag filters the list, shows a removable pill, and clearing restores it" do
    sign_in_portal
    visit my_semisto_directory_path
    assert_text "Amandine Dubois"
    assert_text "Farid Benali"
    assert_text "Bruno Lefèvre"

    # Clic sur le tag 'greffe' de la carte d'Amandine → Amandine + Farid seuls.
    click_card_skill("Amandine Dubois", "greffe")

    assert_selector "[data-testid=dir-active-filter]"
    within "[data-testid=dir-active-filter]" do
      assert_text "Compétence :"
      assert_text "greffe"
    end
    assert_selector "button[data-skill='greffe'][aria-pressed='true']", minimum: 1
    assert_text "Amandine Dubois"
    assert_text "Farid Benali"
    assert_no_text "Bruno Lefèvre" # design/cartographie → masqué
    assert_no_text "Chloé Petit"   # animation → masqué

    freeze_animations
    screenshot_responsive "directory-skill-filter-liste-filtree"

    # Retrait du filtre (clic sur la pastille) → l'annuaire complet revient.
    find("[data-testid=dir-filter-clear]").click
    assert_no_selector "[data-testid=dir-active-filter]"
    assert_text "Bruno Lefèvre"
    assert_text "Chloé Petit"
    assert_selector "button[data-skill='greffe'][aria-pressed='false']", minimum: 1
  end

  test "the skill filter combines with the existing text search (AND)" do
    sign_in_portal
    visit my_semisto_directory_path

    click_card_skill("Amandine Dubois", "greffe")        # Amandine + Farid
    find("[data-testid=dir-search]").set("farid")         # ET recherche → Farid seul

    # Assertions SCOPÉES aux cartes : Amandine est la membre connectée → son nom
    # apparaît aussi dans le shell (hors annuaire), d'où le scope [data-testid=dir-card].
    assert_selector "[data-testid=dir-card]", text: "Farid Benali"
    assert_no_selector "[data-testid=dir-card]", text: "Amandine Dubois"
    assert_no_selector "[data-testid=dir-card]", text: "Bruno Lefèvre"

    # On retire le texte : le filtre compétence 'greffe' reste actif (Amandine revient).
    find("[data-testid=dir-search]").set("")
    assert_selector "[data-testid=dir-card]", text: "Amandine Dubois"
    assert_selector "[data-testid=dir-card]", text: "Farid Benali"
    assert_no_selector "[data-testid=dir-card]", text: "Bruno Lefèvre"
  end

  test "the popular skills bar applies the same filter" do
    sign_in_portal
    visit my_semisto_directory_path

    within "[data-testid=dir-popular-skills]" do
      find("button[data-skill='design']").click # design → Amandine + Bruno
    end

    assert_text "Amandine Dubois"
    assert_text "Bruno Lefèvre"
    assert_no_text "Farid Benali" # taille/greffe → masqué
    assert_no_text "Chloé Petit"
    assert_selector "[data-testid=dir-active-filter]"
  end

  test "the Leaflet map hides pins outside the active skill" do
    sign_in_portal
    visit my_semisto_directory_path

    # 'greffe' actif dans la liste : seuls Amandine (géolocalisée) et Farid (sans
    # coordonnées) matchent → 1 seule épingle sur la carte.
    click_card_skill("Amandine Dubois", "greffe")

    find("[data-testid=dir-view-map]").click
    assert_selector ".leaflet-container", wait: 10
    assert_selector ".leaflet-marker-icon", count: 1, wait: 10
    assert_text I18n.t("my_semisto.directory.filter.map_count_one").sub("{count}", "1")

    freeze_animations
    screenshot_responsive "directory-skill-filter-carte-filtree"
  end
end
